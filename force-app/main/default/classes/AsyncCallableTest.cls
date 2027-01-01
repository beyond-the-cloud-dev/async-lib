/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - ApexAssertionsShouldIncludeMessage: not every assertion needs a message
 **/
@SuppressWarnings('PMD.ApexAssertionsShouldIncludeMessage')
@IsTest
private class AsyncCallableTest {
    private static final String NIGHTLY_AT_TWO = '0 0 2 * * ?';
    private static final String CLEANUP_SCHEDULE_NAME = 'AsyncCallableTest cleanup';

    static {
        ignoreTheSettingsOfThisOrg();
    }

    private static void ignoreTheSettingsOfThisOrg() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());
    }

    @IsTest
    private static void shouldDescribeTheVersionActionsAndObjectNames() {
        Map<String, Object> description = (Map<String, Object>) JSON.deserializeUntyped(
            (String) callable().call('describe', null)
        );

        Assert.isTrue(Pattern.matches('\\d+\\.\\d+\\.\\d+', (String) description.get('version')));
        Assert.areEqual(
            new List<Object>{
                'cleanup',
                'cleanupPreview',
                'describe',
                'requeue',
                'scheduleCleanup',
                'settings'
            },
            description.get('actions')
        );
        String prefix = AsyncResult__c.SObjectType.getDescribe()
            .getName()
            .removeEnd('AsyncResult__c');
        Assert.areEqual(prefix.removeEnd('__'), description.get('namespace'));
        Map<String, Object> objects = (Map<String, Object>) description.get('objects');
        Assert.areEqual(prefix + 'AsyncResult__c', objects.get('AsyncResult__c'));
        Assert.areEqual(prefix + 'AsyncResultLink__c', objects.get('AsyncResultLink__c'));
        Assert.areEqual(prefix + 'AsyncSchedule__c', objects.get('AsyncSchedule__c'));
        Assert.areEqual(
            prefix + 'QueueableJobSetting__mdt',
            objects.get('QueueableJobSetting__mdt')
        );
    }

    @IsTest
    private static void shouldReportEverySwitchOffWhenNothingIsConfigured() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());

        Map<String, Object> settings = effectiveSettings();

        Assert.areEqual(false, settings.get('trackSchedules'));
        Assert.areEqual(false, settings.get('createResult'));
        Assert.areEqual(false, settings.get('trackJobProgress'));
    }

    @IsTest
    private static void shouldReportTheSwitchesOfTheRecordOfAllJobs() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    TrackSchedules__c = 'Yes',
                    TrackJobProgress__c = 'Yes',
                    CreateResult__c = true
                )
            }
        );

        Map<String, Object> settings = effectiveSettings();

        Assert.areEqual(true, settings.get('trackSchedules'));
        Assert.areEqual(true, settings.get('createResult'));
        Assert.areEqual(true, settings.get('trackJobProgress'));
    }

    @IsTest
    private static void shouldSayThatTheOrgHasNoRecordForAllJobs() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = 'OneJobClass',
                    CreateResult__c = true
                )
            }
        );

        Assert.areEqual(false, effectiveSettings().get('orgWideRecordExists'));
    }

    @IsTest
    private static void shouldSayThatTheOrgHasARecordForAllJobsEvenWithEverySwitchOff() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL
                )
            }
        );

        Assert.areEqual(true, effectiveSettings().get('orgWideRecordExists'));
    }

    @IsTest
    private static void shouldIgnoreArgumentsOfTheSettingsAction() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());

        Map<String, Object> settings = (Map<String, Object>) JSON.deserializeUntyped(
            (String) callable()
                .call('settings', new Map<String, Object>{ 'trackSchedules' => true })
        );

        Assert.areEqual(false, settings.get('trackSchedules'));
    }

    @IsTest
    private static void shouldDescribeTheClassesThatWrapASchedule() {
        Map<String, Object> description = (Map<String, Object>) JSON.deserializeUntyped(
            (String) callable().call('describe', null)
        );

        String namespace = (String) description.get('namespace');
        String classPrefix = String.isEmpty(namespace) ? '' : namespace + '.';
        Assert.areEqual(
            new Map<String, Object>{
                classPrefix + 'QueueableSchedulable' => 'QUEUEABLE',
                classPrefix + 'ChunkSchedulable' => 'CHUNK',
                classPrefix + 'BatchableSchedulable' => 'BATCHABLE',
                classPrefix + 'QueueableChainSchedulable' => 'CHAIN_START'
            },
            (Map<String, Object>) description.get('schedulerClasses')
        );
    }

    @IsTest
    private static void shouldPreviewACleanupWithoutDeletingAnything() {
        insertOldResults(QueueableManager.STATUS_FAILED, 2);
        insertOldResults(QueueableManager.STATUS_COMPLETED, 3);

        String answer = (String) callable()
            .call(
                'cleanupPreview',
                new Map<String, Object>{ 'failedOlderThanDays' => 30, 'othersOlderThanDays' => 30 }
            );

        Map<String, Object> preview = (Map<String, Object>) JSON.deserializeUntyped(answer);
        Assert.areEqual(
            new Map<String, Object>{ 'failed' => 2, 'others' => 3, 'orphanSchedules' => 0 },
            preview
        );
        Assert.areEqual(5, [SELECT COUNT() FROM AsyncResult__c]);
    }

    @IsTest
    private static void shouldStartACleanupAndAnswerWithTheBatchJobId() {
        insertOldResults(QueueableManager.STATUS_FAILED, 2);
        insertOldResults(QueueableManager.STATUS_COMPLETED, 3);

        Test.startTest();
        String answer = (String) callable()
            .call(
                'cleanup',
                new Map<String, Object>{ 'othersOlderThanDays' => 30, 'scopeSize' => 2000 }
            );
        Test.stopTest();

        Map<String, Object> outcome = (Map<String, Object>) JSON.deserializeUntyped(answer);
        Id batchJobId = (Id) outcome.get('batchJobId');
        Assert.areEqual(
            'Completed',
            [SELECT Status FROM AsyncApexJob WHERE Id = :batchJobId].Status
        );
        Assert.areEqual(
            2,
            [SELECT COUNT() FROM AsyncResult__c WHERE Status__c = :QueueableManager.STATUS_FAILED]
        );
        Assert.areEqual(2, [SELECT COUNT() FROM AsyncResult__c], 'No retention, not touched.');
    }

    @IsTest
    private static void shouldRefuseACleanupWithoutRetention() {
        for (String action : new List<String>{ 'cleanup', 'cleanupPreview' }) {
            Assert.areEqual(
                AsyncResultCleanupBatch.ERROR_MESSAGE_NO_RETENTION_CONFIGURED,
                rejectionOf(action, null)
            );
        }
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncApexJob]);
    }

    @IsTest
    private static void shouldRefuseACleanupWithInvalidNumbers() {
        for (String action : new List<String>{ 'cleanup', 'cleanupPreview' }) {
            Assert.areEqual(
                AsyncResultCleanupBatch.ERROR_MESSAGE_INVALID_RETENTION_DAYS,
                rejectionOf(action, new Map<String, Object>{ 'failedOlderThanDays' => 0 })
            );
            String unreadable = rejectionOf(
                action,
                new Map<String, Object>{ 'othersOlderThanDays' => 'a month' }
            );
            Assert.isTrue(
                unreadable.startsWith(
                    'AsyncCallable action "' + action + '" could not read its arguments: '
                ),
                unreadable
            );
        }
        Assert.areEqual(
            'Scope size must be greater than zero.',
            rejectionOf(
                'cleanup',
                new Map<String, Object>{ 'failedOlderThanDays' => 30, 'scopeSize' => 0 }
            )
        );
    }

    @IsTest
    private static void shouldScheduleACleanupAndAnswerWithTheCronTriggerId() {
        Assert.areEqual('AsyncResult Cleanup', AsyncCallable.cleanupScheduleNameWhenNoneIsGiven);
        AsyncCallable.cleanupScheduleNameWhenNoneIsGiven = CLEANUP_SCHEDULE_NAME;

        String answer = (String) callable()
            .call(
                'scheduleCleanup',
                new Map<String, Object>{
                    'failedOlderThanDays' => 90,
                    'othersOlderThanDays' => 30,
                    'cronExpression' => NIGHTLY_AT_TWO
                }
            );

        Map<String, Object> outcome = (Map<String, Object>) JSON.deserializeUntyped(answer);
        CronTrigger scheduled = [
            SELECT CronExpression, CronJobDetail.Name
            FROM CronTrigger
            WHERE Id = :(Id) outcome.get('cronTriggerId')
        ];
        Assert.areEqual(new Set<String>{ 'cronTriggerId' }, outcome.keySet());
        Assert.areEqual(
            new CronBuilder(NIGHTLY_AT_TWO).getCronExpression(),
            scheduled.CronExpression
        );
        Assert.areEqual(CLEANUP_SCHEDULE_NAME, scheduled.CronJobDetail.Name);
    }

    @IsTest
    private static void shouldScheduleTheCleanupBatchUnderTheGivenNameAndScopeSize() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    TrackSchedules__c = 'Yes'
                )
            }
        );

        String answer = (String) callable()
            .call(
                'scheduleCleanup',
                new Map<String, Object>{
                    'failedOlderThanDays' => 90,
                    'cronExpression' => NIGHTLY_AT_TWO,
                    'name' => CLEANUP_SCHEDULE_NAME,
                    'scopeSize' => 500
                }
            );
        Test.getEventBus().deliver();

        Map<String, Object> outcome = (Map<String, Object>) JSON.deserializeUntyped(answer);
        AsyncSchedule__c row = [
            SELECT ClassName__c, ScopeSize__c, CronTriggerId__c
            FROM AsyncSchedule__c
        ];
        Assert.areEqual(outcome.get('cronTriggerId'), row.CronTriggerId__c);
        Assert.areEqual(AsyncResultCleanupBatch.class.getName(), row.ClassName__c);
        Assert.areEqual(500, row.ScopeSize__c);
        Assert.areEqual(1, cleanupSchedules());
    }

    @IsTest
    private static void shouldRefuseASecondCleanupScheduleUnderTheSameName() {
        Map<String, Object> nightly = new Map<String, Object>{
            'othersOlderThanDays' => 30,
            'cronExpression' => NIGHTLY_AT_TWO,
            'name' => CLEANUP_SCHEDULE_NAME
        };
        callable().call('scheduleCleanup', nightly);

        String refusal;
        try {
            callable().call('scheduleCleanup', nightly);
        } catch (AsyncException alreadyScheduled) {
            refusal = alreadyScheduled.getMessage();
        }

        Assert.isTrue(refusal.contains(CLEANUP_SCHEDULE_NAME), refusal);
        Assert.isTrue(refusal.contains('already scheduled'), refusal);
        Assert.areEqual(1, cleanupSchedules());
    }

    @IsTest
    private static void shouldRefuseACleanupScheduleWithoutRetentionOrCronExpression() {
        Assert.areEqual(
            AsyncResultCleanupBatch.ERROR_MESSAGE_NO_RETENTION_CONFIGURED,
            rejectionOf(
                'scheduleCleanup',
                new Map<String, Object>{ 'cronExpression' => NIGHTLY_AT_TWO }
            )
        );
        Assert.areEqual(
            'AsyncCallable action "scheduleCleanup" needs "cronExpression".',
            rejectionOf('scheduleCleanup', new Map<String, Object>{ 'othersOlderThanDays' => 30 })
        );
        Assert.areEqual(
            'Scope size must be greater than zero.',
            rejectionOf(
                'scheduleCleanup',
                new Map<String, Object>{
                    'othersOlderThanDays' => 30,
                    'cronExpression' => NIGHTLY_AT_TWO,
                    'scopeSize' => 0
                }
            )
        );
        Assert.areEqual(0, cleanupSchedules());
    }

    @IsTest
    private static void shouldRequeueAStoredResultAndAnswerInJson() {
        AsyncResult__c stored = storedFailure('REPLAYED');

        Test.startTest();
        String answer = (String) callable()
            .call('requeue', new Map<String, Object>{ 'resultIds' => new Set<Id>{ stored.Id } });
        Test.stopTest();

        RequeueOutcome outcome = (RequeueOutcome) JSON.deserialize(answer, RequeueOutcome.class);
        Assert.areEqual(new List<Id>{ stored.Id }, outcome.requeued);
        Assert.isTrue(outcome.skipReasonByResultId.isEmpty());
        Assert.isNotNull(outcome.chainId, 'The replay chain, so a caller can show it.');
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'REPLAYED']);
    }

    @IsTest
    private static void shouldTakeResultIdsAsStrings() {
        AsyncResult__c stored = storedFailure('FROM-STRINGS');

        Test.startTest();
        String answer = (String) callable()
            .call(
                'requeue',
                new Map<String, Object>{
                    'resultIds' => new List<String>{ String.valueOf(stored.Id) }
                }
            );
        Test.stopTest();

        RequeueOutcome outcome = (RequeueOutcome) JSON.deserialize(answer, RequeueOutcome.class);
        Assert.areEqual(new List<Id>{ stored.Id }, outcome.requeued);
    }

    @IsTest
    private static void shouldReportWhyAResultWasNotRequeued() {
        AsyncResult__c withoutPayload = new AsyncResult__c(
            Status__c = QueueableManager.STATUS_FAILED,
            ClassName__c = 'NoPayloadJob'
        );
        insert withoutPayload;

        String answer = (String) callable()
            .call(
                'requeue',
                new Map<String, Object>{ 'resultIds' => new List<Id>{ withoutPayload.Id } }
            );

        RequeueOutcome outcome = (RequeueOutcome) JSON.deserialize(answer, RequeueOutcome.class);
        Assert.isTrue(outcome.requeued.isEmpty());
        Assert.isTrue(outcome.skipReasonByResultId.containsKey(withoutPayload.Id));
        Assert.isNull(outcome.chainId);
    }

    @IsTest
    private static void shouldNameTheSupportedActionsForAnUnknownOne() {
        String message;
        try {
            callable().call('abortEverything', null);
        } catch (IllegalArgumentException ex) {
            message = ex.getMessage();
        }

        Assert.areEqual(
            String.format(
                QueueableManager.ERROR_MESSAGE_CALLABLE_UNKNOWN_ACTION,
                new List<String>{
                    'abortEverything',
                    'cleanup, cleanupPreview, describe, requeue, scheduleCleanup, settings'
                }
            ),
            message
        );
    }

    @IsTest
    private static void shouldNameAMissingArgument() {
        String message;
        try {
            callable().call('requeue', new Map<String, Object>{ 'resultIds' => new List<Id>() });
        } catch (IllegalArgumentException ex) {
            message = ex.getMessage();
        }

        Assert.areEqual(
            String.format(
                QueueableManager.ERROR_MESSAGE_CALLABLE_MISSING_ARGUMENT,
                new List<String>{ 'requeue', 'resultIds' }
            ),
            message
        );
    }

    @IsTest
    private static void shouldRefuseArgumentsItCannotRead() {
        String message;
        try {
            callable()
                .call(
                    'requeue',
                    new Map<String, Object>{ 'resultIds' => new List<String>{ 'not-an-id' } }
                );
        } catch (IllegalArgumentException ex) {
            message = ex.getMessage();
        }

        Assert.isTrue(
            message.startsWith('AsyncCallable action "requeue" could not read its arguments: '),
            message
        );
    }

    private static Map<String, Object> effectiveSettings() {
        return (Map<String, Object>) JSON.deserializeUntyped(
            (String) callable().call('settings', null)
        );
    }

    private static Callable callable() {
        return (Callable) Type.forName('AsyncCallable').newInstance();
    }

    private static Integer cleanupSchedules() {
        return [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :CLEANUP_SCHEDULE_NAME];
    }

    private static String rejectionOf(String action, Map<String, Object> args) {
        try {
            callable().call(action, args);
        } catch (IllegalArgumentException expected) {
            return expected.getMessage();
        }
        Assert.fail('The arguments should have been rejected.');
        return null;
    }

    private static void insertOldResults(String status, Integer howMany) {
        List<AsyncResult__c> results = new List<AsyncResult__c>();
        for (Integer i = 0; i < howMany; i++) {
            results.add(new AsyncResult__c(Status__c = status));
        }
        insert results;
        for (AsyncResult__c result : results) {
            Test.setCreatedDate(result.Id, System.now().addDays(-31));
        }
    }

    private static AsyncResult__c storedFailure(String tag) {
        CallableReplayJob job = new CallableReplayJob();
        job.tag = tag;
        String payload = JobPayload.forJob(job);
        AsyncResult__c stored = new AsyncResult__c(
            Status__c = QueueableManager.STATUS_FAILED,
            ClassName__c = job.className,
            JobPayload__c = payload,
            PayloadSize__c = payload.length(),
            RequeueStatus__c = AsyncRequeue.STATUS_STORED
        );
        insert stored;
        return stored;
    }

    private class RequeueOutcome {
        public List<Id> requeued;
        public Map<Id, String> skipReasonByResultId;
        public Map<Id, String> droppedDependencyByResultId;
        public String chainId;
    }

    public class CallableReplayJob extends QueueableJob {
        public String tag;

        public override void work() {
            insert new Account(Name = tag);
        }
    }
}
