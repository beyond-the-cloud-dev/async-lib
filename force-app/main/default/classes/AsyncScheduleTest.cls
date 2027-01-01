/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - ApexAssertionsShouldIncludeMessage: not every assertion needs a message
 * - CyclomaticComplexity: one test per behaviour, and the most complex member scores 3
 * - OperationWithLimitsInLoop: one test burns the DML statement limit on purpose
 **/
@SuppressWarnings(
    'PMD.ApexAssertionsShouldIncludeMessage,PMD.CyclomaticComplexity,PMD.OperationWithLimitsInLoop'
)
@IsTest
private class AsyncScheduleTest {
    private static final String JOB_NAME = 'AsyncScheduleTest';
    private static final Id FIRED_CRON_TRIGGER_ID = Id.valueOf(
        CronTrigger.SObjectType.getDescribe().getKeyPrefix() + '1'.leftPad(12, '0')
    );

    static {
        trackAllSchedules('Yes');
    }

    @IsTest
    private static void shouldRegisterAScheduledQueueable() {
        Id cronTriggerId = scheduleNightly(
            Async.queueable(new NightlyJob()).asSchedulable(),
            JOB_NAME
        );
        deliverRegistrations();

        AsyncSchedule__c row = onlyRow();
        Assert.areEqual((String) cronTriggerId, row.CronTriggerId__c);
        Assert.areEqual('QUEUEABLE', row.JobType__c);
        Assert.areEqual(NightlyJob.class.getName(), row.ClassName__c);
        Assert.isNull(row.ScopeSize__c);
        Assert.isNull(row.LastRunId__c);
    }

    @IsTest
    private static void shouldRegisterAScheduledBatchWithItsScopeSize() {
        scheduleNightly(
            Async.batchable(new AsyncTestBatch()).scopeSize(50).asSchedulable(),
            JOB_NAME
        );
        deliverRegistrations();

        AsyncSchedule__c row = onlyRow();
        Assert.areEqual('BATCHABLE', row.JobType__c);
        Assert.areEqual(AsyncTestBatch.class.getName(), row.ClassName__c);
        Assert.areEqual(50, row.ScopeSize__c);
    }

    @IsTest
    private static void shouldRegisterABatchScheduledMinutesFromNow() {
        Id cronTriggerId = Async.batchable(new AsyncTestBatch())
                .minutesFromNow(5)
                .asSchedulable()
                .name(JOB_NAME)
                .schedule()[0]
            .salesforceJobId;
        deliverRegistrations();

        AsyncSchedule__c row = onlyRow();
        Assert.areEqual((String) cronTriggerId, row.CronTriggerId__c);
        Assert.areEqual('BATCHABLE', row.JobType__c);
        Assert.areEqual(BatchableManager.DEFAULT_BATCH_SIZE, row.ScopeSize__c);
    }

    @IsTest
    private static void shouldRegisterACustomSchedulable() {
        scheduleNightly(JOB_NAME);
        deliverRegistrations();

        AsyncSchedule__c row = onlyRow();
        Assert.areEqual('SCHEDULABLE', row.JobType__c);
        Assert.areEqual(NightlySchedulable.class.getName(), row.ClassName__c);
        Assert.isNull(row.ScopeSize__c);
    }

    @IsTest
    private static void shouldRegisterEveryCronOfABuilderInOnePublish() {
        Integer publishesBefore = Limits.getPublishImmediateDML();

        List<Async.Result> results = Async.batchable(new AsyncTestBatch())
            .asSchedulable()
            .name(JOB_NAME)
            .cronExpression(new CronBuilder().buildForEveryXMinutes(1))
            .schedule();

        Assert.areEqual(1, Limits.getPublishImmediateDML() - publishesBefore);
        deliverRegistrations();
        Set<String> scheduledIds = new Set<String>();
        for (Async.Result result : results) {
            scheduledIds.add(result.salesforceJobId);
        }
        Assert.areEqual(60, scheduledIds.size());
        Assert.areEqual(scheduledIds, registeredCronTriggerIds());
    }

    @IsTest
    private static void shouldSpendNoDmlAndNoQueryOfTheCaller() {
        Integer statementsBefore = Limits.getDmlStatements();
        Integer rowsBefore = Limits.getDmlRows();
        Integer queriesBefore = Limits.getQueries();

        scheduleNightly(JOB_NAME + '-first');
        scheduleNightly(JOB_NAME + '-second');

        Assert.areEqual(0, Limits.getDmlStatements() - statementsBefore);
        Assert.areEqual(0, Limits.getDmlRows() - rowsBefore);
        Assert.areEqual(0, Limits.getQueries() - queriesBefore);
        deliverRegistrations();
        Assert.areEqual(2, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldSpendNothingWhenTrackingIsOff() {
        trackAllSchedules('No');
        Integer statementsBefore = Limits.getDmlStatements();
        Integer queriesBefore = Limits.getQueries();

        Id cronTriggerId = scheduleNightly(JOB_NAME);
        new BatchableSchedulable(Async.batchable(new AsyncTestBatch())).execute(new FiredContext());
        new QueueableSchedulable(Async.queueable(new NightlyJob())).execute(new FiredContext());

        Assert.areEqual(0, Limits.getPublishImmediateDML());
        Assert.areEqual(0, Limits.getDmlStatements() - statementsBefore);
        Assert.areEqual(0, Limits.getQueries() - queriesBefore);
        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE Id = :cronTriggerId]);
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldNotTrackWhenNobodyChose() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());
        scheduleNightly(JOB_NAME + '-no-record');
        trackAllSchedules(null);
        scheduleNightly(JOB_NAME + '-empty');
        deliverRegistrations();

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldFollowAllJobsWhenTheRecordOfOneClassIsEmpty() {
        trackSchedules(
            new Map<String, String>{
                QueueableManager.QUEUEABLE_JOB_SETTING_ALL => 'Yes',
                NightlySchedulable.class.getName() => null
            }
        );

        scheduleNightly(JOB_NAME);
        deliverRegistrations();

        Assert.areEqual(NightlySchedulable.class.getName(), onlyRow().ClassName__c);
    }

    @IsTest
    private static void shouldLetOneClassOverrideTheTrackingOfAllJobs() {
        trackSchedules(
            new Map<String, String>{
                QueueableManager.QUEUEABLE_JOB_SETTING_ALL => 'No',
                NightlySchedulable.class.getName() => 'Yes'
            }
        );

        scheduleNightly(JOB_NAME);
        scheduleNightly(Async.batchable(new AsyncTestBatch()).asSchedulable(), JOB_NAME + '-batch');
        deliverRegistrations();

        Assert.areEqual(NightlySchedulable.class.getName(), onlyRow().ClassName__c);
    }

    @IsTest
    private static void shouldNotRegisterAScheduleThatWasSkipped() {
        SchedulableBuilder builder = Async.schedulable(new NightlySchedulable())
            .name(JOB_NAME)
            .cronExpression(new CronBuilder().everyDay(3, 0))
            .skipWhenAlreadyScheduled();

        builder.schedule();
        builder.schedule();
        deliverRegistrations();

        Assert.areEqual(1, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldNotRegisterTheChainStarter() {
        Async.queueable(new NightlyJob()).chain();
        QueueableManager.get().getChain().executeOrReplaceInitialQueueableChainSchedulableJob();
        deliverRegistrations();

        Assert.isNotNull(Async.getQueueableChainSchedulableId());
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldRegisterAScheduleMadeAfterSetupDml() {
        changeSetupObjects();

        scheduleNightly(JOB_NAME);
        deliverRegistrations();

        Assert.areEqual(1, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldLetTheCallerChangeSetupObjectsAfterScheduling() {
        scheduleNightly(JOB_NAME);

        changeSetupObjects();
        deliverRegistrations();

        Assert.areEqual(1, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldRecordTheRunOfABatchAfterSetupDml() {
        changeSetupObjects();

        Test.startTest();
        new BatchableSchedulable(Async.batchable(new AsyncTestBatch())).execute(new FiredContext());
        Test.stopTest();

        Id batchJobId = [
            SELECT Id
            FROM AsyncApexJob
            WHERE JobType = 'BatchApex' AND Status = 'Completed'
        ]
        .Id;
        Assert.areEqual((String) batchJobId, onlyRow().LastRunId__c);
    }

    @IsTest
    private static void shouldStartTheJobAndRecordItsRunWhenNoDmlIsLeft() {
        Test.startTest();
        while (Limits.getDmlStatements() < Limits.getLimitDmlStatements()) {
            Database.setSavepoint();
        }
        new QueueableSchedulable(Async.queueable(new NightlyJob())).execute(new FiredContext());
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM AsyncApexJob WHERE JobType = 'Queueable' AND Status = 'Completed']
        );
        Assert.isNotNull(onlyRow().LastRunId__c);
    }

    @IsTest
    private static void shouldRecordARunWithoutAnEvent() {
        new QueueableSchedulable(Async.queueable(new NightlyJob())).execute(new FiredContext());

        Assert.isNotNull(onlyRow().LastRunId__c);
        Assert.areEqual(0, Limits.getPublishImmediateDML());
    }

    @IsTest
    private static void shouldStartNothingForAnOldScheduleWithoutAJob() {
        new QueueableSchedulable(Async.queueable()).execute(new FiredContext());

        Assert.areEqual(0, Limits.getQueueableJobs());
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldRegisterWhenTheTransactionHasNoDmlLeft() {
        Test.startTest();
        while (Limits.getDmlStatements() < Limits.getLimitDmlStatements()) {
            Database.setSavepoint();
        }
        scheduleNightly(JOB_NAME);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldScheduleWhenNoEventCanBePublished() {
        Test.startTest();
        while (Limits.getPublishImmediateDML() < Limits.getLimitPublishImmediateDML()) {
            AsyncLibEventPublisher.publish(
                AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED,
                new List<Object>{ new AsyncSchedule__c(CronTriggerId__c = FIRED_CRON_TRIGGER_ID) }
            );
        }
        Id cronTriggerId = scheduleNightly(JOB_NAME);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE Id = :cronTriggerId]);
        Assert.areEqual(new Set<String>{ FIRED_CRON_TRIGGER_ID }, registeredCronTriggerIds());
    }

    @IsTest
    private static void shouldSweepTheRowOfAnUnscheduledJobOnTheNextRegistration() {
        Id unscheduled = scheduleNightly(JOB_NAME + '-unscheduled');
        Id stillScheduled = scheduleNightly(JOB_NAME + '-live');
        deliverRegistrations();
        ageEveryRow();
        System.abortJob(unscheduled);

        Id justScheduled = scheduleNightly(JOB_NAME + '-new');
        deliverRegistrations();

        Assert.areEqual(
            new Set<String>{ stillScheduled, justScheduled },
            registeredCronTriggerIds()
        );
    }

    @IsTest
    private static void shouldSweepTheRowOfAScheduleThatWasRolledBack() {
        Id stillScheduled = scheduleNightly(JOB_NAME + '-live');
        Savepoint beforeSchedule = Database.setSavepoint();
        Id rolledBack = scheduleNightly(JOB_NAME + '-rolled-back');
        Database.rollback(beforeSchedule);
        deliverRegistrations();
        Assert.isTrue(
            registeredCronTriggerIds().contains(rolledBack),
            'The event was sent before.'
        );
        ageEveryRow();

        Id justScheduled = scheduleNightly(JOB_NAME + '-new');
        deliverRegistrations();

        Assert.areEqual(
            new Set<String>{ stillScheduled, justScheduled },
            registeredCronTriggerIds()
        );
    }

    @IsTest
    private static void shouldKeepTheRowOfAScheduleThatMayNotHaveCommittedYet() {
        AsyncLibEventPublisher.publish(
            AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED,
            new List<Object>{ new AsyncSchedule__c(CronTriggerId__c = FIRED_CRON_TRIGGER_ID) }
        );
        deliverRegistrations();

        Id justScheduled = scheduleNightly(JOB_NAME);
        deliverRegistrations();

        Assert.areEqual(
            new Set<String>{ FIRED_CRON_TRIGGER_ID, justScheduled },
            registeredCronTriggerIds(),
            'A schedule that is not visible yet may belong to a transaction that has not committed.'
        );
    }

    @IsTest
    private static void shouldRegisterForAUserWithoutExtraPermissions() {
        Id scheduledByOther;
        System.runAs(standardUser()) {
            scheduledByOther = scheduleNightly(JOB_NAME + '-other');
        }
        deliverRegistrations();

        Assert.areEqual(new Set<String>{ scheduledByOther }, registeredCronTriggerIds());
    }

    @IsTest
    private static void shouldRegisterAScheduledChunkRun() {
        scheduleNightlyChunk(Async.chunk(new AccountPages(), accountQuery()).chunkSize(50));
        deliverRegistrations();

        AsyncSchedule__c row = onlyRow();
        Assert.areEqual('CHUNK', row.JobType__c);
        Assert.areEqual(AccountPages.class.getName(), row.ClassName__c);
        Assert.areEqual(50, row.ScopeSize__c);
        Assert.isNull(row.LastRunId__c);
    }

    @IsTest
    private static void shouldRegisterAPageSizeAboveTheLimitOfACursor() {
        scheduleNightlyChunk(Async.chunk(new AccountPages(), new OwnSource()).chunkSize(50000));
        deliverRegistrations();

        Assert.areEqual(50000, onlyRow().ScopeSize__c);
    }

    @IsTest
    private static void shouldQueryAgainOnEveryScheduledChunkRunAndStampEveryPage() {
        createResultsForAllJobs();
        insertAccounts(1);
        ChunkBuilder builder = Async.chunk(new AccountPages(), accountQuery()).chunkSize(1);
        scheduleNightlyChunk(builder);
        insertAccounts(2);

        Test.startTest();
        new ChunkSchedulable(builder).execute(new FiredContext());
        Test.stopTest();

        Assert.areEqual(3, pagesStampedWithTheSchedule());
        Assert.areEqual(3, resultsOfTheLastRun());
    }

    @IsTest
    private static void shouldGiveEveryFireOfAScheduledChunkRunItsOwnRunId() {
        createResultsForAllJobs();
        insertAccounts(2);
        ChunkSchedulable nightly = new ChunkSchedulable(
            Async.chunk(new AccountPages(), accountQuery()).chunkSize(1)
        );

        Test.startTest();
        nightly.execute(new FiredContext());
        nightly.execute(new FiredContext());
        Test.stopTest();

        Map<String, Set<String>> chainIdsByRunId = new Map<String, Set<String>>();
        for (AsyncResult__c page : [
            SELECT ChunkRunId__c, ChainId__c
            FROM AsyncResult__c
            WHERE ChunkPage__c != NULL
        ]) {
            if (!chainIdsByRunId.containsKey(page.ChunkRunId__c)) {
                chainIdsByRunId.put(page.ChunkRunId__c, new Set<String>());
            }
            chainIdsByRunId.get(page.ChunkRunId__c).add(page.ChainId__c);
        }
        Assert.areEqual(
            2,
            chainIdsByRunId.size(),
            'Salesforce keeps the state of a scheduled class between fires, so the run id of the first fire must not carry into the second.'
        );
        for (Set<String> chainIdsOfOneRun : chainIdsByRunId.values()) {
            Assert.areEqual(1, chainIdsOfOneRun.size(), 'One run is one chain.');
        }
    }

    @IsTest
    private static void shouldPointToTheLatestRunOnly() {
        createResultsForAllJobs();
        QueueableSchedulable nightly = new QueueableSchedulable(Async.queueable(new NightlyJob()));

        Test.startTest();
        nightly.execute(new FiredContext());
        String firstRunId = onlyRow().LastRunId__c;
        nightly.execute(new FiredContext());
        Test.stopTest();

        Assert.areNotEqual(firstRunId, onlyRow().LastRunId__c);
        Assert.areEqual(1, resultsOfTheLastRun());
        Assert.areEqual(2, [SELECT COUNT() FROM AsyncResult__c]);
    }

    @IsTest
    private static void shouldStampEveryPageWhenPagesRestoreTheirState() {
        createResultsForAllJobs();
        insertAccounts(2);
        ChunkBuilder builder = Async.chunk(new AccountPages(), accountQuery())
            .chunkSize(1)
            .restoreStateOnNextChunk();

        Test.startTest();
        new ChunkSchedulable(builder).execute(new FiredContext());
        Test.stopTest();

        Assert.areEqual(2, pagesStampedWithTheSchedule());
    }

    @IsTest
    private static void shouldStartNothingWhenAScheduledChunkRunFindsNoRecords() {
        createResultsForAllJobs();
        insert new AsyncSchedule__c(
            CronTriggerId__c = FIRED_CRON_TRIGGER_ID,
            LastRunId__c = 'the run before'
        );

        Test.startTest();
        new ChunkSchedulable(Async.chunk(new AccountPages(), accountQuery()))
            .execute(new FiredContext());
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResult__c]);
        Assert.isNull(onlyRow().LastRunId__c, 'An older run must not look like the latest one.');
    }

    @IsTest
    private static void shouldKeepTheSourceUsableAfterItWasScheduled() {
        insertAccounts(1);
        ChunkBuilder builder = Async.chunk(new AccountPages(), accountQuery()).chunkSize(1);
        scheduleNightlyChunk(builder);
        createResultsForAllJobs();

        Test.startTest();
        builder.enqueue();
        Test.stopTest();

        Assert.isNull([SELECT CronTriggerId__c FROM AsyncResult__c].CronTriggerId__c);
    }

    @IsTest
    private static void shouldRefuseToScheduleAChain() {
        List<SchedulableBuilder> chains = new List<SchedulableBuilder>{
            Async.queueable(new NightlyJob()).chain(new NightlyJob()).asSchedulable(),
            Async.queueable(new NightlyJob())
                .chunk(new AccountPages(), accountQuery())
                .asSchedulable(),
            Async.chunk(new AccountPages(), accountQuery())
                .chunk(new AccountPages(), accountQuery())
                .asSchedulable(),
            Async.chunk(new AccountPages(), accountQuery()).chain(new NightlyJob()).asSchedulable(),
            Async.queueable(new NightlyJob())
                .dependsOn(Async.after(UUID.randomUUID().toString()).succeeded())
                .asSchedulable()
        };

        for (SchedulableBuilder chain : chains) {
            Assert.areEqual(QueueableManager.ERROR_MESSAGE_SCHEDULE_RUNS_ONE_JOB, refusalOf(chain));
        }
    }

    @IsTest
    private static void shouldScheduleOneJobWhileAnotherChainWaitsForItsEnqueue() {
        Async.queueable(new NightlyJob()).chain();

        scheduleNightly(Async.queueable().chain(new NightlyJob()).asSchedulable(), JOB_NAME);
        scheduleNightlyChunk(Async.queueable().chunk(new AccountPages(), accountQuery()));
        deliverRegistrations();

        Assert.areEqual(2, [SELECT COUNT() FROM AsyncSchedule__c]);
    }

    @IsTest
    private static void shouldRefuseAScheduleThatCouldNeverRun() {
        Assert.areEqual(
            QueueableManager.ERROR_MESSAGE_NOTHING_TO_SCHEDULE,
            refusalOf(Async.queueable().asSchedulable())
        );
        Assert.areEqual(
            QueueableManager.ERROR_MESSAGE_CHUNK_JOB_SCHEDULED_AS_QUEUEABLE,
            refusalOf(Async.queueable(new AccountPages()).asSchedulable())
        );
        Assert.areEqual(
            withClassName(
                QueueableManager.ERROR_MESSAGE_CHUNK_WITHOUT_RESET,
                PagesWithoutReset.class
            ),
            refusalOf(Async.chunk(new PagesWithoutReset(), accountQuery()).asSchedulable())
        );
        Assert.areEqual(
            withClassName(QueueableManager.ERROR_MESSAGE_RETRY_WITHOUT_RESET, NightlyJob.class),
            refusalOf(Async.queueable(new NightlyJob()).retry(1).asSchedulable())
        );
    }

    @IsTest
    private static void shouldRefuseToScheduleRecordsOrACursorThatCannotBeReadAgain() {
        ChunkSource records = ChunkSource.of(new List<Account>{ new Account() });
        ChunkSource cursor = ChunkSource.cursor(Database.getCursor('SELECT Id FROM Account'));

        Assert.areEqual(
            QueueableManager.ERROR_MESSAGE_SCHEDULE_WITH_RECORDS,
            refusalOf(Async.chunk(new AccountPages(), records).asSchedulable())
        );
        Assert.areEqual(
            QueueableManager.ERROR_MESSAGE_SCHEDULE_WITH_CURSOR,
            refusalOf(Async.chunk(new AccountPages(), cursor).asSchedulable())
        );
    }

    @IsTest
    private static void shouldRunTheSameIdsOnEveryScheduledRun() {
        createResultsForAllJobs();
        insertAccounts(2);
        Set<Id> chosenIds = new Map<Id, Account>([SELECT Id FROM Account]).keySet();
        ChunkBuilder builder = Async.chunk(new AccountPages(), ChunkSource.ofIds(chosenIds))
            .chunkSize(1);
        scheduleNightlyChunk(builder);
        insertAccounts(1);

        Test.startTest();
        new ChunkSchedulable(builder).execute(new FiredContext());
        Test.stopTest();

        Assert.areEqual(2, pagesStampedWithTheSchedule());
    }

    @IsTest
    private static void shouldStampOnlyTheJobTheScheduleStarted() {
        createResultsForAllJobs();

        Test.startTest();
        new QueueableSchedulable(Async.queueable(new RechainingJob())).execute(new FiredContext());
        Test.stopTest();

        AsyncResult__c startedBySchedule = [
            SELECT CustomJobId__c, CronTriggerId__c
            FROM AsyncResult__c
            WHERE AddedByCustomJobId__c = NULL
        ];
        AsyncResult__c addedByThatJob = [
            SELECT CronTriggerId__c
            FROM AsyncResult__c
            WHERE AddedByCustomJobId__c = :startedBySchedule.CustomJobId__c
        ];
        Assert.areEqual((String) FIRED_CRON_TRIGGER_ID, startedBySchedule.CronTriggerId__c);
        Assert.isNull(
            addedByThatJob.CronTriggerId__c,
            'A job that enqueues itself again is not another run of the schedule.'
        );
        AsyncSchedule__c row = onlyRow();
        Assert.areEqual(
            (String) FIRED_CRON_TRIGGER_ID,
            row.CronTriggerId__c,
            'A schedule from before the registry existed gets its row when it fires.'
        );
        Assert.areEqual(RechainingJob.class.getName(), row.ClassName__c);
        Assert.areEqual(2, resultsOfTheLastRun(), 'The last run includes what the job added.');
    }

    @IsTest
    private static void shouldNotStampAJobThatWasNotScheduled() {
        createResultsForAllJobs();

        Test.startTest();
        Async.queueable(new NightlyJob()).enqueue();
        Test.stopTest();

        Assert.isNull([SELECT CronTriggerId__c FROM AsyncResult__c].CronTriggerId__c);
    }

    @IsTest
    private static void shouldKeepTheStampOnARetryButNotOnARequeue() {
        NightlyJob scheduledRun = new NightlyJob();
        scheduledRun.cronTriggerId = FIRED_CRON_TRIGGER_ID;
        scheduledRun.deepClone = true;

        Assert.areEqual(FIRED_CRON_TRIGGER_ID, scheduledRun.cloneJob().cronTriggerId);
        NightlyJob replayed = (NightlyJob) JobPayload.toJob(
            scheduledRun.className,
            JobPayload.forJob(scheduledRun)
        );
        Assert.isNull(
            replayed.cronTriggerId,
            'Somebody replayed it by hand, so it is not a run of the schedule.'
        );
    }

    @IsTest
    private static void shouldStampTheFailureOfAScheduledBatch() {
        createResultsForAllJobs();
        insert new Account(Name = AsyncTestBatch.ACCOUNT_NAME_PREFIX);
        AsyncTestBatch.executeFails = true;
        BatchableBuilder builder = Async.batchable(new AsyncTestBatch()).scopeSize(10);

        failAndDeliver(new BatchableSchedulable(builder));

        AsyncSchedule__c row = onlyRow();
        Assert.areEqual(
            (String) FIRED_CRON_TRIGGER_ID,
            row.CronTriggerId__c,
            'A schedule from before the registry existed gets its row when it fires.'
        );
        Assert.areEqual(AsyncTestBatch.class.getName(), row.ClassName__c);
        Assert.areEqual(10, row.ScopeSize__c);
        AsyncResult__c failure = [
            SELECT CronTriggerId__c, SalesforceJobId__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(row.LastRunId__c, failure.SalesforceJobId__c);
        Assert.areEqual((String) FIRED_CRON_TRIGGER_ID, failure.CronTriggerId__c);
    }

    @IsTest
    private static void shouldNotStampTheFailureOfABatchThatWasNotScheduled() {
        createResultsForAllJobs();
        insert new Account(Name = AsyncTestBatch.ACCOUNT_NAME_PREFIX);
        AsyncTestBatch.executeFails = true;

        failAndDeliver(new UnscheduledBatchStarter());

        Assert.isNull([SELECT CronTriggerId__c FROM AsyncResult__c].CronTriggerId__c);
    }

    @IsTest
    private static void shouldPreviewExactlyWhatTheCleanupDeletes() {
        insertResults(QueueableManager.STATUS_FAILED, 100, 3);
        insertResults(QueueableManager.STATUS_FAILED, 60, 1);
        insertResults(QueueableManager.STATUS_COMPLETED, 60, 4);
        insertResults(QueueableManager.STATUS_FRAMEWORK_ERROR, 60, 1);
        insertResults(QueueableManager.STATUS_COMPLETED, 10, 2);
        Id unscheduled = scheduleNightly(JOB_NAME + '-unscheduled');
        Id stillScheduled = scheduleNightly(JOB_NAME + '-live');
        deliverRegistrations();
        ageEveryRow();
        System.abortJob(unscheduled);
        AsyncResultCleanupBatch cleanup = new AsyncResultCleanupBatch()
            .failedOlderThanDays(90)
            .othersOlderThanDays(30);

        AsyncResultCleanupBatch.Preview preview = cleanup.preview();
        Test.startTest();
        Async.batchable(cleanup).execute();
        Test.stopTest();

        Assert.areEqual(3, preview.failed);
        Assert.areEqual(5, preview.others);
        Assert.areEqual(1, preview.orphanSchedules);
        Assert.areEqual(3, [SELECT COUNT() FROM AsyncResult__c]);
        Assert.areEqual(new Set<String>{ stillScheduled }, registeredCronTriggerIds());
    }

    @IsTest
    private static void shouldPreviewZeroForATrackWithoutRetention() {
        insertResults(QueueableManager.STATUS_FAILED, 100, 2);
        insertResults(QueueableManager.STATUS_COMPLETED, 100, 1);

        AsyncResultCleanupBatch.Preview failedOnly = new AsyncResultCleanupBatch()
            .failedOlderThanDays(30)
            .preview();
        AsyncResultCleanupBatch.Preview othersOnly = new AsyncResultCleanupBatch()
            .othersOlderThanDays(30)
            .preview();

        Assert.areEqual(2, failedOnly.failed);
        Assert.areEqual(0, failedOnly.others);
        Assert.areEqual(0, othersOnly.failed);
        Assert.areEqual(1, othersOnly.others);
    }

    @IsTest
    private static void shouldRefuseToPreviewWithoutRetention() {
        try {
            new AsyncResultCleanupBatch().preview();
            Assert.fail('There is nothing to preview without a retention.');
        } catch (IllegalArgumentException expected) {
            Assert.areEqual(
                AsyncResultCleanupBatch.ERROR_MESSAGE_NO_RETENTION_CONFIGURED,
                expected.getMessage()
            );
        }
    }

    private static void changeSetupObjects() {
        Group setupRecord = new Group(Name = JOB_NAME);
        insert setupRecord;
        insert new GroupMember(GroupId = setupRecord.Id, UserOrGroupId = UserInfo.getUserId());
    }

    private static void deliverRegistrations() {
        Test.getEventBus().deliver();
    }

    private static void ageEveryRow() {
        for (AsyncSchedule__c row : [SELECT Id FROM AsyncSchedule__c]) {
            Test.setCreatedDate(row.Id, System.now().addHours(-1));
        }
    }

    private static Id scheduleNightly(String name) {
        return scheduleNightly(Async.schedulable(new NightlySchedulable()), name);
    }

    private static Id scheduleNightly(SchedulableBuilder builder, String name) {
        return builder.name(name).cronExpression(new CronBuilder().everyDay(3, 0)).schedule()[0]
            .salesforceJobId;
    }

    private static AsyncSchedule__c onlyRow() {
        return [
            SELECT CronTriggerId__c, JobType__c, ClassName__c, ScopeSize__c, LastRunId__c
            FROM AsyncSchedule__c
        ];
    }

    private static Set<String> registeredCronTriggerIds() {
        Set<String> cronTriggerIds = new Set<String>();
        for (AsyncSchedule__c row : [SELECT CronTriggerId__c FROM AsyncSchedule__c]) {
            cronTriggerIds.add(row.CronTriggerId__c);
        }
        return cronTriggerIds;
    }

    private static void trackAllSchedules(String choice) {
        trackSchedules(
            new Map<String, String>{ QueueableManager.QUEUEABLE_JOB_SETTING_ALL => choice }
        );
    }

    private static void trackSchedules(Map<String, String> choiceByJobName) {
        List<QueueableJobSetting__mdt> settings = new List<QueueableJobSetting__mdt>();
        for (String jobName : choiceByJobName.keySet()) {
            settings.add(
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = jobName,
                    TrackSchedules__c = choiceByJobName.get(jobName)
                )
            );
        }
        AsyncMock.jobSettings(settings);
    }

    private static void createResultsForAllJobs() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    CreateResult__c = true,
                    TrackSchedules__c = 'Yes'
                )
            }
        );
    }

    private static ChunkSource accountQuery() {
        return ChunkSource.query(
            'SELECT Id FROM Account WHERE Name = :name',
            new Map<String, Object>{ 'name' => JOB_NAME }
        );
    }

    private static void insertAccounts(Integer howMany) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < howMany; i++) {
            accounts.add(new Account(Name = JOB_NAME));
        }
        insert accounts;
    }

    private static void scheduleNightlyChunk(ChunkBuilder builder) {
        scheduleNightly(builder.asSchedulable(), JOB_NAME + '-chunk');
    }

    private static Integer pagesStampedWithTheSchedule() {
        return [
            SELECT COUNT()
            FROM AsyncResult__c
            WHERE CronTriggerId__c = :FIRED_CRON_TRIGGER_ID AND ChunkPage__c != NULL
        ];
    }

    private static Integer resultsOfTheLastRun() {
        String lastRunId = [
            SELECT LastRunId__c
            FROM AsyncSchedule__c
            WHERE CronTriggerId__c = :FIRED_CRON_TRIGGER_ID
        ]
        .LastRunId__c;
        return [SELECT COUNT() FROM AsyncResult__c WHERE ChainId__c = :lastRunId];
    }

    private static String refusalOf(SchedulableBuilder builder) {
        try {
            scheduleNightly(builder, JOB_NAME);
        } catch (IllegalArgumentException refused) {
            return refused.getMessage();
        }
        return null;
    }

    private static String withClassName(String message, Type jobType) {
        return String.format(message, new List<String>{ jobType.getName() });
    }

    private static void failAndDeliver(Schedulable batchStarter) {
        try {
            Test.startTest();
            batchStarter.execute(new FiredContext());
            Test.stopTest();
        } catch (AsyncTestBatch.BatchFailedException rethrownByStopTest) {
            Assert.areEqual(AsyncTestBatch.FAILURE_MESSAGE, rethrownByStopTest.getMessage());
        }
        Test.getEventBus().deliver();
    }

    private static void insertResults(String status, Integer ageInDays, Integer howMany) {
        List<AsyncResult__c> results = new List<AsyncResult__c>();
        for (Integer i = 0; i < howMany; i++) {
            results.add(new AsyncResult__c(Status__c = status));
        }
        insert results;
        for (AsyncResult__c result : results) {
            Test.setCreatedDate(result.Id, System.now().addDays(-ageInDays));
        }
    }

    private static User standardUser() {
        return new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User']
            .Id,
            LastName = JOB_NAME,
            Alias = 'asched',
            Email = 'async-schedule-test@example.com',
            Username = 'async-schedule-test-' + UUID.randomUUID() + '@example.com',
            TimeZoneSidKey = 'GMT',
            LocaleSidKey = 'en_US',
            LanguageLocaleKey = 'en_US',
            EmailEncodingKey = 'UTF-8'
        );
    }

    private class FiredContext implements SchedulableContext {
        public Id getTriggerId() {
            return FIRED_CRON_TRIGGER_ID;
        }
    }

    private class NightlySchedulable implements Schedulable {
        public void execute(SchedulableContext ctx) {
            Assert.isNotNull(ctx);
        }
    }

    private class UnscheduledBatchStarter implements Schedulable {
        public void execute(SchedulableContext ctx) {
            Async.batchable(new AsyncTestBatch()).execute();
        }
    }

    public class AccountPages extends ChunkJob implements Async.ChunkResettable {
        public override void work(List<SObject> chunk) {
            Assert.isFalse(chunk.isEmpty());
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
            Assert.isTrue(pageNumber > 1);
        }
    }

    private class PagesWithoutReset extends ChunkJob {
        public override void work(List<SObject> chunk) {
            Assert.isFalse(chunk.isEmpty());
        }
    }

    private class OwnSource extends ChunkSource {
        public override Integer getNumRecords() {
            return 1;
        }

        public override List<SObject> fetch(Integer position, Integer count) {
            return new List<SObject>{ new Account() };
        }
    }

    public class NightlyJob extends QueueableJob {
        public override void work() {
            Assert.isNotNull(customJobId);
        }
    }

    private class RechainingJob extends QueueableJob {
        private Boolean rechained = false;

        public override void work() {
            if (rechained) {
                return;
            }
            rechained = true;
            Async.queueable(this).chain();
        }
    }
}
