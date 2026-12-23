/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
// AsyncSchedule__c is Public Read Only: with sharing, nobody could remove the rows of other users.
public without sharing class AsyncScheduleRegistry {
    public static final String JOB_TYPE_CHUNK = 'CHUNK';
    public static final String EVENT_SCHEDULE_REGISTERED = 'SCHEDULE_REGISTERED';
    public static final String EVENT_SCHEDULE_RAN = 'SCHEDULE_RAN';

    private static final Integer MAX_ORPHANS_PER_CLEANUP = 5000;
    private static final Integer MAX_ORPHANS_PER_REGISTRATION = 200;
    private static final Integer MINUTES_UNTIL_THE_SCHEDULING_TRANSACTION_HAS_ENDED = 15;
    private static final Set<String> FINISHED_STATES = new Set<String>{ 'DELETED', 'COMPLETE' };

    public static void register(Schedulable scheduleJob, List<Async.Result> scheduled) {
        AsyncSchedule__c rowTemplate = scheduleRowOf(scheduleJob);
        if (!isTracked(rowTemplate)) {
            return;
        }
        List<AsyncSchedule__c> rows = new List<AsyncSchedule__c>();
        for (Async.Result result : scheduled) {
            AsyncSchedule__c row = rowTemplate.clone();
            row.CronTriggerId__c = result.salesforceJobId;
            rows.add(row);
        }
        AsyncLibEventPublisher.publish(EVENT_SCHEDULE_REGISTERED, rows);
    }

    public static void recordRun(
        LibrarySchedulable firedJob,
        SchedulableContext context,
        String runId
    ) {
        AsyncSchedule__c row = firedJob.toScheduleRow();
        if (!isTracked(row)) {
            return;
        }
        row.CronTriggerId__c = context.getTriggerId();
        row.LastRunId__c = runId;
        AsyncLibEventPublisher.saveOrPublish(EVENT_SCHEDULE_RAN, row);
    }

    public static Map<String, String> cronTriggerIdByBatchJobId(Set<String> batchJobIds) {
        Map<String, String> cronTriggerIdByBatchJobId = new Map<String, String>();
        for (AsyncSchedule__c row : [
            SELECT CronTriggerId__c, LastRunId__c
            FROM AsyncSchedule__c
            WHERE LastRunId__c IN :batchJobIds
            WITH SYSTEM_MODE
        ]) {
            cronTriggerIdByBatchJobId.put(row.LastRunId__c, row.CronTriggerId__c);
        }
        return cronTriggerIdByBatchJobId;
    }

    public static Integer countOrphans() {
        return orphans(MAX_ORPHANS_PER_CLEANUP).size();
    }

    public static void deleteOrphans() {
        deleteOrphansAmongOldest(MAX_ORPHANS_PER_CLEANUP);
    }

    private static void deleteOrphansAmongOldest(Integer maxRows) {
        List<AsyncSchedule__c> orphans = orphans(maxRows);
        if (!orphans.isEmpty()) {
            delete as system orphans;
        }
    }

    private static List<AsyncSchedule__c> orphans(Integer maxRows) {
        Datetime youngestPossibleOrphan = System.now()
            .addMinutes(-MINUTES_UNTIL_THE_SCHEDULING_TRANSACTION_HAS_ENDED);
        List<AsyncSchedule__c> oldestRows = [
            SELECT Id, CronTriggerId__c
            FROM AsyncSchedule__c
            WHERE CreatedDate <= :youngestPossibleOrphan
            WITH SYSTEM_MODE
            ORDER BY CreatedDate
            LIMIT :maxRows
        ];
        Set<String> liveCronTriggerIds = liveAmong(oldestRows);
        List<AsyncSchedule__c> orphans = new List<AsyncSchedule__c>();
        for (AsyncSchedule__c row : oldestRows) {
            if (!liveCronTriggerIds.contains(row.CronTriggerId__c)) {
                orphans.add(row);
            }
        }
        return orphans;
    }

    private static Set<String> liveAmong(List<AsyncSchedule__c> rows) {
        Set<String> cronTriggerIds = new Set<String>();
        for (AsyncSchedule__c row : rows) {
            cronTriggerIds.add(row.CronTriggerId__c);
        }
        Set<String> live = new Set<String>();
        for (CronTrigger cron : [
            SELECT Id
            FROM CronTrigger
            WHERE Id IN :cronTriggerIds AND State NOT IN :FINISHED_STATES
            WITH SYSTEM_MODE
        ]) {
            live.add(cron.Id);
        }
        return live;
    }

    private static Boolean isTracked(AsyncSchedule__c row) {
        return QueueableManager.settingFor(
                row.ClassName__c,
                QueueableJobSetting__mdt.TrackSchedules__c
            ) == 'Yes';
    }

    private static AsyncSchedule__c scheduleRowOf(Schedulable scheduleJob) {
        return scheduleJob instanceof LibrarySchedulable
            ? ((LibrarySchedulable) scheduleJob).toScheduleRow()
            : new AsyncSchedule__c(
                  JobType__c = Async.AsyncType.SCHEDULABLE.name(),
                  ClassName__c = QueueableManager.runtimeClassNameOf(scheduleJob)
              );
    }

    private static AsyncSchedule__c registrationOf(AsyncSchedule__c sent) {
        return new AsyncSchedule__c(
            CronTriggerId__c = sent.CronTriggerId__c,
            JobType__c = sent.JobType__c,
            ClassName__c = sent.ClassName__c,
            ScopeSize__c = sent.ScopeSize__c
        );
    }

    private static void save(List<AsyncSchedule__c> rows) {
        List<Database.UpsertResult> outcomes = Database.upsert(
            rows,
            AsyncSchedule__c.CronTriggerId__c,
            false,
            AccessLevel.SYSTEM_MODE
        );
        List<String> errors = new List<String>();
        for (Database.UpsertResult outcome : outcomes) {
            if (!outcome.isSuccess()) {
                errors.add(outcome.getErrors()[0].getMessage());
            }
        }
        if (!errors.isEmpty()) {
            throw new DmlException(
                String.format(
                    QueueableManager.ERROR_MESSAGE_SCHEDULE_ROWS_NOT_WRITTEN,
                    new List<String>{ String.valueOf(errors.size()), errors[0] }
                )
            );
        }
    }

    public without sharing class RegisteredSchedules implements AsyncLibEventHandler {
        public Type payloadType() {
            return List<AsyncSchedule__c>.class;
        }

        public void handle(List<Object> items) {
            Map<String, AsyncSchedule__c> rowByCronTriggerId = new Map<String, AsyncSchedule__c>();
            for (Object item : items) {
                AsyncSchedule__c row = registrationOf((AsyncSchedule__c) item);
                rowByCronTriggerId.put(row.CronTriggerId__c, row);
            }
            save(rowByCronTriggerId.values());
            deleteOrphansAmongOldest(MAX_ORPHANS_PER_REGISTRATION);
        }
    }

    public without sharing class ScheduleRuns implements AsyncLibEventHandler {
        public Type payloadType() {
            return List<AsyncSchedule__c>.class;
        }

        public void handle(List<Object> items) {
            Map<String, AsyncSchedule__c> rowByCronTriggerId = new Map<String, AsyncSchedule__c>();
            for (Object item : items) {
                AsyncSchedule__c sent = (AsyncSchedule__c) item;
                AsyncSchedule__c row = registrationOf(sent);
                row.LastRunId__c = sent.LastRunId__c;
                rowByCronTriggerId.put(row.CronTriggerId__c, row);
            }
            save(rowByCronTriggerId.values());
        }
    }
}
