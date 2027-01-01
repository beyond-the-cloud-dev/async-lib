/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - ApexAssertionsShouldIncludeMessage: IMO not all assertions need a message
 * - EmptyStatementBlock: It is test class, some methods are just to create jobs placeholders
 * - NcssTypeCount / CyclomaticComplexity / CognitiveComplexity: splitting would scatter the
 *   shared job fixtures across files
 * - OperationWithLimitsInLoop: two helpers use up a limit on purpose, DML statements and
 *   queueable jobs
 **/
@SuppressWarnings(
    'PMD.ApexAssertionsShouldIncludeMessage,PMD.EmptyStatementBlock,PMD.NcssTypeCount,PMD.CyclomaticComplexity,PMD.CognitiveComplexity'
)
@IsTest
@TestVisible
private class AsyncTest implements Database.Batchable<SObject> {
    private static final String ACCOUNT_NAME = 'Test Account';
    private static final String CUSTOM_ERROR_MESSAGE = 'Something goes wrong.';
    private static Integer chunkCalloutStatus = 0;
    private static Integer chunkCalloutPages = 0;
    private static Integer chunkPageFailures = 0;
    private static List<String> chunkPagesRun = new List<String>();
    private static List<String> loggedEvents = new List<String>();
    private static Integer jobsReportedByEmptyEnqueueInsideJob;
    private static Async.FailureContext loggedBatchFailure;
    private static final Id FAILED_BATCH_JOB_ID = fakeAsyncApexJobId();
    private static final String DUPLICATE_SIGNATURE_ERROR_MESSAGE = 'Attempt to enqueue job with duplicate queueable signature';
    private static final String TEST_SIGNATURE_NAME = 'SignatureName';
    private static final String TEST_SCHEDULABLE_JOB_NAME = 'SchedulableTestJob';
    private static final String PRIMITIVE_VALUE_INITIAL = 'INITIAL_VALUE';
    private static final String CHUNK_PROCESSED = 'CHUNK_PROCESSED';
    private static final String LOGGER_CONSTRUCTOR_FAILURE = 'the logger needs a setting that is not there';
    private static Integer dmlStatementsAfterLink;
    private static List<String> runOrder = new List<String>();
    private static List<Account> chunkSourceRecords;
    private static String sequenceSnapshotTag;
    private static Map<String, Integer> placeholderSequenceSeen = new Map<String, Integer>();
    private static Map<String, List<String>> insertsByTag = new Map<String, List<String>>();
    private static Map<String, String> priorityChainByTag = new Map<String, String>();
    private static Async.JobContext capturedJobContext;

    static {
        ignoreTheSettingsOfThisOrg();
    }

    private static void ignoreTheSettingsOfThisOrg() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());
    }

    @IsTest
    private static void shouldEnqueue60QueueablesSuccessfully() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
        Id initialQueuableChainSchedulableId;
        List<CronTrigger> cronTriggers;

        Test.startTest();
        for (Integer idx = 0; idx < 60; idx++) {
            Async.Result ar = Async.queueable(q).enqueue();
            if (idx <= Limits.getLimitQueueableJobs() - 1) {
                Assert.areEqual(
                    QueueableManager.EnqueueType.NEW_CHAIN,
                    ar.queueableChainState.enqueueType,
                    'Should not be enqueued via batch.'
                );
            } else {
                Assert.areEqual(
                    QueueableManager.EnqueueType.INITIAL_QUEUEABLE_CHAIN_SCHEDULABLE,
                    ar.queueableChainState.enqueueType,
                    'Should be enqueued via batch.'
                );
            }
        }
        initialQueuableChainSchedulableId = Async.getQueueableChainSchedulableId();
        cronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Test.stopTest();

        Assert.areEqual(
            50,
            [SELECT COUNT() FROM Account],
            'Should have 50 job runs (50 queueable and 1 scheduled batch that was not executed yet).'
        );
        Assert.areEqual(
            1,
            cronTriggers.size(),
            'Should schedule only one batchable job with the rest.'
        );
        Assert.areEqual(
            initialQueuableChainSchedulableId,
            cronTriggers[0].Id,
            'The one scheduled batch job should have the same Id as the one returned from Async.getQueueableChainSchedulableId()'
        );
        List<CronTrigger> currentCronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Assert.areEqual(
            0,
            currentCronTriggers.size(),
            'The scheduled job should be deleted once finished.'
        );
    }

    @IsTest
    private static void shouldEnqueue60QueueablesWithDelaySuccessfully() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
        Id initialQueuableChainSchedulableId;
        List<CronTrigger> cronTriggers;

        Test.startTest();
        for (Integer idx = 0; idx < 60; idx++) {
            Async.queueable(q).delay(1).enqueue();
        }
        initialQueuableChainSchedulableId = Async.getQueueableChainSchedulableId();
        cronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Test.stopTest();

        Assert.areEqual(
            50,
            [SELECT COUNT() FROM Account],
            'Should have 50 job runs (50 queueable and 1 scheduled batch that was not executed yet).'
        );
        Assert.areEqual(
            1,
            cronTriggers.size(),
            'Should schedule only one batchable job with the rest.'
        );
        Assert.areEqual(
            initialQueuableChainSchedulableId,
            cronTriggers[0].Id,
            'The one scheduled batch job should have the same Id as the one returned from Async.getQueueableChainSchedulableId()'
        );
        List<CronTrigger> currentCronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Assert.areEqual(
            0,
            currentCronTriggers.size(),
            'The scheduled job should be deleted once finished.'
        );
    }

    @IsTest
    private static void shouldEnqueue60QueueablesSuccessfullyWithAllItemsFailedWithRollback() {
        FailureQueueableTest q = new FailureQueueableTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
        Id initialQueuableChainSchedulableId;
        List<CronTrigger> cronTriggers;

        Test.startTest();
        for (Integer idx = 0; idx < 60; idx++) {
            Async.queueable(q).continueOnJobExecuteFail().rollbackOnJobExecuteFail().enqueue();
        }
        initialQueuableChainSchedulableId = Async.getQueueableChainSchedulableId();
        cronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account], 'Should have no Accounts created.');
        Assert.areEqual(
            1,
            cronTriggers.size(),
            'Should schedule only one batchable job with the rest.'
        );
        Assert.areEqual(
            initialQueuableChainSchedulableId,
            cronTriggers[0].Id,
            'The one scheduled batch job should have the same Id as the one returned from Async.getQueueableChainSchedulableId()'
        );
        List<CronTrigger> currentCronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Assert.areEqual(
            0,
            currentCronTriggers.size(),
            'The scheduled job should be deleted once finished.'
        );
    }

    @IsTest
    private static void shouldEnqueue60QueueablesSuccessfullyWithAllItemsFailedWithoutRollback() {
        FailureQueueableTest q = new FailureQueueableTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
        Id initialQueuableChainSchedulableId;
        List<CronTrigger> cronTriggers;

        Test.startTest();
        for (Integer idx = 0; idx < 60; idx++) {
            Async.queueable(q).continueOnJobExecuteFail().enqueue();
        }
        initialQueuableChainSchedulableId = Async.getQueueableChainSchedulableId();
        cronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Test.stopTest();

        Assert.areEqual(50, [SELECT COUNT() FROM Account], 'Inserted Accounts are not rollbacked.');
        Assert.areEqual(
            1,
            cronTriggers.size(),
            'Should schedule only one batchable job with the rest.'
        );
        Assert.areEqual(
            initialQueuableChainSchedulableId,
            cronTriggers[0].Id,
            'The one scheduled batch job should have the same Id as the one returned from Async.getQueueableChainSchedulableId()'
        );
        List<CronTrigger> currentCronTriggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
        Assert.areEqual(
            0,
            currentCronTriggers.size(),
            'The scheduled job should be deleted once finished.'
        );
    }

    @IsTest
    private static void shouldOnlyEnqueueOneJobDueToAsyncOptions() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
        AsyncOptions options = new AsyncOptions();
        options.DuplicateSignature = QueueableDuplicateSignature.Builder()
            .addString(TEST_SIGNATURE_NAME)
            .build();

        Test.startTest();
        for (Integer idx = 0; idx < 50; idx++) {
            Async.queueable(q).asyncOptions(options).continueOnJobEnqueueFail().enqueue();
        }
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Account], 'Only one job should run.');
    }

    @IsTest
    private static void shouldFailJobOnDuplicateAsyncOptionsSignature() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        AsyncOptions options = new AsyncOptions();
        options.DuplicateSignature = QueueableDuplicateSignature.Builder()
            .addString(TEST_SIGNATURE_NAME)
            .build();

        Test.startTest();
        try {
            Async.queueable(q).asyncOptions(options).enqueue();
            Async.queueable(q).asyncOptions(options).enqueue();
            Assert.fail('Should throw duplicate signature exception.');
        } catch (Exception ex) {
            Assert.areEqual(DUPLICATE_SIGNATURE_ERROR_MESSAGE, ex.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    private static void shouldFailJobDueToExecuteFailure() {
        FailureQueueableTest failureJob = new FailureQueueableTest();

        try {
            Test.startTest();
            Async.queueable(failureJob).enqueue();
            Test.stopTest();
            Assert.fail('Should throw duplicate signature exception.');
        } catch (Exception ex) {
            Assert.areEqual(CUSTOM_ERROR_MESSAGE, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldFailToAttachFinalizerInNonChainContext() {
        QueueableTestFinalizer finalizer = new QueueableTestFinalizer();

        try {
            Test.startTest();
            Async.queueable(finalizer).attachFinalizer();
            Test.stopTest();
            Assert.fail(
                'Should throw exception when trying to attach finalizer in non-chain context.'
            );
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_CANNOT_ATTACH_FINALIZER,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldFailToEnqueueFinalizerDirectlyByEnqueueMethod() {
        QueueableTestFinalizer finalizer = new QueueableTestFinalizer();

        try {
            Test.startTest();
            Async.queueable(finalizer).enqueue();
            Test.stopTest();
            Assert.fail('Should throw exception when trying to enqueue finalizer directly.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_CANNOT_ENQUEUE_FINALIZER_DIRECTLY,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldFailToAttachFinalizerWhenQueueableJobIsNotFinalizer() {
        FinalizerErrorQueueableTest q = new FinalizerErrorQueueableTest();

        try {
            Test.startTest();
            Async.queueable(q).enqueue();
            Test.stopTest();
            Assert.fail(
                'Should throw exception when trying to attach finalizer to a non-finalizer job.'
            );
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_FINALIZER_JOB_MUST_EXTEND_FINALIZER,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldSortJobsProperly() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        job1.uniqueName = 'job1';
        job1.priority = 100;
        QueueableJobTest2 job2 = new QueueableJobTest2();
        job2.uniqueName = 'job2';
        job2.priority = 50;
        QueueableJobTest3 job3 = new QueueableJobTest3();
        job3.uniqueName = 'job3';
        job3.priority = 15;
        QueueableJobTest4 job4 = new QueueableJobTest4();
        job4.uniqueName = 'job4';
        job4.priority = 50;
        QueueableJobTest5 job5 = new QueueableJobTest5();
        job5.uniqueName = 'job5';
        QueueableJobTest6 job6 = new QueueableJobTest6();
        job6.uniqueName = 'job6';
        job6.parentCustomJobId = 'something';
        QueueableJobTest7 job7 = new QueueableJobTest7();
        job7.uniqueName = 'job7';
        job7.parentCustomJobId = 'something';
        job7.priority = 15;
        QueueableJobTest8 job8 = new QueueableJobTest8();
        job8.uniqueName = 'job8';
        job8.parentCustomJobId = 'something';
        job8.priority = 2;

        List<QueueableJob> jobs = new List<QueueableJob>{
            job1,
            job2,
            job3,
            job4,
            job5,
            job6,
            job7,
            job8
        };
        jobs.sort();
        Assert.areEqual('job8', jobs[0].uniqueName);
        Assert.areEqual('job7', jobs[1].uniqueName);
        Assert.areEqual('job6', jobs[2].uniqueName);
        Assert.areEqual('job3', jobs[3].uniqueName);
        Assert.areEqual('job2', jobs[4].uniqueName);
        Assert.areEqual('job4', jobs[5].uniqueName);
        Assert.areEqual('job1', jobs[6].uniqueName);
        Assert.areEqual('job5', jobs[7].uniqueName);
    }

    @IsTest
    private static void shouldRemoveAllDisabledJobs() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        job1.uniqueName = 'job1';
        QueueableJobTest2 job2 = new QueueableJobTest2();
        job2.uniqueName = 'job2';
        QueueableJobTest3 job3 = new QueueableJobTest3();
        job3.uniqueName = 'job3';

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                DeveloperName = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                IsDisabled__c = true
            )
        };
        chain.addJob(job1);
        chain.addJob(job2);
        chain.addJob(job3);

        Assert.isFalse(chain.jobs.isEmpty());

        chain.removeJobsThatAreDisabledAndDependentFinalizers();

        Assert.isTrue(chain.jobs.isEmpty());
    }

    @IsTest
    private static void shouldRemoveSepcificDisabledJobsWithDependentFinalizers() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();
        QueueableJobTest3 job3 = new QueueableJobTest3();
        QueueableJobTest4 job4 = new QueueableJobTest4();
        QueueableJobTest5 job5 = new QueueableJobTest5();
        QueueableJobTest6 job6 = new QueueableJobTest6();
        QueueableJobTest7 job7 = new QueueableJobTest7();
        QueueableJobTest8 job8 = new QueueableJobTest8();

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            getClassNameWithNamespaceDotPrefix(
                'AsyncTest.QueueableJobTest1'
            ) => new QueueableJobSetting__mdt(
                DeveloperName = getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest1'),
                IsDisabled__c = true
            ),
            getClassNameWithNamespaceDotPrefix(
                'AsyncTest.QueueableJobTest7'
            ) => new QueueableJobSetting__mdt(
                DeveloperName = getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest7'),
                IsDisabled__c = false
            ),
            getClassNameWithNamespaceDotPrefix(
                'AsyncTest.QueueableJobTest8'
            ) => new QueueableJobSetting__mdt(
                DeveloperName = getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest8'),
                IsDisabled__c = true
            )
        };
        chain.addJob(job1);
        chain.addJob(job2);
        chain.addJob(job3);
        chain.addJob(job4);
        chain.addJob(job5);
        chain.addJob(job6);
        chain.addJob(job7);
        chain.addJob(job8);

        // Setting finalizers after sorting, since in normal execution finalizer can be only added in the queueable chain context
        job2.parentCustomJobId = job1.customJobId;
        job3.parentCustomJobId = job1.customJobId;
        job4.parentCustomJobId = job3.customJobId;
        job5.parentCustomJobId = job4.customJobId;
        job7.parentCustomJobId = job6.customJobId;

        Assert.isFalse(chain.jobs.isEmpty());

        chain.removeJobsThatAreDisabledAndDependentFinalizers();

        Assert.areEqual(2, chain.jobs.size());
        Assert.areEqual(job6.uniqueName, chain.jobs[0].uniqueName);
        Assert.areEqual(job7.uniqueName, chain.jobs[1].uniqueName);
    }

    @IsTest
    private static void shouldCreateResultsForJob() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();

        QueueableChain chain1 = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            getClassNameWithNamespaceDotPrefix(
                'AsyncTest.QueueableJobTest1'
            ) => new QueueableJobSetting__mdt(
                DeveloperName = getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest1'),
                CreateResult__c = true
            )
        };
        QueueableChain chain2 = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            getClassNameWithNamespaceDotPrefix(
                'AsyncTest.QueueableJobTest1'
            ) => new QueueableJobSetting__mdt(
                DeveloperName = getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest1'),
                CreateResult__c = true
            )
        };

        Assert.isTrue([SELECT Id FROM AsyncResult__c].isEmpty());

        Test.startTest();
        QueueableManager.get().setChain(chain1);
        Async.Result result1 = Async.queueable(job1).enqueue();

        QueueableManager.get().setChain(chain2);
        Async.Result result2 = Async.queueable(job2).enqueue();
        Test.stopTest();

        AsyncResult__c job1Result = [
            SELECT Id, SalesforceJobId__c, CustomJobId__c, Result__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :result1.customJobId
            LIMIT 1
        ];
        Assert.areEqual(
            result1.customJobId,
            job1Result.CustomJobId__c,
            'Custom job ID should match the one from the result.'
        );
        Assert.areEqual(
            1,
            [
                    SELECT Id
                    FROM AsyncApexJob
                    WHERE Status = 'Completed' AND Id = :job1Result.SalesforceJobId__c
                ]
                .size(),
            'Should have one completed job for QueueableJobTest1.'
        );
        Assert.areEqual(
            'SUCCESS',
            job1Result.Result__c,
            'Result should be "Success" for the first job.'
        );

        Assert.isTrue(
            [
                    SELECT Id, SalesforceJobId__c, CustomJobId__c, Result__c
                    FROM AsyncResult__c
                    WHERE CustomJobId__c = :result2.customJobId
                    LIMIT 1
                ]
                .isEmpty(),
            'Should not create result for QueueableJobTest2 as it does not have CreateResult__c set to true.'
        );
        Assert.areEqual(
            1,
            [
                    SELECT Id
                    FROM AsyncApexJob
                    WHERE Status = 'Completed' AND Id = :result2.salesforceJobId
                ]
                .size(),
            'Should have one completed job for QueueableJobTest2.'
        );
    }

    @IsTest
    static void shouldScheduleEveryHourOn5Minute() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression('0 5 * * * ? *')
            .schedule();
        Test.stopTest();

        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name = :TEST_SCHEDULABLE_JOB_NAME
        ];
        Assert.areEqual(1, triggers.size(), 'Should have one trigger scheduled.');
        Assert.areEqual(
            '0 5 * * * ? *',
            triggers[0].CronExpression,
            'Cron expression should match the scheduled one.'
        );
        Assert.isNotNull(triggers[0].NextFireTime, 'Next fire time should not be null.');
        Assert.isTrue(
            Math.mod(triggers[0].NextFireTime.minute(), 5) == 0,
            'Next fire time should be every 5 minutes.'
        );
    }

    @IsTest
    static void shouldScheduleEvery10Minutes() {
        Test.startTest();
        List<Async.Result> results = Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().buildForEveryXMinutes(10))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(
            6,
            triggers.size(),
            'Should have six triggers scheduled for every 10 minutes.'
        );
        Assert.areEqual(0, triggers[0].NextFireTime.minute());
        Assert.areEqual(results[0].salesforceJobId, triggers[0].Id);
        Assert.areEqual(results[0].asyncType, Async.AsyncType.SCHEDULABLE);
        Assert.areEqual(10, triggers[1].NextFireTime.minute());
        Assert.areEqual(results[1].salesforceJobId, triggers[1].Id);
        Assert.areEqual(results[1].asyncType, Async.AsyncType.SCHEDULABLE);
        Assert.areEqual(20, triggers[2].NextFireTime.minute());
        Assert.areEqual(results[2].salesforceJobId, triggers[2].Id);
        Assert.areEqual(results[2].asyncType, Async.AsyncType.SCHEDULABLE);
        Assert.areEqual(30, triggers[3].NextFireTime.minute());
        Assert.areEqual(results[3].salesforceJobId, triggers[3].Id);
        Assert.areEqual(results[3].asyncType, Async.AsyncType.SCHEDULABLE);
        Assert.areEqual(40, triggers[4].NextFireTime.minute());
        Assert.areEqual(results[4].salesforceJobId, triggers[4].Id);
        Assert.areEqual(results[4].asyncType, Async.AsyncType.SCHEDULABLE);
        Assert.areEqual(50, triggers[5].NextFireTime.minute());
        Assert.areEqual(results[5].salesforceJobId, triggers[5].Id);
        Assert.areEqual(results[5].asyncType, Async.AsyncType.SCHEDULABLE);
    }

    @IsTest
    static void shouldScheduleBatchJobEvery30Minutes() {
        Test.startTest();
        List<Async.Result> results = Async.batchable(new AsyncTest())
            .asSchedulable()
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().buildForEveryXMinutes(30))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(
            2,
            triggers.size(),
            'Should have six triggers scheduled for every 10 minutes.'
        );
        Assert.areEqual(0, triggers[0].NextFireTime.minute());
        Assert.areEqual(results[0].salesforceJobId, triggers[0].Id);
        Assert.areEqual(results[0].asyncType, Async.AsyncType.SCHEDULABLE);
        Assert.areEqual(30, triggers[1].NextFireTime.minute());
        Assert.areEqual(results[1].salesforceJobId, triggers[1].Id);
        Assert.areEqual(results[1].asyncType, Async.AsyncType.SCHEDULABLE);
    }

    @IsTest
    static void shouldFailToScheduleEvery50Minutes() {
        Test.startTest();
        try {
            Async.schedulable(new SchedulableTest())
                .name(TEST_SCHEDULABLE_JOB_NAME)
                .cronExpression(new CronBuilder().buildForEveryXMinutes(50))
                .schedule();
            Assert.fail('Should throw exception when trying to schedule every 50 minutes.');
        } catch (Exception ex) {
            Assert.areEqual('Every X minutes must be 30 or less.', ex.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void shouldScheduleEveryHour() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyHour(10))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 10 * * * ? *', triggers[0].CronExpression);
        Assert.areEqual(10, triggers[0].NextFireTime.minute());
    }

    @IsTest
    static void shouldScheduleEvery5Hour() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyXHours(5, 25))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 25 */5 * * ? *', triggers[0].CronExpression);
        Assert.areEqual(25, triggers[0].NextFireTime.minute());
        Assert.isTrue(Math.mod(triggers[0].NextFireTime.hour(), 5) == 0);
    }

    @IsTest
    static void shouldScheduleEveryDay() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyDay(10, 30))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 30 10 * * ? *', triggers[0].CronExpression);
        Assert.areEqual(30, triggers[0].NextFireTime.minute());
        Assert.areEqual(10, triggers[0].NextFireTime.hour());
    }

    @IsTest
    static void shouldScheduleEvery3Days() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyXDays(3, 5, 25))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 25 5 */3 * ? *', triggers[0].CronExpression);
        Assert.areEqual(25, triggers[0].NextFireTime.minute());
        Assert.areEqual(5, triggers[0].NextFireTime.hour());
    }

    @IsTest
    static void shouldScheduleEveryMonth() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyMonth(3, 10, 30))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 30 10 3 * ? *', triggers[0].CronExpression);
        Assert.areEqual(30, triggers[0].NextFireTime.minute());
        Assert.areEqual(10, triggers[0].NextFireTime.hour());
        Assert.areEqual(3, triggers[0].NextFireTime.day());
    }

    @IsTest
    static void shouldScheduleEvery4Months() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyXMonths(4, 3, 5, 25))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 25 5 3 */4 ? *', triggers[0].CronExpression);
        Assert.areEqual(25, triggers[0].NextFireTime.minute());
        Assert.areEqual(5, triggers[0].NextFireTime.hour());
        Assert.areEqual(3, triggers[0].NextFireTime.day());
    }

    @IsTest
    static void shouldFailOnMissingSchedulableJob() {
        Test.startTest();
        try {
            Async.schedulable(null).schedule();
            Assert.fail('Should throw exception when trying to schedule a null schedulable job.');
        } catch (Exception ex) {
            Assert.areEqual(SchedulableManager.ERROR_MESSAGE_JOB_NOT_SET, ex.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void shouldFailOnMissingName() {
        Test.startTest();
        try {
            Async.schedulable(new SchedulableTest()).schedule();
            Assert.fail(
                'Should throw exception when trying to schedule a schedulable job without a name.'
            );
        } catch (Exception ex) {
            Assert.areEqual(SchedulableManager.ERROR_MESSAGE_JOB_NAME, ex.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void shouldFailOnMissingCronAndMinutesFromNow() {
        Test.startTest();
        try {
            Async.schedulable(new SchedulableTest()).name(TEST_SCHEDULABLE_JOB_NAME).schedule();
            Assert.fail(
                'Should throw exception when trying to schedule a schedulable job without cron expressions or minutes from now.'
            );
        } catch (Exception ex) {
            Assert.areEqual(
                SchedulableManager.ERROR_MESSAGE_CRON_AND_MINUTES_NOT_SET,
                ex.getMessage()
            );
        }
        Test.stopTest();
    }

    @IsTest
    static void shouldFailOnHavingBothCronAndMinutesFromNow() {
        Test.startTest();
        try {
            Async.batchable(new AsyncTest())
                .minutesFromNow(5)
                .asSchedulable()
                .name(TEST_SCHEDULABLE_JOB_NAME)
                .cronExpression(new CronBuilder().everyXMonths(4, 3, 5, 25))
                .schedule();
            Assert.fail(
                'Should throw exception when trying to schedule a schedulable job with both cron expressions and minutes from now.'
            );
        } catch (Exception ex) {
            Assert.areEqual(SchedulableManager.ERROR_MESSAGE_CRON_AND_MINUTES_SET, ex.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void shouldExecuteBatchJob() {
        Test.startTest();
        Async.Result result = Async.batchable(new AsyncTest()).scopeSize(100).execute();
        Test.stopTest();

        Assert.areEqual(
            1,
            [
                    SELECT Id
                    FROM AsyncApexJob
                    WHERE
                        Id = :result.salesforceJobId
                        AND ApexClass.Name = 'AsyncTest'
                        AND Status = 'Completed'
                ]
                .size(),
            'Should have one batch job executed.'
        );
        Assert.areEqual(result.asyncType, Async.AsyncType.BATCHABLE);
    }

    @IsTest
    static void shouldScheduleBatchJobIn5Minutes() {
        Datetime beforeScheduling = System.now();

        Test.startTest();
        Async.batchable(new AsyncTest())
            .scopeSize(100)
            .minutesFromNow(5)
            .asSchedulable()
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .schedule();
        Test.stopTest();

        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime, CreatedDate
            FROM CronTrigger
            WHERE CronJobDetail.Name = :TEST_SCHEDULABLE_JOB_NAME
        ];
        Assert.areEqual(1, triggers.size(), 'Should have one trigger scheduled.');
        Set<Integer> minutesFiveFromScheduling = new Set<Integer>{
            beforeScheduling.addMinutes(5).minute(),
            triggers[0].CreatedDate.addMinutes(5).minute()
        };
        Assert.isTrue(
            minutesFiveFromScheduling.contains(triggers[0].NextFireTime.minute()),
            'Next fire time should be in 5 minutes.'
        );
    }

    @IsTest
    static void shouldScheduleQueueableJobEveryDay() {
        Test.startTest();
        Async.queueable(new SuccessfulQueueableTest())
            .delay(1)
            .asSchedulable()
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyDay(10, 30))
            .schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 30 10 * * ? *', triggers[0].CronExpression);
        Assert.areEqual(30, triggers[0].NextFireTime.minute());
        Assert.areEqual(10, triggers[0].NextFireTime.hour());
    }

    @IsTest
    static void shouldFailWhenSchedulingJobWithTheSameName() {
        Test.startTest();
        try {
            SchedulableBuilder builder = Async.batchable(new AsyncTest())
                .asSchedulable()
                .name(TEST_SCHEDULABLE_JOB_NAME)
                .cronExpression(new CronBuilder().everyXMonths(4, 3, 5, 25));
            builder.schedule();
            builder.schedule();
            Assert.fail(
                'Should throw system exception when trying to schedule the job with the same name.'
            );
        } catch (Exception ex) {
            Assert.areEqual('System.AsyncException', ex.getTypeName());
        }
        Test.stopTest();
    }

    @IsTest
    static void shouldSkipWhenSchedulingJobWithTheSameName() {
        Test.startTest();
        SchedulableBuilder builder = Async.queueable(new SuccessfulQueueableTest())
            .asSchedulable()
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyDay(10, 30))
            .skipWhenAlreadyScheduled();
        builder.schedule();
        builder.schedule();
        Test.stopTest();

        String nameLike = TEST_SCHEDULABLE_JOB_NAME + '%';
        List<CronTrigger> triggers = [
            SELECT CronExpression, NextFireTime
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :nameLike
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 30 10 * * ? *', triggers[0].CronExpression);
        Assert.areEqual(30, triggers[0].NextFireTime.minute());
        Assert.areEqual(10, triggers[0].NextFireTime.hour());
    }

    @IsTest
    static void shouldSkipEveryCronOfABuilderThatIsAlreadyScheduled() {
        Assert.areEqual(4, scheduleEveryFifteenMinutesUnlessScheduled().size());

        Assert.isTrue(scheduleEveryFifteenMinutesUnlessScheduled().isEmpty());

        String namePattern = TEST_SCHEDULABLE_JOB_NAME + '%';
        Assert.areEqual(
            4,
            [
                SELECT COUNT()
                FROM CronTrigger
                WHERE State = 'WAITING' AND CronJobDetail.Name LIKE :namePattern
            ]
        );
    }

    @IsTest
    static void shouldSkipWhenOnlySomeCronsOfABuilderAreStillScheduled() {
        List<Async.Result> scheduled = scheduleEveryFifteenMinutesUnlessScheduled();
        System.abortJob(scheduled[0].salesforceJobId);

        Assert.isTrue(scheduleEveryFifteenMinutesUnlessScheduled().isEmpty());
    }

    private static List<Async.Result> scheduleEveryFifteenMinutesUnlessScheduled() {
        return Async.queueable(new SuccessfulQueueableTest())
            .asSchedulable()
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().buildForEveryXMinutes(15))
            .skipWhenAlreadyScheduled()
            .schedule();
    }

    @IsTest
    static void shouldSoftCloneTheJob() {
        String changedPrimitiveValue = 'changedPrimitiveValue';

        QueueableJobTest1 job1 = new QueueableJobTest1();
        Async.Result result1 = Async.queueable(job1).chain();

        // Complex member is passed by reference, what change the first job value
        job1.complexMember.primitiveMember = changedPrimitiveValue;
        Async.Result result2 = Async.queueable(job1).enqueue();

        QueueableJobTest1 firstEnqueuedJob = (QueueableJobTest1) result1.job;
        QueueableJobTest1 secondEnqueuedJob = (QueueableJobTest1) result2.job;

        Assert.areEqual(changedPrimitiveValue, firstEnqueuedJob.complexMember.primitiveMember);
        Assert.areEqual(changedPrimitiveValue, secondEnqueuedJob.complexMember.primitiveMember);
    }

    @IsTest
    static void shouldDeepCloneTheJob() {
        String changedPrimitiveValue = 'changedPrimitiveValue';

        QueueableJobTest1 job1 = new QueueableJobTest1();
        Async.Result result1 = Async.queueable(job1).deepClone().chain();

        // Due to above deep clone, all values above were passed by value
        job1.complexMember.primitiveMember = changedPrimitiveValue;
        Async.Result result2 = Async.queueable(job1).enqueue();

        QueueableJobTest1 firstEnqueuedJob = (QueueableJobTest1) result1.job;
        QueueableJobTest1 secondEnqueuedJob = (QueueableJobTest1) result2.job;

        Assert.areEqual(PRIMITIVE_VALUE_INITIAL, firstEnqueuedJob.complexMember.primitiveMember);
        Assert.areEqual(changedPrimitiveValue, secondEnqueuedJob.complexMember.primitiveMember);
    }

    @IsTest
    static void shouldExecuteChainedQueueableJob20Times() {
        Integer noOfChainedJobs = 20;
        Assert.areEqual(0, [SELECT COUNT() FROM Account]);

        Test.startTest();
        Async.queueable(new ChainedQueueableJob(noOfChainedJobs)).enqueue();
        Test.stopTest();

        Assert.areEqual(noOfChainedJobs, [SELECT COUNT() FROM Account]);
        Assert.areEqual(
            noOfChainedJobs,
            [
                SELECT COUNT()
                FROM AsyncApexJob
                WHERE
                    Status = 'Completed'
                    AND JobType = 'Queueable'
                    AND ApexClass.Name = 'AsyncTest'
            ]
        );
    }

    @IsTest
    static void shouldEnqueueNothingForEmptyBuilder() {
        Test.startTest();
        Async.Result result = Async.queueable().enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            [
                SELECT COUNT()
                FROM AsyncApexJob
                WHERE JobType = 'Queueable' AND ApexClass.Name = 'AsyncTest'
            ],
            'No queueable should be enqueued from an empty builder.'
        );
        Assert.areEqual(null, result.salesforceJobId, 'No salesforceJobId expected.');
        Assert.areEqual(
            0,
            result.queueableChainState.jobs.size(),
            'Chain state should report zero jobs.'
        );
    }

    @IsTest
    static void shouldEnqueueJobsOtherCallersChainedFromEmptyBuilder() {
        Async.queueable(new QueueableJobTest1()).chain();
        Async.queueable(new QueueableJobTest3()).chain();

        Test.startTest();
        Async.Result result = Async.queueable().enqueue();
        Integer stillWaiting = Async.getCurrentQueueableChainState().jobs.size();
        Test.stopTest();

        Assert.isNotNull(
            result.salesforceJobId,
            'Jobs that services chained earlier must start, not be dropped.'
        );
        Assert.areEqual(2, result.queueableChainState.jobs.size(), 'Both chained jobs run.');
        Assert.areEqual(
            QueueableManager.EnqueueType.NEW_CHAIN,
            result.queueableChainState.enqueueType,
            'An empty builder starts the chain the same way a builder with a job does.'
        );
        Assert.areEqual(0, stillWaiting, 'Nothing is left waiting once the chain has started.');
    }

    @IsTest
    static void shouldStartNothingWhenEmptyBuilderIsEnqueuedASecondTime() {
        Async.queueable(new QueueableJobTest1()).chain();

        Test.startTest();
        Async.Result first = Async.queueable().enqueue();
        Async.Result second = Async.queueable().enqueue();
        Test.stopTest();

        Assert.isNotNull(first.salesforceJobId, 'The first call starts the chain.');
        Assert.isNull(second.salesforceJobId, 'There is nothing left for the second call.');
        Assert.areEqual(0, second.queueableChainState.jobs.size(), 'No jobs, no chain.');
    }

    @IsTest
    static void shouldLeaveTheRunningChainAloneWhenEmptyBuilderIsEnqueuedInsideAJob() {
        MarkerJob after = new MarkerJob();
        after.tag = 'AFTER-EMPTY-ENQUEUE';

        Test.startTest();
        Async.queueable(new EmptyBuilderEnqueuingJob()).chain(after).enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            jobsReportedByEmptyEnqueueInsideJob,
            'Inside a running job the chain already carries everything, so there is nothing to start.'
        );
        Assert.areEqual(
            1,
            accountCount('AFTER-EMPTY-ENQUEUE'),
            'The rest of the chain still runs.'
        );
    }

    @IsTest
    static void shouldEnqueueSingleJobAddedViaChainOnEmptyBuilder() {
        QueueableJobTest1 job1 = new QueueableJobTest1();

        Test.startTest();
        Async.Result result = Async.queueable().chain(job1).enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            result.queueableChainState.jobs.size(),
            'Chain should contain the single added job.'
        );
        Assert.areNotEqual(null, result.salesforceJobId, 'A job should have been enqueued.');
    }

    @IsTest
    static void shouldEnqueueMultipleJobsAddedViaRepeatedChainOnEmptyBuilder() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();
        QueueableJobTest3 job3 = new QueueableJobTest3();

        Test.startTest();
        QueueableBuilder builder = Async.queueable();
        builder.chain(job1);
        builder.chain(job2);
        builder.chain(job3);
        Async.Result result = builder.enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            result.queueableChainState.jobs.size(),
            'Chain should contain all three jobs in the order they were added.'
        );
    }

    @IsTest
    static void shouldOnlyChainBranchesThatMatchConditionOnEmptyBuilder() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();
        QueueableJobTest3 job3 = new QueueableJobTest3();
        Boolean addJob1 = true;
        Boolean addJob2 = false;
        Boolean addJob3 = true;

        Test.startTest();
        QueueableBuilder builder = Async.queueable();
        if (addJob1) {
            builder.chain(job1);
        }
        if (addJob2) {
            builder.chain(job2);
        }
        if (addJob3) {
            builder.chain(job3);
        }
        Async.Result result = builder.enqueue();
        Test.stopTest();

        Assert.areEqual(
            2,
            result.queueableChainState.jobs.size(),
            'Only branches whose condition was true should be in the chain.'
        );
    }

    @IsTest
    static void shouldFailToSetAsyncOptionsAfterDelay() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        try {
            Async.queueable(q).delay(1).asyncOptions(new AsyncOptions());
            Assert.fail('Should throw exception when setting asyncOptions after delay.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_ASYNC_OPTIONS_AFTER_DELAY,
                ex.getMessage()
            );
        }
    }

    @IsTest
    static void shouldFailToSetDelayAfterAsyncOptions() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        try {
            Async.queueable(q).asyncOptions(new AsyncOptions()).delay(1);
            Assert.fail('Should throw exception when setting delay after asyncOptions.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_DELAY_AFTER_ASYNC_OPTIONS,
                ex.getMessage()
            );
        }
    }

    @IsTest
    static void shouldSetPriorityOnJob() {
        QueueableJobTest1 job = new QueueableJobTest1();

        Async.Result result = Async.queueable(job).priority(10).chain();

        Assert.areEqual(10, result.job.priority);
    }

    @IsTest
    static void shouldFailWhenBatchScopeSizeIsZeroOrLess() {
        try {
            Async.batchable(new AsyncTest()).scopeSize(0).execute();
            Assert.fail('Should throw exception when scope size is zero.');
        } catch (Exception ex) {
            Assert.areEqual('Scope size must be greater than zero.', ex.getMessage());
        }

        try {
            Async.batchable(new AsyncTest()).scopeSize(-1).execute();
            Assert.fail('Should throw exception when scope size is negative.');
        } catch (Exception ex) {
            Assert.areEqual('Scope size must be greater than zero.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenBatchMinutesFromNowIsZeroOrLess() {
        try {
            Async.batchable(new AsyncTest())
                .minutesFromNow(0)
                .asSchedulable()
                .name(TEST_SCHEDULABLE_JOB_NAME)
                .schedule();
            Assert.fail('Should throw exception when minutes from now is zero.');
        } catch (Exception ex) {
            Assert.areEqual('Minutes from now must be greater than zero.', ex.getMessage());
        }

        try {
            Async.batchable(new AsyncTest())
                .minutesFromNow(-5)
                .asSchedulable()
                .name(TEST_SCHEDULABLE_JOB_NAME)
                .schedule();
            Assert.fail('Should throw exception when minutes from now is negative.');
        } catch (Exception ex) {
            Assert.areEqual('Minutes from now must be greater than zero.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenBatchJobIsNull() {
        try {
            BatchableManager.get().execute(null);
            Assert.fail('Should throw exception when builder is null.');
        } catch (Exception ex) {
            Assert.areEqual('Batch job must be set.', ex.getMessage());
        }

        try {
            BatchableBuilder builder = new BatchableBuilder(new AsyncTest());
            builder.job = null;
            BatchableManager.get().execute(builder);
            Assert.fail('Should throw exception when job is null.');
        } catch (Exception ex) {
            Assert.areEqual('Batch job must be set.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldExecuteBatchWithDefaultScopeSize() {
        Test.startTest();
        Async.Result result = Async.batchable(new AsyncTest()).execute();
        Test.stopTest();

        Assert.isNotNull(result.salesforceJobId);
        Assert.areEqual(Async.AsyncType.BATCHABLE, result.asyncType);
    }

    @IsTest
    static void shouldFailWhenCronExpressionIsBlank() {
        try {
            new CronBuilder('');
            Assert.fail('Should throw exception when cron expression is blank.');
        } catch (Exception ex) {
            Assert.areEqual('Cron expression cannot be blank.', ex.getMessage());
        }

        try {
            new CronBuilder('   ');
            Assert.fail('Should throw exception when cron expression is whitespace.');
        } catch (Exception ex) {
            Assert.areEqual('Cron expression cannot be blank.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenCronExpressionHasInvalidParts() {
        try {
            new CronBuilder('0 0 * *');
            Assert.fail('Should throw exception when cron has less than 6 parts.');
        } catch (Exception ex) {
            Assert.isTrue(ex.getMessage().contains('must have 6 or 7 parts'));
        }

        try {
            new CronBuilder('0 0 * * * ? * 2024 extra');
            Assert.fail('Should throw exception when cron has more than 7 parts.');
        } catch (Exception ex) {
            Assert.isTrue(ex.getMessage().contains('must have 6 or 7 parts'));
        }
    }

    @IsTest
    static void shouldParseCronExpressionWith7Parts() {
        CronBuilder cron = new CronBuilder('0 30 10 * * ? 2025');

        Assert.areEqual('0', cron.second);
        Assert.areEqual('30', cron.minute);
        Assert.areEqual('10', cron.hour);
        Assert.areEqual('*', cron.dayOfMonth);
        Assert.areEqual('*', cron.month);
        Assert.areEqual('?', cron.dayOfWeek);
        Assert.areEqual('2025', cron.optionalYear);
    }

    @IsTest
    static void shouldBuildCronExpressionWithSetters() {
        CronBuilder cron = new CronBuilder()
            .second('30')
            .minute('15')
            .hour('8')
            .dayOfMonth('1')
            .month('6')
            .dayOfWeek('MON')
            .optionalYear('2025');

        String expression = cron.getCronExpression();
        Assert.areEqual('30 15 8 1 6 MON 2025', expression);
    }

    @IsTest
    static void shouldBuildCronExpressionWithDefaults() {
        CronBuilder cron = new CronBuilder();
        String expression = cron.getCronExpression();

        Assert.areEqual('0 0 * * * ? *', expression);
    }

    @IsTest
    static void shouldFailWhenEveryXMinutesIsZeroOrNegative() {
        try {
            new CronBuilder().buildForEveryXMinutes(0);
            Assert.fail('Should throw exception when everyXMinutes is zero.');
        } catch (Exception ex) {
            Assert.areEqual('Every X minutes must be greater than zero.', ex.getMessage());
        }

        try {
            new CronBuilder().buildForEveryXMinutes(-1);
            Assert.fail('Should throw exception when everyXMinutes is negative.');
        } catch (Exception ex) {
            Assert.areEqual('Every X minutes must be greater than zero.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenEveryXHoursIsInvalid() {
        try {
            new CronBuilder().everyXHours(0, 30);
            Assert.fail('Should throw exception when everyXHours is zero.');
        } catch (Exception ex) {
            Assert.areEqual('Every X hours must be greater than zero.', ex.getMessage());
        }

        try {
            new CronBuilder().everyXHours(13, 30);
            Assert.fail('Should throw exception when everyXHours is greater than 12.');
        } catch (Exception ex) {
            Assert.areEqual('Every X hours must be 12 or less.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenEveryXDaysIsInvalid() {
        try {
            new CronBuilder().everyXDays(0, 10, 30);
            Assert.fail('Should throw exception when everyXDays is zero.');
        } catch (Exception ex) {
            Assert.areEqual('Every X days must be greater than zero.', ex.getMessage());
        }

        try {
            new CronBuilder().everyXDays(16, 10, 30);
            Assert.fail('Should throw exception when everyXDays is greater than 15.');
        } catch (Exception ex) {
            Assert.areEqual('Every X days must be 15 or less.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenEveryXMonthsIsInvalid() {
        try {
            new CronBuilder().everyXMonths(0, 1, 10, 30);
            Assert.fail('Should throw exception when everyXMonths is zero.');
        } catch (Exception ex) {
            Assert.areEqual('Every X months must be greater than zero.', ex.getMessage());
        }

        try {
            new CronBuilder().everyXMonths(7, 1, 10, 30);
            Assert.fail('Should throw exception when everyXMonths is greater than 6.');
        } catch (Exception ex) {
            Assert.areEqual('Every X months must be 6 or less.', ex.getMessage());
        }
    }

    @IsTest
    static void shouldBuildEveryHourCron() {
        CronBuilder cron = new CronBuilder().everyHour(45);

        Assert.areEqual('45', cron.minute);
        String expression = cron.getCronExpression();
        Assert.isTrue(expression.contains('45'));
    }

    @IsTest
    static void shouldBuildEveryDayCron() {
        CronBuilder cron = new CronBuilder().everyDay(14, 30);

        Assert.areEqual('14', cron.hour);
        Assert.areEqual('30', cron.minute);
    }

    @IsTest
    static void shouldBuildEveryMonthCron() {
        CronBuilder cron = new CronBuilder().everyMonth(15, 9, 0);

        Assert.areEqual('15', cron.dayOfMonth);
        Assert.areEqual('9', cron.hour);
        Assert.areEqual('0', cron.minute);
    }

    @IsTest
    static void shouldFailWhenQueueableChainFinalizerChainIsNull() {
        try {
            new QueueableChainFinalizer(null);
            Assert.fail('Should throw exception when chain is null.');
        } catch (Exception ex) {
            Assert.areEqual('QueueableChain cannot be null', ex.getMessage());
        }
    }

    @IsTest
    static void shouldFailWhenQueueableChainSchedulableChainIsNull() {
        try {
            new QueueableChainSchedulable(null);
            Assert.fail('Should throw exception when chain is null.');
        } catch (Exception ex) {
            Assert.areEqual('QueueableChain cannot be null', ex.getMessage());
        }
    }

    @IsTest
    static void shouldGetCurrentQueueableChainState() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        Async.queueable(q).chain();
        Async.QueueableChainState state = Async.getCurrentQueueableChainState();

        Assert.isNotNull(state);
        Assert.isNotNull(state.jobs);
        Assert.areEqual(1, state.jobs.size());
    }

    @IsTest
    static void shouldGetQueueableJobContext() {
        Async.QueueableJobContext ctx = Async.getQueueableJobContext();

        Assert.isNotNull(ctx);
        Assert.isNull(ctx.currentJob);
    }

    @IsTest
    @SuppressWarnings('PMD.ApexUnitTestClassShouldHaveAsserts')
    static void shouldRemoveSchedulableJobWhenIdIsNull() {
        QueueableChainSchedulable.removeInitialQueuableChainSchedulableIfExists(null);
    }

    @IsTest
    @SuppressWarnings('PMD.ApexUnitTestClassShouldHaveAsserts,PMD.AvoidHardcodingId')
    static void shouldHandleRemoveSchedulableJobWithInvalidId() {
        QueueableChainSchedulable.removeInitialQueuableChainSchedulableIfExists(
            '001000000000000AAA'
        );
    }

    @IsTest
    static void shouldChainMultipleJobsWithBuilder() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();

        Async.queueable(job1).chain(job2).chain();

        Async.QueueableChainState state = Async.getCurrentQueueableChainState();
        Assert.areEqual(2, state.jobs.size());
    }

    @IsTest
    static void shouldReturnFirstEnqueuedJobIdWhenEnqueueAfterChainBuilder() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();

        Test.startTest();
        Async.Result ar = Async.queueable(job1).chain(job2).enqueue();
        Test.stopTest();

        Assert.isNotNull(ar);
        Assert.isNotNull(
            ar.salesforceJobId,
            'salesforceJobId must reflect the job that was actually enqueued, not the last builder argument'
        );
        Assert.areEqual(Async.AsyncType.QUEUEABLE, ar.asyncType);
        Assert.isNotNull(ar.queueableChainState);
        Assert.areEqual(2, ar.queueableChainState.jobs.size());
        Assert.areEqual(
            ar.salesforceJobId,
            ar.queueableChainState.jobs.get(0).salesforceJobId,
            'Result salesforceJobId must match the first job in the chain state'
        );
    }

    @IsTest
    static void shouldReturnFirstEnqueuedJobIdAfterMultipleChainCallsBeforeEnqueue() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        QueueableJobTest2 job2 = new QueueableJobTest2();
        QueueableJobTest3 job3 = new QueueableJobTest3();

        Async.queueable(job1).chain();
        Async.queueable(job2).chain();

        Test.startTest();
        Async.Result ar = Async.queueable(job3).enqueue();
        Test.stopTest();

        Assert.isNotNull(ar);
        Assert.isNotNull(
            ar.salesforceJobId,
            'salesforceJobId must be non-null when chain has accumulated jobs before enqueue'
        );
        Assert.isNotNull(ar.queueableChainState);
        Assert.areEqual(3, ar.queueableChainState.jobs.size());
    }

    @IsTest
    static void shouldReturnEmptyListWhenScheduleSkippedDueToDuplicate() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        String name = 'RegressionTest_SkipDuplicate_' + System.currentTimeMillis();

        Test.startTest();
        List<Async.Result> first = Async.queueable(job)
            .asSchedulable()
            .name(name)
            .cronExpression(new CronBuilder().everyDay(23, 58))
            .skipWhenAlreadyScheduled()
            .schedule();

        List<Async.Result> second = Async.queueable(job)
            .asSchedulable()
            .name(name)
            .cronExpression(new CronBuilder().everyDay(23, 58))
            .skipWhenAlreadyScheduled()
            .schedule();
        Test.stopTest();

        Assert.isNotNull(first);
        Assert.areEqual(1, first.size());
        Assert.isNotNull(
            second,
            'schedule() with skipWhenAlreadyScheduled must return an empty list, not null, when the job already exists'
        );
        Assert.isTrue(second.isEmpty());
    }

    @IsTest
    static void shouldConvertQueueableToSchedulable() {
        SuccessfulQueueableTest q = new SuccessfulQueueableTest();

        Test.startTest();
        Async.queueable(q)
            .asSchedulable()
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression(new CronBuilder().everyDay(10, 30))
            .schedule();
        Test.stopTest();

        List<CronTrigger> triggers = [
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name = :TEST_SCHEDULABLE_JOB_NAME
        ];
        Assert.areEqual(1, triggers.size());
    }

    @IsTest
    static void shouldHandleQueueableChainStateWithNullJobs() {
        Async.QueueableChainState state = new Async.QueueableChainState();

        state.setNextSalesforceJobIdFromFirstJob();
        Assert.isNull(state.nextSalesforceJobId);

        state.setNextCustomJobIdFromFirstJob();
        Assert.isNull(state.nextCustomJobId);
    }

    @IsTest
    static void shouldHandleQueueableChainStateWithEmptyJobs() {
        Async.QueueableChainState state = new Async.QueueableChainState();
        state.setJobs(new List<QueueableJob>());

        state.setNextSalesforceJobIdFromFirstJob();
        Assert.isNull(state.nextSalesforceJobId);

        state.setNextCustomJobIdFromFirstJob();
        Assert.isNull(state.nextCustomJobId);
    }

    @IsTest
    static void shouldSetEnqueueTypeOnChainState() {
        Async.QueueableChainState state = new Async.QueueableChainState();

        state.setEnqueueType(QueueableManager.EnqueueType.NEW_CHAIN);
        Assert.areEqual(QueueableManager.EnqueueType.NEW_CHAIN, state.enqueueType);

        state.setEnqueueType(QueueableManager.EnqueueType.EXISTING_CHAIN);
        Assert.areEqual(QueueableManager.EnqueueType.EXISTING_CHAIN, state.enqueueType);
    }

    @IsTest
    static void shouldCompareJobsWithBothFinalizersAndSamePriority() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        job1.parentCustomJobId = 'parent1';
        job1.priority = 10;

        QueueableJobTest2 job2 = new QueueableJobTest2();
        job2.parentCustomJobId = 'parent2';
        job2.priority = 10;

        Integer result = job1.compareTo(job2);
        Assert.areEqual(0, result);
    }

    @IsTest
    static void shouldCompareJobsWithBothNullPriorities() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        job1.priority = null;

        QueueableJobTest2 job2 = new QueueableJobTest2();
        job2.priority = null;

        Integer result = job1.compareTo(job2);
        Assert.areEqual(0, result);
    }

    @IsTest
    static void shouldCompareJobsWithOnePriorityNull() {
        QueueableJobTest1 job1 = new QueueableJobTest1();
        job1.priority = 10;

        QueueableJobTest2 job2 = new QueueableJobTest2();
        job2.priority = null;

        Integer result = job1.compareTo(job2);
        Assert.areEqual(-1, result);

        result = job2.compareTo(job1);
        Assert.areEqual(1, result);
    }

    @IsTest
    static void shouldUseSchedulableBuilderWithStringCronExpression() {
        Test.startTest();
        Async.schedulable(new SchedulableTest())
            .name(TEST_SCHEDULABLE_JOB_NAME)
            .cronExpression('0 0 12 * * ?')
            .schedule();
        Test.stopTest();

        List<CronTrigger> triggers = [
            SELECT CronExpression
            FROM CronTrigger
            WHERE CronJobDetail.Name = :TEST_SCHEDULABLE_JOB_NAME
        ];
        Assert.areEqual(1, triggers.size());
        Assert.areEqual('0 0 12 * * ? *', triggers[0].CronExpression);
    }

    @IsTest
    static void shouldBuildEveryXMinutesCrons() {
        List<CronBuilder> crons = new CronBuilder().buildForEveryXMinutes(15);

        Assert.areEqual(4, crons.size());
        Assert.areEqual('0', crons[0].minute);
        Assert.areEqual('15', crons[1].minute);
        Assert.areEqual('30', crons[2].minute);
        Assert.areEqual('45', crons[3].minute);
    }

    @IsTest
    static void shouldScheduleWithBoundaryEveryXMinutes() {
        List<CronBuilder> crons30 = new CronBuilder().buildForEveryXMinutes(30);
        Assert.areEqual(2, crons30.size());

        List<CronBuilder> crons1 = new CronBuilder().buildForEveryXMinutes(1);
        Assert.areEqual(60, crons1.size());
    }

    @IsTest
    static void shouldTestFinalizerWithSuccessViaEnqueue() {
        AsyncMock.whenFinalizer('error-handler').thenReturn(ParentJobResult.SUCCESS);

        Test.startTest();
        Async.queueable(new ParentJobWithFinalizer('error-handler')).enqueue();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
    }

    @IsTest
    static void shouldTestFinalizerWithExceptionViaEnqueue() {
        AsyncMock.whenFinalizer('error-handler').thenThrow(new DmlException('Parent job failed'));

        Test.startTest();
        Async.queueable(new ParentJobWithFinalizer('error-handler')).enqueue();
        Test.stopTest();

        Account errorLog = [SELECT Name, Description FROM Account LIMIT 1];
        Assert.areEqual('Error Log', errorLog.Name);
        Assert.areEqual('Parent job failed', errorLog.Description);
    }

    @IsTest
    static void shouldTestFinalizerDirectlyWithMockContext() {
        ErrorHandlerFinalizer finalizer = new ErrorHandlerFinalizer();
        finalizer.finalizerCtx = new AsyncMock.MockFinalizerContext()
            .setResult(ParentJobResult.UNHANDLED_EXCEPTION)
            .setException(new DmlException('Direct test error'));

        finalizer.work();

        Account errorLog = [SELECT Name, Description FROM Account LIMIT 1];
        Assert.areEqual('Error Log', errorLog.Name);
        Assert.areEqual('Direct test error', errorLog.Description);
    }

    @IsTest
    static void shouldTestQueueableWithMockContext() {
        AsyncMock.whenQueueable('account-creator').thenReturn(new AsyncMock.MockQueueableContext());

        Test.startTest();
        Async.queueable(new AccountCreatorJob('Test Account')).mockId('account-creator').enqueue();
        Test.stopTest();

        Account acc = [SELECT Name, Description FROM Account LIMIT 1];
        Assert.areEqual('Test Account', acc.Name);
        Assert.isNotNull(acc.Description);
    }

    @IsTest
    static void shouldTestQueueableDirectlyWithMockContext() {
        AccountCreatorJob job = new AccountCreatorJob('Direct Test');
        job.queueableCtx = new AsyncMock.MockQueueableContext();

        job.work();

        Account acc = [SELECT Name, Description FROM Account LIMIT 1];
        Assert.areEqual('Direct Test', acc.Name);
        Assert.isNotNull(acc.Description);
    }

    @IsTest
    static void shouldTestMultipleFinalizerInvocations() {
        AsyncMock.whenFinalizer('multi-test')
            .thenReturn(ParentJobResult.SUCCESS)
            .thenThrow(new DmlException('Second call failed'))
            .thenReturn(ParentJobResult.SUCCESS);

        Test.startTest();
        Async.queueable(new ParentJobWithFinalizer('multi-test')).enqueue();
        Async.queueable(new ParentJobWithFinalizer('multi-test')).enqueue();
        Async.queueable(new ParentJobWithFinalizer('multi-test')).enqueue();
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Account]);
        Assert.areEqual(
            'Second call failed',
            [SELECT Description FROM Account LIMIT 1].Description
        );
    }

    @IsTest
    static void shouldTestDefaultFinalizerMock() {
        AsyncMock.whenFinalizerDefault().thenReturn(ParentJobResult.SUCCESS);

        Test.startTest();
        Async.queueable(new ParentJobWithFinalizer('job-1')).enqueue();
        Async.queueable(new ParentJobWithFinalizer('job-2')).enqueue();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
    }

    @IsTest
    static void shouldResetMocks() {
        AsyncMock.whenFinalizer('test').thenReturn(ParentJobResult.SUCCESS);
        AsyncMock.whenQueueable('test').thenReturn(new AsyncMock.MockQueueableContext());
        AsyncMock.whenFinalizerDefault().thenReturn(ParentJobResult.SUCCESS);
        AsyncMock.whenQueueableDefault().thenReturn(new AsyncMock.MockQueueableContext());

        AsyncMock.reset();

        Assert.isNull(AsyncMock.getFinalizerContext('test'));
        Assert.isNull(AsyncMock.getQueueableContext('test'));
        Assert.isNull(AsyncMock.getFinalizerContext('unknown'));
        Assert.isNull(AsyncMock.getQueueableContext('unknown'));
    }

    @IsTest
    static void shouldReturnNullWhenAllMocksConsumed() {
        AsyncMock.whenFinalizer('test')
            .thenReturn(ParentJobResult.SUCCESS)
            .thenThrow(new DmlException('Error'));

        FinalizerContext ctx1 = AsyncMock.getFinalizerContext('test');
        FinalizerContext ctx2 = AsyncMock.getFinalizerContext('test');
        FinalizerContext ctx3 = AsyncMock.getFinalizerContext('test');

        Assert.areEqual(ParentJobResult.SUCCESS, ctx1.getResult());
        Assert.areEqual(ParentJobResult.UNHANDLED_EXCEPTION, ctx2.getResult());
        Assert.isNull(ctx3);
    }

    @IsTest
    static void shouldUseDefaultMockWhenSpecificMocksConsumed() {
        AsyncMock.whenFinalizerDefault().thenReturn(ParentJobResult.SUCCESS);
        AsyncMock.whenFinalizer('test').thenThrow(new DmlException('Error'));

        FinalizerContext ctx1 = AsyncMock.getFinalizerContext('test');
        FinalizerContext ctx2 = AsyncMock.getFinalizerContext('test');

        Assert.areEqual(ParentJobResult.UNHANDLED_EXCEPTION, ctx1.getResult());
        Assert.areEqual(ParentJobResult.SUCCESS, ctx2.getResult());
    }

    @IsTest
    private static void shouldComputeFixedBackoff() {
        Backoff policy = Backoff.fixed(3);
        Assert.areEqual(3, policy.delayMinutes(1));
        Assert.areEqual(3, policy.delayMinutes(5));
        Assert.areEqual(
            10,
            Backoff.fixed(20).delayMinutes(1),
            'Delay must be capped at 10 minutes.'
        );
    }

    @IsTest
    private static void shouldComputeExponentialBackoff() {
        Backoff policy = Backoff.exponential(1);
        Assert.areEqual(1, policy.delayMinutes(1));
        Assert.areEqual(2, policy.delayMinutes(2));
        Assert.areEqual(4, policy.delayMinutes(3));
        Assert.areEqual(8, policy.delayMinutes(4));
        Assert.areEqual(10, policy.delayMinutes(5), 'Should be capped at 10 minutes.');
        Assert.areEqual(10, policy.delayMinutes(9), 'Should stay capped at 10 minutes.');
    }

    @IsTest
    private static void shouldComputeExponentialJitterWithinBounds() {
        Backoff policy = Backoff.exponentialWithJitter(2);
        for (Integer attempt = 1; attempt <= 6; attempt++) {
            Integer delay = policy.delayMinutes(attempt);
            Assert.isTrue(delay >= 0, 'Delay must be non-negative.');
            Assert.isTrue(delay <= 10, 'Delay must be capped at 10 minutes.');
        }
    }

    @IsTest
    private static void shouldConfigureBackoffInsideAJobSubclass() {
        SelfConfiguringRetryJob job = new SelfConfiguringRetryJob();

        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.areEqual(1, chain.jobs[0].retryAttempt, 'The job should have been retried.');
        Assert.areEqual(
            4,
            chain.jobs[0].delay,
            'A backoff configured in the subclass constructor should drive the retry delay.'
        );
    }

    @IsTest
    private static void shouldMatchTopLevelBackoffFromTheAsyncFactory() {
        Assert.areEqual(
            Backoff.fixed(3).delayMinutes(2),
            Async.Backoff.fixed(3).delayMinutes(2),
            'Async.Backoff.fixed must delegate to Backoff.fixed.'
        );
        Assert.areEqual(
            Backoff.exponential(1).delayMinutes(4),
            Async.Backoff.exponential(1).delayMinutes(4),
            'Async.Backoff.exponential must delegate to Backoff.exponential.'
        );

        Integer jitteredDelay = Async.Backoff.exponentialWithJitter(2).delayMinutes(3);
        Assert.isTrue(
            jitteredDelay >= 4 && jitteredDelay <= 10,
            'Async.Backoff.exponentialWithJitter must stay within the exponential-plus-jitter band.'
        );
    }

    @IsTest
    private static void shouldExposeAnAsyncFactoryForEveryBackoffStrategy() {
        List<Backoff> exposedStrategies = new List<Backoff>{
            Async.Backoff.fixed(1),
            Async.Backoff.exponential(1),
            Async.Backoff.exponentialWithJitter(1)
        };

        Assert.areEqual(
            Backoff.Strategy.values().size(),
            exposedStrategies.size(),
            'A new Backoff.Strategy needs a matching Async.Backoff factory, otherwise it cannot ' +
            'be configured inside a QueueableJob subclass.'
        );
    }

    @IsTest
    private static void shouldBuildBackoffFromName() {
        Assert.isNotNull(Backoff.fromName('EXPONENTIAL', 2));
        Assert.isNotNull(Backoff.fromName('fixed', 2));
        Assert.isNull(Backoff.fromName('NOT_A_STRATEGY', 2));
        Assert.isNull(Backoff.fromName(null, 2));
    }

    @IsTest
    private static void shouldThrowOnNegativeBackoffBase() {
        try {
            Backoff.fixed(-1);
            Assert.fail('Should reject a negative base.');
        } catch (Async.IllegalArgumentException ex) {
            Assert.isTrue(ex.getMessage().contains('non-negative'));
        }
    }

    @IsTest
    private static void shouldRetryOnAnyExceptionByDefault() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.maxRetries = 2;
        job.recordFailure(new CustomException('boom'));

        Assert.isTrue(job.canRetry());
        Assert.areEqual('boom', job.failure.message, 'Failure metadata is captured.');
    }

    @IsTest
    private static void shouldMatchAnyTypeWhenNoFilter() {
        QueueableJobTest1 job = new QueueableJobTest1();

        Assert.isTrue(
            job.matchesRetryOnTypes('System.LimitException'),
            'With no retryOn filter, every type matches.'
        );
    }

    @IsTest
    private static void shouldMatchWhitelistedType() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.retryOnExceptionTypes = new Set<String>{ 'System.LimitException' };

        Assert.isTrue(job.matchesRetryOnTypes('System.LimitException'));
    }

    @IsTest
    private static void shouldNotMatchTypeOutsideWhitelist() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.maxRetries = 3;
        job.retryOnExceptionTypes = new Set<String>{ 'System.DmlException' };

        Assert.isFalse(job.matchesRetryOnTypes('System.CalloutException'));

        job.recordFailure(new CustomException('outside whitelist'));
        Assert.isFalse(job.canRetry(), 'Type outside the allowlist must not retry.');
    }

    @IsTest
    private static void shouldMatchTypeByShortName() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.retryOnExceptionTypes = new Set<String>{ 'DmlException' };

        Assert.isTrue(job.matchesRetryOnTypes('System.DmlException'));
    }

    @IsTest
    private static void shouldNotRetryWhenAttemptsExhausted() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.maxRetries = 2;
        job.recordFailure(new CustomException('boom'));
        job.retryAttempt = 2;

        Assert.isFalse(job.canRetry());
    }

    @IsTest
    private static void shouldNotRetryWhenNotFailed() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.maxRetries = 2;

        Assert.isFalse(job.canRetry());
    }

    @IsTest
    private static void shouldVetoRetryViaIsRetryableOverride() {
        NonRetryableJob job = new NonRetryableJob();
        job.maxRetries = 3;
        job.recordFailure(new CustomException('boom'));

        Assert.isFalse(job.retryDecision, 'Override vetoed the retry.');
        Assert.isFalse(job.canRetry());
    }

    @IsTest
    private static void shouldRequireBothRetryOnAndIsRetryable() {
        MessageVetoJob typeMatchedButVetoed = new MessageVetoJob();
        typeMatchedButVetoed.maxRetries = 2;
        typeMatchedButVetoed.retryOnExceptionTypes = new Set<String>{ 'CustomException' };
        typeMatchedButVetoed.recordFailure(new CustomException('permanent failure'));
        Assert.isFalse(
            typeMatchedButVetoed.canRetry(),
            'Type matched but isRetryable vetoed by message — AND blocks.'
        );

        MessageVetoJob bothPass = new MessageVetoJob();
        bothPass.maxRetries = 2;
        bothPass.retryOnExceptionTypes = new Set<String>{ 'CustomException' };
        bothPass.recordFailure(new CustomException('transient blip'));
        Assert.isTrue(bothPass.canRetry(), 'Both gates pass.');

        MessageVetoJob typeExcluded = new MessageVetoJob();
        typeExcluded.maxRetries = 2;
        typeExcluded.retryOnExceptionTypes = new Set<String>{ 'System.DmlException' };
        typeExcluded.recordFailure(new CustomException('transient blip'));
        Assert.isFalse(
            typeExcluded.canRetry(),
            'retryOn excluded the type; AND can only narrow, never broaden.'
        );
    }

    @IsTest
    private static void shouldNotRetryWhenIsRetryableOverrideThrows() {
        ThrowingClassifierJob job = new ThrowingClassifierJob();
        job.maxRetries = 2;
        job.recordFailure(new CustomException('original'));

        Assert.isFalse(job.retryDecision, 'A throwing classifier must not retry.');
        Assert.isFalse(job.canRetry());
        Assert.isTrue(
            String.isNotBlank(job.retryHistory),
            'The override failure is recorded in retry history.'
        );
    }

    @IsTest
    private static void shouldClassifyUncatchableExceptionFromFinalizer() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        job.maxRetries = 1;
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setException(new CustomException('uncatchable'))
        );
        Test.stopTest();

        Assert.isTrue(job.hasFailed, 'Reconcile marks the job failed from the finalizer.');
        Assert.areEqual(
            'uncatchable',
            job.failure.message,
            'Exception captured from the finalizer.'
        );
        Assert.areEqual(2, chain.jobs.size(), 'A finalizer-detected failure enqueues a retry.');
    }

    @IsTest
    private static void shouldRetryUnknownFailureWhenNoTypeFilter() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        job.maxRetries = 1;
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.areEqual(
            2,
            chain.jobs.size(),
            'No type filter: an unidentifiable failure is retried by default policy.'
        );
    }

    @IsTest
    private static void shouldNotRetryUnknownFailureWhenTypeFilterSet() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        job.maxRetries = 1;
        job.retryOnExceptionTypes = new Set<String>{ 'System.DmlException' };
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isTrue(job.hasFailed);
        Assert.areEqual(
            1,
            chain.jobs.size(),
            'Type filter set but failure unidentifiable: cannot confirm membership, so no retry.'
        );
    }

    @IsTest
    private static void shouldRunResetBeforeRetryOnRetryClone() {
        ResettableRetryJob job = new ResettableRetryJob();
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        job.maxRetries = 2;
        job.continueOnJobExecuteFail = true;
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.areEqual(2, chain.jobs.size(), 'A retry clone should have been inserted.');
        Assert.isTrue(
            ((ResettableRetryJob) chain.jobs[0]).wasReset,
            'resetBeforeRetry() must run on the retry clone.'
        );
        Assert.areEqual(
            1,
            ((ResettableRetryJob) chain.jobs[0]).resetAttempt,
            'resetBeforeRetry() must receive the attempt it is preparing for.'
        );
    }

    @IsTest
    private static void shouldNoLongerCallTheDeprecatedResetForRetryHook() {
        LegacyResetForRetryJob job = new LegacyResetForRetryJob();
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        job.maxRetries = 2;
        job.continueOnJobExecuteFail = true;
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.isFalse(
            ((LegacyResetForRetryJob) chain.jobs[0]).legacyHookRan,
            'resetForRetry() is superseded by Async.Retryable and must not be called.'
        );
    }

    @IsTest
    private static void shouldRejectRetryWhenTheJobDoesNotDeclareHowItResets() {
        try {
            Async.queueable(new UngatedRetryJob()).retry(2).enqueue();
            Assert.fail('A job that retries without declaring its reset must not enqueue.');
        } catch (IllegalArgumentException ex) {
            Assert.isTrue(
                ex.getMessage().contains('Async.Retryable'),
                'The gate must name the interface to implement, but was: ' + ex.getMessage()
            );
            Assert.isTrue(
                ex.getMessage().contains('restoreStateOnRetry()'),
                'The gate must name the alternative, but was: ' + ex.getMessage()
            );
            Assert.isTrue(
                ex.getMessage().contains('resetForRetry()'),
                'The gate must tell migrating users the old hook is dead, but was: ' +
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRejectAChunkJobThatDoesNotDeclareHowItResets() {
        try {
            Async.chunk(new UngatedChunkJob(), ChunkSource.of(createAccounts(2))).enqueue();
            Assert.fail('A chunk job without a declared reset must not enqueue.');
        } catch (IllegalArgumentException ex) {
            Assert.isTrue(
                ex.getMessage().contains('Async.ChunkResettable'),
                'The gate must name the interface to implement, but was: ' + ex.getMessage()
            );
            Assert.isTrue(
                ex.getMessage().contains('restoreStateOnNextChunk()'),
                'The gate must name the alternative, but was: ' + ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRetryTheFailedPageNotTheFirstOneWhenRestoringOnRetry() {
        List<Account> source = new List<Account>();
        for (Integer i = 1; i <= 6; i++) {
            source.add(new Account(Name = 'P' + i));
        }

        Test.startTest();
        Async.chunk(new RetryingChunkJob(), ChunkSource.of(source))
            .chunkSize(2)
            .retry(1)
            .restoreStateOnRetry()
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            new List<String>{ 'P1:0', 'P3:1', 'P3:1', 'P5:2' },
            chunkPagesRun,
            'The retry must replay the page that failed, from that page\'s enqueued state.'
        );
    }

    @IsTest
    private static void shouldKeepTheRestOfTheChainRunningWhenAJobTripsTheGate() {
        Test.startTest();
        Async.queueable(new GateTrippingParentJob()).continueOnJobExecuteFail().chain();
        Async.queueable(markerJob('AFTER-GATE', false)).enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            accountCount('AFTER-GATE'),
            'A misconfigured job must fail on its own without taking the chain down with it.'
        );
    }

    @IsTest
    private static void shouldNotEnqueueAnythingWhenTheGateTripsBeforeTheChainStarts() {
        Async.queueable(markerJob('NEVER-ENQUEUED', false)).chain();

        Test.startTest();
        try {
            Async.queueable(new UngatedRetryJob()).retry(2).enqueue();
            Assert.fail('The gate must reject the misconfigured job.');
        } catch (IllegalArgumentException expected) {
            Assert.isTrue(expected.getMessage().contains('Async.Retryable'), expected.getMessage());
        }
        Test.stopTest();

        Assert.areEqual(
            0,
            accountCount('NEVER-ENQUEUED'),
            'The gate fires before anything is enqueued, so the chain never starts.'
        );
    }

    @IsTest
    private static void shouldRouteToALoggerRegisteredThroughAsyncMock() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    LoggerClass__c = loggerName('RecordingLogger')
                )
            }
        );
        QueueableChain chain = new QueueableChain();
        QueueableManager.get().setChain(chain);

        chain.addJob(new SuccessfulQueueableTest());

        Assert.isTrue(
            loggedEvents.contains('enqueued:' + loggerName('SuccessfulQueueableTest') + ':null'),
            'A consumer must be able to register a logger without reaching into the framework: ' +
            loggedEvents
        );
    }

    @IsTest
    private static void shouldApplyRetryDefaultsRegisteredThroughAsyncMock() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    MaxRetries__c = 3,
                    BackoffStrategy__c = 'FIXED',
                    BackoffBaseMinutes__c = 5
                )
            }
        );
        QueueableChain chain = new QueueableChain();
        StateCarryingRetryJob job = new StateCarryingRetryJob();

        chain.addJob(job);

        Assert.areEqual(3, job.maxRetries, 'Retry settings must reach the chain through the mock.');
        Assert.areEqual(5, job.backoff.delayMinutes(1), 'Backoff settings must reach it too.');
    }

    @IsTest
    private static void shouldForgetMockedJobSettingsOnReset() {
        String nameOnlyTheMockHas = 'JobThatExistsOnlyInThisMock';
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = nameOnlyTheMockHas,
                    MaxRetries__c = 3
                )
            }
        );

        AsyncMock.reset();

        Assert.isFalse(
            QueueableJobSettings.jobSettingByName.containsKey(nameOnlyTheMockHas),
            'reset() must clear mocked settings with everything else.'
        );
    }

    @IsTest
    private static void shouldSendEveryLifecycleEventToTheRegisteredLogger() {
        QueueableChain chain = chainWithLogger(loggerName('RecordingLogger'));
        QueueableManager.get().setChain(chain);
        StateCarryingRetryJob job = (StateCarryingRetryJob) Async.queueable(
                new StateCarryingRetryJob()
            )
            .info('team', 'A')
            .chain()
            .job;
        job.maxRetries = 1;
        job.retryDecision = true;
        job.continueOnJobExecuteFail = true;

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        List<String> events = new List<String>(loggedEvents);
        Test.stopTest();

        Assert.isTrue(
            events.contains('enqueued:' + loggerName('StateCarryingRetryJob') + ':A'),
            'The enqueue event must fire and carry info(), but was: ' + events
        );
        Assert.isTrue(
            events.contains('retry:0:delay=null'),
            'A queued retry must fire onRetryEnqueued, but was: ' + events
        );
        Assert.isTrue(
            events.contains('failed:' + loggerName('StateCarryingRetryJob') + ':1'),
            'The terminal failure must fire onJobFailed, but was: ' + events
        );
    }

    @IsTest
    private static void shouldLetALoggerSubscribeToOneEventOnly() {
        QueueableChain chain = chainWithLogger(loggerName('FailureOnlyLogger'));
        QueueableManager.get().setChain(chain);
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        chain.addJob(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        List<String> events = new List<String>(loggedEvents);
        Test.stopTest();

        Assert.isTrue(events.isEmpty(), 'A logger must only receive what it implements: ' + events);
    }

    @IsTest
    private static void shouldFireTheJobsOwnListenerAndTheGlobalLoggerTogether() {
        QueueableChain chain = chainWithLogger(loggerName('RecordingLogger'));
        QueueableManager.get().setChain(chain);
        chain.addJob(new SelfLoggingJob());

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        List<String> events = new List<String>(loggedEvents);
        Test.stopTest();

        Assert.isTrue(
            events.contains('self:' + loggerName('SelfLoggingJob')),
            'The job own listener must fire, but was: ' + events
        );
        Assert.isTrue(
            events.contains('succeeded:' + loggerName('SelfLoggingJob')),
            'The registered logger must fire too, but was: ' + events
        );
    }

    @IsTest
    private static void shouldNotFailTheJobWhenTheLoggerThrows() {
        QueueableChain chain = chainWithLogger(loggerName('ThrowingLogger'));
        QueueableManager.get().setChain(chain);
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        chain.addJob(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.isFalse(job.hasFailed, 'A logger that throws must not fail the job it observed.');
    }

    @IsTest
    private static void shouldRunNormallyWhenNoLoggerIsConfigured() {
        QueueableChain chain = new QueueableChain();
        QueueableManager.get().setChain(chain);
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        chain.addJob(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.isFalse(job.hasFailed, 'No logger configured must be a silent no-op.');
        Assert.isTrue(loggedEvents.isEmpty(), 'Nothing should have been logged.');
    }

    @IsTest
    private static void shouldWarnRatherThanHaltWhenTheLoggerClassCannotBeResolved() {
        QueueableChain chain = chainWithLogger('NoSuchLoggerClass');
        QueueableManager.get().setChain(chain);
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();

        chain.addJob(job);

        Assert.isTrue(
            job.retryHistory.contains('NoSuchLoggerClass'),
            'The unresolvable class must be named, but was: ' + job.retryHistory
        );
        Assert.isTrue(
            job.retryHistory.contains('global'),
            'The warning must say the class has to be global, but was: ' + job.retryHistory
        );
    }

    @IsTest
    private static void shouldPreferAJobSpecificLoggerOverTheOrgWideDefault() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                LoggerClass__c = loggerName('RecordingLogger')
            ),
            loggerName('SuccessfulQueueableTest') => new QueueableJobSetting__mdt(
                QueueableJobName__c = loggerName('SuccessfulQueueableTest'),
                LoggerClass__c = loggerName('FailureOnlyLogger')
            )
        };
        QueueableManager.get().setChain(chain);

        chain.addJob(new SuccessfulQueueableTest());

        Assert.isTrue(
            loggedEvents.isEmpty(),
            'The job specific logger only implements OnJobFailed, so enqueue logs nothing: ' +
            loggedEvents
        );
    }

    @IsTest
    private static void shouldNotApplyCustomMetadataRetryToAJobThatDeclaresNoReset() {
        QueueableChain chain = chainWithSettings(
            new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRetries__c = 2
            )
        );
        UngatedRetryJob job = new UngatedRetryJob();

        chain.addJob(job);

        Assert.areEqual(
            0,
            job.maxRetries,
            'An admin turning retry on org-wide must not enable it for a job that never declared a reset.'
        );
        Assert.isTrue(
            job.retryHistory.contains('Async.Retryable'),
            'The job must carry the reason retry was skipped, but was: ' + job.retryHistory
        );
    }

    @IsTest
    private static void shouldNotHaltAJobWhenCustomMetadataNamesAnUnknownBackoffStrategy() {
        QueueableChain chain = chainWithSettings(
            new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRetries__c = 2,
                BackoffStrategy__c = 'expnential'
            )
        );
        StateCarryingRetryJob job = new StateCarryingRetryJob();

        chain.addJob(job);

        Assert.areEqual(2, job.maxRetries, 'Retry still applies; only the bad backoff is dropped.');
        Assert.isNull(job.backoff, 'An unknown strategy must leave backoff unset, not throw.');
        Assert.isTrue(
            job.retryHistory.contains('expnential'),
            'The typo must be named in the job history, but was: ' + job.retryHistory
        );
        Assert.isTrue(
            job.retryHistory.contains('EXPONENTIAL_JITTER'),
            'The valid strategies must still be listed, but was: ' + job.retryHistory
        );
    }

    @IsTest
    private static void shouldClampCustomMetadataRetriesAboveTheCapInsteadOfThrowing() {
        QueueableChain chain = chainWithSettings(
            new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRetries__c = QueueableManager.MAX_RETRY_CAP + 40
            )
        );
        StateCarryingRetryJob job = new StateCarryingRetryJob();

        chain.addJob(job);

        Assert.areEqual(
            QueueableManager.MAX_RETRY_CAP,
            job.maxRetries,
            'A number above the cap must clamp, not stop the job from enqueueing.'
        );
        Assert.isTrue(
            job.retryHistory.contains(String.valueOf(QueueableManager.MAX_RETRY_CAP)),
            'The clamp must be recorded, but was: ' + job.retryHistory
        );
    }

    @IsTest
    private static void shouldStillThrowWhenRetryIsAskedForInApexWithoutAReset() {
        try {
            Async.queueable(new UngatedRetryJob()).retry(2).enqueue();
            Assert.fail('Retry written in Apex is the developer own code and must still throw.');
        } catch (IllegalArgumentException ex) {
            Assert.isTrue(
                ex.getMessage().contains('Async.Retryable'),
                'Code-triggered misconfiguration keeps the loud gate, but was: ' + ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldReplayARetryFromTheEnqueuedStateWhenAsked() {
        Test.startTest();
        Async.queueable(new StateCarryingRetryJob())
            .restoreStateOnRetry()
            .continueOnJobExecuteFail()
            .retry(2)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            [SELECT COUNT() FROM Account WHERE Name = 'RETRY-SIZE-0'],
            'Every attempt must start from the state the job had when it was enqueued.'
        );
    }

    @IsTest
    private static void shouldCarryStateAcrossRetriesWithoutTheRestoreOption() {
        Test.startTest();
        Async.queueable(new StateCarryingRetryJob()).continueOnJobExecuteFail().retry(2).enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE Name = 'RETRY-SIZE-2'],
            'Without the restore option the shallow clone keeps what the last attempt left.'
        );
    }

    @IsTest
    private static void shouldReplayEveryChunkPageFromTheEnqueuedStateWhenAsked() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new StateCarryingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .restoreStateOnNextChunk()
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            [SELECT COUNT() FROM Account WHERE Name = 'CHUNK-SIZE-0'],
            'A ChunkJob deep copy must succeed and every page must start from the enqueued state.'
        );
    }

    @IsTest
    private static void shouldAllowCalloutsFromAChunkJobThatMarksItself() {
        Test.setMock(HttpCalloutMock.class, new OkCalloutMock());
        List<Account> pages = new List<Account>{
            new Account(Name = 'a'),
            new Account(Name = 'b'),
            new Account(Name = 'c'),
            new Account(Name = 'd')
        };

        Test.startTest();
        Async.chunk(new MarkerCalloutChunkJob(), ChunkSource.of(pages)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(2, chunkCalloutPages, 'Both pages must run.');
        Assert.areEqual(
            200,
            chunkCalloutStatus,
            'A ChunkJob implementing Database.AllowsCallouts must be able to call out.'
        );
    }

    @IsTest
    private static void shouldKeepCalloutCapabilityOnAClonedChunkPage() {
        MarkerCalloutChunkJob job = new MarkerCalloutChunkJob();
        job.deepClone = true;

        Assert.isTrue(
            job.cloneJob() instanceof Database.AllowsCallouts,
            'The next page and any retry are clones, so they must stay allowed to call out.'
        );
    }

    @IsTest
    private static void shouldCallResetBeforeNextChunkWithThePageItIsPreparing() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new StateCarryingChunkJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            [SELECT COUNT() FROM Account WHERE Name LIKE 'CHUNK-SIZE-%'],
            'Three pages of two records each must run.'
        );
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE Name = 'CHUNK-SIZE-0'],
            'Only the first page starts empty when the reset hook records rather than clears.'
        );
    }

    @IsTest
    private static void shouldRejectNegativeRetryCount() {
        try {
            Async.queueable(new QueueableJobTest1()).retry(-1);
            Assert.fail('Should reject a negative retry count.');
        } catch (Exception ex) {
            Assert.areEqual(QueueableManager.ERROR_MESSAGE_INVALID_MAX_RETRIES, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldRejectRetryCountAboveCap() {
        try {
            Async.queueable(new QueueableJobTest1()).retry(QueueableManager.MAX_RETRY_CAP + 1);
            Assert.fail('Should reject a retry count above the framework cap.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_MAX_RETRIES_EXCEEDS_CAP,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRegisterRetryOnExceptionTypes() {
        Test.startTest();
        Async.Result result = Async.queueable(new QueueableJobTest1())
            .retry(2)
            .retryOn(DmlException.class)
            .retryOn(CalloutException.class)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(2, result.job.retryOnExceptionTypes.size());
    }

    @IsTest
    private static void shouldApplyRetryDefaultsFromCmdt() {
        QueueableJobTest1 job = new QueueableJobTest1();

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                DeveloperName = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRetries__c = 3,
                BackoffStrategy__c = 'EXPONENTIAL',
                BackoffBaseMinutes__c = 2,
                RetryableExceptions__c = 'System.DmlException, System.CalloutException'
            )
        };
        chain.addJob(job);

        Assert.areEqual(3, job.maxRetries);
        Assert.isNotNull(job.backoff);
        Assert.areEqual(2, job.retryOnExceptionTypes.size());
        Assert.isTrue(job.retryOnExceptionTypes.contains('System.DmlException'));
    }

    @IsTest
    private static void shouldNotOverrideExplicitRetryWithCmdt() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.maxRetries = 5;

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                DeveloperName = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRetries__c = 3
            )
        };
        chain.addJob(job);

        Assert.areEqual(5, job.maxRetries, 'Explicit fluent config must win over CMDT.');
    }

    @IsTest
    private static void shouldReEnqueueRetryJobOnFailure() {
        FailureQueueableTest job = new FailureQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        job.maxRetries = 2;
        job.backoff = Backoff.fixed(5);
        job.continueOnJobExecuteFail = true;
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.areEqual(2, chain.jobs.size(), 'A retry clone should have been inserted.');
        Assert.areEqual(1, chain.jobs[0].retryAttempt);
        Assert.areEqual(5, chain.jobs[0].delay, 'Backoff delay should be applied to the retry.');
        Assert.isTrue(
            String.isNotBlank(chain.jobs[0].retryHistory),
            'Retry history should be recorded.'
        );
    }

    @IsTest
    private static void shouldRetryFailedQueueableUntilExhausted() {
        Assert.areEqual(0, [SELECT COUNT() FROM Account]);

        Test.startTest();
        Async.queueable(new FailureQueueableTest()).continueOnJobExecuteFail().retry(2).enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            [SELECT COUNT() FROM Account],
            'Original run plus 2 retries should each execute work() once.'
        );
    }

    @IsTest
    private static void shouldNotRetryWhenNotConfigured() {
        Assert.areEqual(0, [SELECT COUNT() FROM Account]);

        Test.startTest();
        Async.queueable(new FailureQueueableTest()).continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account],
            'No retry config means a single execution.'
        );
    }

    @IsTest
    private static void shouldRunDependentJobWhenRequiredOutcomeMatches() {
        SuccessfulQueueableTest jobA = new SuccessfulQueueableTest();
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        jobB.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.SUCCESS)
        };
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.isFalse(jobB.isProcessed, 'Dependent job should not be skipped.');
        Assert.isNotNull(jobB.salesforceJobId, 'Dependent job should be enqueued.');
    }

    @IsTest
    private static void shouldSkipDependentJobWhenRequiredOutcomeMismatches() {
        FailureQueueableTest jobA = new FailureQueueableTest();
        jobA.continueOnJobExecuteFail = true;
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        jobB.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.SUCCESS)
        };
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isTrue(
            jobB.isProcessed,
            'Dependent job should be skipped when its dependency failed.'
        );
        Assert.isNull(jobB.salesforceJobId, 'Skipped job should not be enqueued.');
    }

    @IsTest
    private static void shouldRunCompensationJobWhenDependencyFails() {
        FailureQueueableTest jobA = new FailureQueueableTest();
        jobA.continueOnJobExecuteFail = true;
        SuccessfulQueueableTest compensation = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        compensation.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.FAILURE)
        };
        chain.addJob(compensation);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isFalse(
            compensation.isProcessed,
            'Compensation job should run when dependency failed.'
        );
        Assert.isNotNull(compensation.salesforceJobId, 'Compensation job should be enqueued.');
    }

    @IsTest
    private static void shouldRunFinishedDependencyRegardlessOfOutcome() {
        FailureQueueableTest jobA = new FailureQueueableTest();
        jobA.continueOnJobExecuteFail = true;
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        jobB.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.COMPLETED)
        };
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isFalse(jobB.isProcessed, 'finished() should match a failed dependency.');
        Assert.isNotNull(jobB.salesforceJobId);
    }

    @IsTest
    private static void shouldCascadeSkipToTransitiveDependents() {
        FailureQueueableTest jobA = new FailureQueueableTest();
        jobA.continueOnJobExecuteFail = true;
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();
        SuccessfulQueueableTest jobC = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        jobB.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.SUCCESS)
        };
        chain.addJob(jobB);
        jobC.dependencies = new List<Async.Dependency>{
            dependencyOn(jobB.customJobId, Async.Outcome.SUCCESS)
        };
        chain.addJob(jobC);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isTrue(jobB.isProcessed, 'B skipped because A failed.');
        Assert.isTrue(jobC.isProcessed, 'C skipped because B never ran.');
        Assert.isNull(jobC.salesforceJobId);
    }

    @IsTest
    private static void shouldResolveAfterPreviousToPriorJob() {
        Async.Result result = Async.queueable(new SuccessfulQueueableTest())
            .chain(new SuccessfulQueueableTest())
            .dependsOn(Async.afterPrevious().succeeded())
            .chain();

        QueueableJob dependent = result.queueableChainState.jobs[1];
        Assert.areEqual(1, dependent.dependencies.size());
        Assert.isTrue(dependent.dependencies[0].previous);
        Assert.areEqual(
            result.queueableChainState.jobs[0].customJobId,
            dependent.dependencies[0].resolvedTargetCustomJobId,
            'afterPrevious() should resolve to the preceding job.'
        );
    }

    @IsTest
    private static void shouldResolveAfterResultToTargetJob() {
        Async.Result first = Async.queueable(new SuccessfulQueueableTest()).chain();
        Async.Result result = Async.queueable(new SuccessfulQueueableTest())
            .dependsOn(Async.after(first).succeeded())
            .chain();

        QueueableJob dependent = result.queueableChainState.jobs[1];
        Assert.areEqual(
            first.customJobId,
            dependent.dependencies[0].resolvedTargetCustomJobId,
            'after(Result) should resolve to the dependency job customJobId.'
        );
    }

    @IsTest
    private static void shouldRejectAfterPreviousWithoutPriorJob() {
        try {
            Async.queueable(new SuccessfulQueueableTest())
                .dependsOn(Async.afterPrevious().succeeded());
            Assert.fail('Should reject afterPrevious() with no preceding job.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_DEPENDS_ON_PREVIOUS_WITHOUT_JOB,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRejectDependencyWithoutOutcome() {
        try {
            Async.queueable(new SuccessfulQueueableTest()).dependsOn(Async.after('a'));
            Assert.fail('Should reject a dependency missing a required outcome.');
        } catch (Exception ex) {
            Assert.areEqual(QueueableManager.ERROR_MESSAGE_INVALID_DEPENDENCY, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldRollbackAndContinueWhenOnlyRollbackFlagSet() {
        Test.startTest();
        Async.queueable(new FailureQueueableTest())
            .rollbackOnJobExecuteFail()
            .chain(new SuccessfulQueueableTest())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account],
            'Failing job DML rolled back; chain continued to the next job, which committed.'
        );
    }

    @IsTest
    private static void shouldReconcileOutcomeFromFinalizerContext() {
        SuccessfulQueueableTest jobA = new SuccessfulQueueableTest();
        SuccessfulQueueableTest compensation = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        compensation.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.FAILURE)
        };
        chain.addJob(compensation);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isTrue(jobA.hasFailed, 'Failure should be reconciled from the FinalizerContext.');
        Assert.isFalse(
            compensation.isProcessed,
            'Compensation runs because the reconciled outcome is FAILURE.'
        );
        Assert.isNotNull(compensation.salesforceJobId);
    }

    @IsTest
    private static void shouldStopChainSkippingRemainingJobs() {
        SuccessfulQueueableTest jobA = new SuccessfulQueueableTest();
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Async.stopChain();

        Assert.isTrue(jobA.isProcessed);
        Assert.isTrue(jobB.isProcessed);
        Assert.isFalse(chain.hasNextJob(), 'No jobs remain after stopChain().');
    }

    @IsTest
    private static void shouldSkipJobByCustomJobId() {
        SuccessfulQueueableTest jobA = new SuccessfulQueueableTest();
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Async.skipJob(jobB.customJobId);

        Assert.isFalse(jobA.isProcessed, 'Other jobs are untouched.');
        Assert.isTrue(jobB.isProcessed, 'The targeted job is skipped.');
    }

    @IsTest
    private static void shouldRejectSkipJobWithUnknownCustomJobId() {
        QueueableChain chain = new QueueableChain();
        chain.addJob(new SuccessfulQueueableTest());
        QueueableManager.get().setChain(chain);

        try {
            Async.skipJob('nope');
            Assert.fail('Should reject skipping an unknown custom job id.');
        } catch (Exception ex) {
            Assert.isTrue(ex.getMessage().contains('nope'));
        }
    }

    @IsTest
    private static void shouldStopChainFromAttachedFinalizer() {
        Test.startTest();
        Async.queueable(new ChainStoppingJob()).chain(new SuccessfulQueueableTest()).enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account],
            'Downstream job is skipped after the finalizer stopped the chain.'
        );
    }

    @IsTest
    private static void shouldCreateCompletedResultWithIdentityFields() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, ClassName__c, ChainId__c, RetryAttempts__c, Result__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :job.customJobId
        ];
        Assert.areEqual(QueueableManager.STATUS_COMPLETED, result.Status__c);
        Assert.isTrue(result.ClassName__c.contains('SuccessfulQueueableTest'));
        Assert.isNotNull(result.ChainId__c);
        Assert.areEqual(0, result.RetryAttempts__c);
        Assert.areEqual('SUCCESS', result.Result__c);
    }

    @IsTest
    private static void shouldCreateSkippedDependencyResultLinkedToBlocker() {
        FailureQueueableTest jobA = new FailureQueueableTest();
        jobA.continueOnJobExecuteFail = true;
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        chain.addJob(jobA);
        jobB.dependencies = new List<Async.Dependency>{
            dependencyOn(jobA.customJobId, Async.Outcome.SUCCESS)
        };
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        AsyncResult__c aResult = [
            SELECT Id, Status__c, ChainId__c, ExceptionType__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :jobA.customJobId
        ];
        AsyncResult__c bResult = [
            SELECT
                Status__c,
                SkipReason__c,
                DependsOnResult__c,
                RequiredOutcome__c,
                ActualOutcome__c,
                ChainId__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :jobB.customJobId
        ];

        Assert.areEqual(QueueableManager.STATUS_FAILED, aResult.Status__c);
        Assert.isNotNull(aResult.ExceptionType__c, 'Failed job records the exception type.');
        Assert.areEqual(QueueableManager.STATUS_SKIPPED_DEPENDENCY, bResult.Status__c);
        Assert.areEqual(
            aResult.Id,
            bResult.DependsOnResult__c,
            'B links to the result that blocked it.'
        );
        Assert.areEqual('SUCCESS', bResult.RequiredOutcome__c);
        Assert.areEqual('FAILURE', bResult.ActualOutcome__c);
        Assert.isNotNull(bResult.SkipReason__c);
        Assert.areEqual(aResult.ChainId__c, bResult.ChainId__c, 'Both rows share the chain id.');
    }

    @IsTest
    private static void shouldCreateDisabledSkipResult() {
        QueueableJobTest1 job = new QueueableJobTest1();

        QueueableChain chain = new QueueableChain();
        Map<String, QueueableJobSetting__mdt> settings = resultsEnabledForAll();
        settings.put(
            getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest1'),
            new QueueableJobSetting__mdt(
                DeveloperName = getClassNameWithNamespaceDotPrefix('AsyncTest.QueueableJobTest1'),
                IsDisabled__c = true
            )
        );
        QueueableJobSettings.jobSettingByName = settings;
        chain.addJob(job);

        Test.startTest();
        chain.removeJobsThatAreDisabledAndDependentFinalizers();
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, SkipReason__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :job.customJobId
        ];
        Assert.areEqual(QueueableManager.STATUS_SKIPPED_DISABLED, result.Status__c);
        Assert.isNotNull(result.SkipReason__c);
    }

    @IsTest
    private static void shouldGateChainOnDependencyOutcomesEndToEnd() {
        Test.startTest();
        Async.Result a = Async.queueable(markerJob('A', true)).continueOnJobExecuteFail().chain();
        Async.queueable(markerJob('B', false)).dependsOn(Async.after(a).succeeded()).chain();
        Async.queueable(markerJob('C', false)).dependsOn(Async.after(a).failed()).enqueue();
        Test.stopTest();

        Assert.areEqual(1, accountCount('A'), 'A ran (and committed despite failing).');
        Assert.areEqual(0, accountCount('B'), 'B is skipped: it needs A to succeed, but A failed.');
        Assert.areEqual(1, accountCount('C'), 'C runs: it is the compensation for A failing.');
    }

    @IsTest
    private static void shouldRecordChainResultsEndToEnd() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        QueueableManager.get().setChain(chain);

        Test.startTest();
        Async.Result a = Async.queueable(markerJob('A', true)).continueOnJobExecuteFail().chain();
        Async.queueable(markerJob('B', false)).dependsOn(Async.after(a).succeeded()).chain();
        Async.queueable(markerJob('C', false)).dependsOn(Async.after(a).failed()).enqueue();
        Test.stopTest();

        Map<String, AsyncResult__c> byStatus = new Map<String, AsyncResult__c>();
        Set<String> chainIds = new Set<String>();
        for (AsyncResult__c result : [
            SELECT
                Status__c,
                ChainId__c,
                DependsOnResult__c,
                ExceptionType__c,
                RequiredOutcome__c,
                ActualOutcome__c
            FROM AsyncResult__c
        ]) {
            byStatus.put(result.Status__c, result);
            chainIds.add(result.ChainId__c);
        }

        Assert.areEqual(3, byStatus.size(), 'One result row per job (ran and skipped).');
        Assert.areEqual(1, chainIds.size(), 'All rows share one ChainId.');

        AsyncResult__c failed = byStatus.get(QueueableManager.STATUS_FAILED);
        AsyncResult__c skipped = byStatus.get(QueueableManager.STATUS_SKIPPED_DEPENDENCY);
        Assert.isNotNull(byStatus.get(QueueableManager.STATUS_COMPLETED), 'C completed.');
        Assert.isNotNull(failed.ExceptionType__c, 'Failed row captures the exception type.');
        Assert.areEqual(
            failed.Id,
            skipped.DependsOnResult__c,
            'Skipped B links to the result that blocked it (A).'
        );
        Assert.areEqual('SUCCESS', skipped.RequiredOutcome__c);
        Assert.areEqual('FAILURE', skipped.ActualOutcome__c);
    }

    @IsTest
    private static void shouldRunLinearDependencyChainEndToEnd() {
        Test.startTest();
        Async.queueable(markerJob('X', false))
            .chain(markerJob('Y', false))
            .dependsOn(Async.afterPrevious().succeeded())
            .chain(markerJob('Z', false))
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(1, accountCount('X'));
        Assert.areEqual(1, accountCount('Y'), 'Y runs after X succeeds.');
        Assert.areEqual(1, accountCount('Z'), 'Z runs after Y succeeds.');
    }

    @IsTest
    private static void shouldSkipDownstreamWhenLinearDependencyFailsEndToEnd() {
        Test.startTest();
        Async.queueable(markerJob('X', true))
            .continueOnJobExecuteFail()
            .chain(markerJob('Y', false))
            .dependsOn(Async.afterPrevious().succeeded())
            .chain(markerJob('Z', false))
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(1, accountCount('X'), 'X ran (committed despite failing).');
        Assert.areEqual(0, accountCount('Y'), 'Y skipped: X failed.');
        Assert.areEqual(0, accountCount('Z'), 'Z skipped transitively: Y never ran.');
    }

    @IsTest
    private static void shouldRecordRetryHistoryOnExhaustionEndToEnd() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        QueueableManager.get().setChain(chain);

        Test.startTest();
        Async.queueable(markerJob('R', true)).continueOnJobExecuteFail().retry(2).enqueue();
        Test.stopTest();

        Assert.areEqual(3, accountCount('R'), 'Original run plus 2 retries each execute work().');

        AsyncResult__c result = [
            SELECT Status__c, RetryAttempts__c, RetryHistory__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(
            QueueableManager.STATUS_FAILED,
            result.Status__c,
            'Only the final, exhausted attempt produces a result row.'
        );
        Assert.areEqual(2, result.RetryAttempts__c);
        Assert.isTrue(String.isNotBlank(result.RetryHistory__c), 'Retry history is recorded.');
    }

    @IsTest
    private static void shouldRunConsumerFinalizerOnceWhenRetriesAreExhausted() {
        Test.startTest();
        Async.queueable(new FinalizerAttachingRetryJob())
            .continueOnJobExecuteFail()
            .retry(2)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            accountCount('RETRY-PARENT'),
            'Original run plus 2 retries each execute work().'
        );
        Assert.areEqual(
            1,
            accountCount('RETRY-FINALIZER'),
            'Re-attaching on every attempt must not queue one finalizer per attempt.'
        );
    }

    @IsTest
    private static void shouldChainFollowUpJobOnceWhenRetriesAreExhausted() {
        Test.startTest();
        Async.queueable(new JobChainingRetryJob()).continueOnJobExecuteFail().retry(2).enqueue();
        Test.stopTest();

        Assert.areEqual(
            3,
            accountCount('CHAIN-PARENT'),
            'Original run plus 2 retries each execute work().'
        );
        Assert.areEqual(
            1,
            accountCount('CHAIN-FOLLOWUP'),
            'Re-chaining on every attempt must not queue one follow-up per attempt.'
        );
    }

    @IsTest
    private static void shouldDiscardJobsChainedByAnAttemptWhoseTransactionRolledBack() {
        ChainingFailureJob job = new ChainingFailureJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        Assert.areEqual(2, chain.jobs.size(), 'work() chained a follow-up before failing.');
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        Test.stopTest();

        Assert.areEqual(
            1,
            chain.jobs.size(),
            'Salesforce rolls back a plain System.enqueueJob when the transaction dies, and so must we.'
        );
    }

    @IsTest
    private static void shouldDiscardJobsChainedByTheFinalAttemptWhenItRolledBack() {
        ChainingFailureJob job = new ChainingFailureJob();
        QueueableChain chain = chainRunning(job);
        job.maxRetries = 1;
        job.retryDecision = true;
        job.continueOnJobExecuteFail = true;

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        Integer followUpsAfterFinalAttempt = followUpsLeftIn(chain);
        Test.stopTest();

        Assert.areEqual(
            0,
            followUpsAfterFinalAttempt,
            'The last attempt rolled back, so the work it chained must roll back with it.'
        );
    }

    @IsTest
    private static void shouldKeepJobsChainedByTheFinalAttemptWhenItCommitted() {
        ChainingFailureJob job = new ChainingFailureJob();
        QueueableChain chain = chainRunning(job);
        job.maxRetries = 1;
        job.retryDecision = true;
        job.continueOnJobExecuteFail = true;

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.areEqual(
            1,
            followUpsLeftIn(chain),
            'A committed final attempt keeps what it chained, exactly once across all attempts.'
        );
    }

    @IsTest
    private static void shouldDiscardJobsChainedByAnAttemptThatRolledItselfBack() {
        ChainingFailureJob job = new ChainingFailureJob();
        job.rollbackOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.areEqual(
            1,
            chain.jobs.size(),
            'rollbackOnJobExecuteFail discards the DML, so it must discard the chained work too.'
        );
    }

    @IsTest
    private static void shouldKeepJobsChainedByAnAttemptThatCommitted() {
        ChainingFailureJob job = new ChainingFailureJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.areEqual(
            2,
            chain.jobs.size(),
            'continueOnJobExecuteFail commits the partial work, so the chained job stands.'
        );
    }

    @IsTest
    private static void shouldKeepChainSiblingsQueuedBeforeTheFailedAttempt() {
        ChainingFailureJob job = new ChainingFailureJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);
        chain.addJob(markerJob('SIBLING', false));

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        Test.stopTest();

        Assert.areEqual(
            2,
            chain.jobs.size(),
            'Only what the attempt itself added is discarded; jobs queued before it still run.'
        );
    }

    @IsTest
    private static void shouldKeepAnAttachedFinalizerWhenTheAttemptRolledBack() {
        Test.startTest();
        Async.queueable(new FinalizerAndJobChainingFailureJob())
            .rollbackOnJobExecuteFail()
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            accountCount('RETRY-FINALIZER'),
            'attachFinalizer survives a rollback, matching System.attachFinalizer.'
        );
        Assert.areEqual(
            0,
            accountCount('ROLLED-BACK-FOLLOWUP'),
            'A job chained by the rolled back attempt must never run.'
        );
    }

    @IsTest
    private static void shouldRestoreTheChainWhenTheAttemptThatStoppedItRolledBack() {
        ChainStoppingFailureJob job = new ChainStoppingFailureJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);
        MarkerJob successor = markerJob('SUCCESSOR', false);
        chain.addJob(successor);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        Assert.areEqual(
            QueueableManager.STATUS_SKIPPED_CHAIN_STOPPED,
            successor.skipStatus,
            'stopChain() marks the successor while the attempt is still running.'
        );
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        Test.stopTest();

        Assert.isNull(
            successor.skipStatus,
            'A rolled back stopChain() must not skip the successor.'
        );
        Assert.isFalse(successor.isProcessed, 'The successor is queued again, not consumed.');
    }

    @IsTest
    private static void shouldKeepTheChainStoppedWhenTheAttemptThatStoppedItCommitted() {
        ChainStoppingFailureJob job = new ChainStoppingFailureJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);
        MarkerJob successor = markerJob('SUCCESSOR', false);
        chain.addJob(successor);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.areEqual(
            QueueableManager.STATUS_SKIPPED_CHAIN_STOPPED,
            successor.skipStatus,
            'The stop committed with the rest of the attempt, so it stands.'
        );
    }

    @IsTest
    private static void shouldRestoreASkippedJobWhenTheAttemptThatSkippedItRolledBack() {
        JobSkippingFailureJob job = new JobSkippingFailureJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);
        MarkerJob target = markerJob('TARGET', false);
        chain.addJob(target);
        job.targetCustomJobId = target.customJobId;

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        Test.stopTest();

        Assert.isNull(target.skipStatus, 'A rolled back skipJob() must not skip the target.');
    }

    @IsTest
    private static void shouldNotLeakAStoppedChainFromAnAttemptThatWillBeRetried() {
        ChainStoppingFailureJob job = new ChainStoppingFailureJob();
        job.continueOnJobExecuteFail = true;
        job.maxRetries = 1;
        QueueableChain chain = chainRunning(job);
        MarkerJob successor = markerJob('SUCCESSOR', false);
        chain.addJob(successor);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
        Test.stopTest();

        Assert.isNull(
            successor.skipStatus,
            'The retry throws the attempt away, so its stopChain() must not reach the next attempt.'
        );
    }

    @IsTest
    private static void shouldDeepCloneAJobThatIsAlreadyRunningInAChain() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.deepClone = true;
        QueueableChain chain = chainWithEnqueuedJob(job);
        job.queueableCtx = new AsyncMock.MockQueueableContext();
        job.finalizerCtx = new AsyncMock.MockFinalizerContext();
        job.backoff = Async.Backoff.exponential(2);
        job.dependencies = new List<Async.Dependency>{ Async.afterPrevious().succeeded() };

        Test.startTest();
        QueueableJob copy = job.cloneJob();
        Test.stopTest();

        Assert.isNotNull(copy, 'A job that is already running must still be deep cloneable.');
        Assert.areEqual(chain, job.chain, 'The source job is left untouched by the clone.');
        Assert.isNotNull(job.queueableCtx, 'The source job is left untouched by the clone.');
        Assert.isNull(copy.chain, 'The clone stays detached until it is enqueued.');
        Assert.isNull(copy.queueableCtx, 'The clone gets a fresh context when it runs.');
        Assert.isNotNull(copy.backoff, 'Retry configuration is put back on the clone.');
        Assert.isNotNull(copy.dependencies, 'Dependencies are put back on the clone.');
        Assert.areEqual(
            Async.Outcome.SUCCESS,
            copy.dependencies[0].requiredOutcome,
            'The dependency survives the round trip intact.'
        );

        job.dependencies[0].failed();

        Assert.areEqual(
            Async.Outcome.SUCCESS,
            copy.dependencies[0].requiredOutcome,
            'deepClone() must isolate the copy: mutating the source dependency cannot reach it.'
        );
    }

    @IsTest
    private static void shouldStillSeeThePlatformWordingDeepCloneGuidanceBranchesOn() {
        SelfReferencingJob cyclic = new SelfReferencingJob();
        cyclic.self = cyclic;
        try {
            JSON.serialize(cyclic);
            Assert.fail('A cycle must still fail to serialize.');
        } catch (JSONException ex) {
            Assert.isTrue(
                ex.getMessage().contains('Cycle detected'),
                'deepCloneFailureMessage() branches on this wording. If Salesforce changed it, ' +
                'update the branch, not this assertion.'
            );
        }

        AbstractFieldHoldingJob abstractlyTyped = new AbstractFieldHoldingJob();
        abstractlyTyped.held = new SuccessfulQueueableTest();
        try {
            JSON.deserialize(JSON.serialize(abstractlyTyped), AbstractFieldHoldingJob.class);
            Assert.fail('An interface-typed field must still fail to deserialize.');
        } catch (TypeException ex) {
            Assert.isTrue(
                ex.getMessage().contains('Cannot deserialize JSON as abstract type'),
                'deepCloneFailureMessage() branches on this wording.'
            );
        }
    }

    @IsTest
    private static void shouldTellTheDeveloperHowToFixASelfReferencingJob() {
        SelfReferencingJob job = new SelfReferencingJob();
        job.self = job;
        job.deepClone = true;

        try {
            job.cloneJob();
            Assert.fail('A cycle in the job must be reported.');
        } catch (IllegalArgumentException ex) {
            Assert.isTrue(ex.getMessage().contains('Cycle detected'), 'The cause is named.');
            Assert.isTrue(
                ex.getMessage().contains('Break the cycle'),
                'The message has to say what to do, not just what broke.'
            );
        }
    }

    @IsTest
    private static void shouldTellTheDeveloperHowToFixAnAbstractlyTypedField() {
        AbstractFieldHoldingJob job = new AbstractFieldHoldingJob();
        job.held = new SuccessfulQueueableTest();
        job.deepClone = true;

        try {
            job.cloneJob();
            Assert.fail('An abstractly typed field must be reported.');
        } catch (IllegalArgumentException ex) {
            Assert.isTrue(
                ex.getMessage().contains('Cannot deserialize JSON as abstract type'),
                'The cause is named.'
            );
            Assert.isTrue(
                ex.getMessage().contains('Mark that field transient'),
                'The message has to say what to do.'
            );
        }
    }

    @IsTest
    private static void shouldDeepCloneAJobHoldingAsyncLibTypes() {
        AsyncLibTypeHoldingJob job = new AsyncLibTypeHoldingJob();
        job.deepClone = true;
        job.heldResult = new Async.Result((Id) null);
        job.heldBackoff = Backoff.fixed(1);
        job.heldDependency = Async.afterPrevious().succeeded();

        AsyncLibTypeHoldingJob copy = (AsyncLibTypeHoldingJob) job.cloneJob();

        Assert.isNotNull(copy.heldResult, 'A consumer may keep an Async.Result on their job.');
        Assert.isNotNull(copy.heldBackoff, 'A consumer may keep a Backoff on their job.');
        Assert.isNotNull(
            copy.heldDependency,
            'A consumer may keep an Async.Dependency on their job.'
        );
    }

    @IsTest
    private static void shouldRecordWhyAGovernorFailureWasNotRetried() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        job.maxRetries = 2;
        job.retryOnExceptionTypes = new Set<String>{ 'System.LimitException' };

        // A governor limit reaches the finalizer wrapped as AsyncException, never as LimitException.
        job.recordFailure(new AsyncException('System.LimitException: Too many SOQL queries: 201'));

        Assert.isFalse(job.retryDecision, 'AsyncException does not match retryOn(LimitException).');
        Assert.isTrue(
            job.retryHistory.contains('is not in retryOn'),
            'The mismatch has to be visible, it is the least obvious one there is.'
        );
    }

    @IsTest
    private static void shouldRetryADeepClonedJob() {
        DeepCloneRetryJob job = new DeepCloneRetryJob();
        job.deepClone = true;
        job.maxRetries = 1;
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainWithEnqueuedJob(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.areEqual(
            2,
            chain.jobs.size(),
            'deepClone() and retry() have to work together. History: ' + job.retryHistory
        );
    }

    @IsTest
    private static void shouldSettleTheJobWhenTheRetryCloneCannotBeCreated() {
        DeepCloneFailRetryJob job = new DeepCloneFailRetryJob();
        job.deepClone = true;
        job.maxRetries = 1;
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainWithEnqueuedJob(job);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());
        Test.stopTest();

        Assert.areEqual(1, chain.jobs.size(), 'No retry clone could be created.');
        Assert.isTrue(job.isProcessed, 'The job settles instead of leaving the chain stuck.');
        Assert.isTrue(
            job.retryHistory.contains('could not be enqueued'),
            'A retry that never happened has to say so.'
        );
        Assert.isTrue(
            job.retryHistory.contains('forced deep clone failure'),
            'The underlying cause has to reach the history.'
        );
    }

    @IsTest
    private static void shouldRecordTheFailedJobWhenItsRetryCannotBePrepared() {
        QueueableJobSettings.jobSettingByName = payloadStorageOn();
        FailingRetryResetJob job = new FailingRetryResetJob();
        job.maxRetries = 1;
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());

        AsyncResult__c failure = [
            SELECT Status__c, RetryHistory__c, JobPayload__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(QueueableManager.STATUS_FAILED, failure.Status__c);
        Assert.isTrue(
            failure.RetryHistory__c.contains('reset failed'),
            'The row says why there was no second attempt: ' + failure.RetryHistory__c
        );
        Assert.isNotNull(failure.JobPayload__c, 'The job can still be requeued.');
    }

    @IsTest
    private static void shouldIncludeTheUnderlyingCauseInTheDeepCloneError() {
        DeepCloneFailJob job = new DeepCloneFailJob();
        job.deepClone = true;

        try {
            job.cloneJob();
            Assert.fail('A failed deep clone must surface a helpful error.');
        } catch (IllegalArgumentException ex) {
            Assert.isTrue(
                ex.getMessage().contains('forced deep clone failure'),
                'The real cause must not be hidden behind the namespace advice.'
            );
        }
    }

    @IsTest
    private static void shouldNotResetAccumulatedStateWhenDeepCloningForRetry() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.deepClone = true;
        job.complexMember.primitiveMember = 'accumulated';

        QueueableJob deepCopy = job.cloneJob();

        Assert.areEqual(
            'accumulated',
            ((QueueableJobTest1) deepCopy).complexMember.primitiveMember,
            'deepClone() copies accumulated state, it does not clear it. resetForRetry() is the reset hook.'
        );
    }

    @IsTest
    private static void shouldRecordAFrameworkFailureWhenTheFinalizerCannotAdvanceTheChain() {
        QueueableChain chain = new QueueableChain();
        chain.addJob(markerJob('NEVER-RAN', false));
        QueueableChainFinalizer finalizer = new QueueableChainFinalizer(chain);

        Test.startTest();
        try {
            finalizer.execute(committed());
            Assert.fail('A test of a chain that cannot advance has to fail.');
        } catch (Exception expectedFrameworkFailure) {
            Assert.isNotNull(expectedFrameworkFailure);
        }
        Test.stopTest();

        AsyncResult__c fault = [
            SELECT Status__c, ExceptionType__c, ExceptionMessage__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(
            QueueableManager.STATUS_FRAMEWORK_ERROR,
            fault.Status__c,
            'A framework fault is recorded even though result creation is off.'
        );
        Assert.isTrue(
            fault.ExceptionMessage__c.contains(QueueableManager.DOCS_URL),
            'The message points at the docs first.'
        );
        Assert.isTrue(
            fault.ExceptionMessage__c.contains(QueueableManager.ISSUES_URL),
            'The message says where to report a library bug.'
        );
    }

    @IsTest
    private static void shouldKeepWhatTheFinalizerSavedWhenTheNextJobCannotStart() {
        QueueableChainFinalizer.rethrowsInTests = false;
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false)).name('Finished').chain();
        Async.queueable(markerJob('B', false)).name('Broken').delay(11).enqueue();
        Test.stopTest();

        List<AsyncResult__c> rows = [
            SELECT
                Status__c,
                JobName__c,
                ChainId__c,
                CustomJobId__c,
                FinishedAt__c,
                ExceptionMessage__c
            FROM AsyncResult__c
            ORDER BY ChainSequence__c
        ];
        Assert.areEqual(2, rows.size());
        Assert.areEqual(QueueableManager.STATUS_COMPLETED, rows[0].Status__c);
        Assert.areEqual('Finished', rows[0].JobName__c);
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, rows[1].Status__c);
        Assert.areEqual('Broken', rows[1].JobName__c, 'The row names the job that did not start.');
        Assert.isTrue(rows[1].ExceptionMessage__c.contains('Delay'), rows[1].ExceptionMessage__c);
        Assert.isNotNull(rows[1].FinishedAt__c);
        Assert.areEqual(rows[0].ChainId__c, rows[1].ChainId__c);
        Assert.areNotEqual(rows[0].CustomJobId__c, rows[1].CustomJobId__c, 'One row per job.');
    }

    @IsTest
    private static void shouldKeepTheRowsOfWaitingJobsWhenTheNextJobCannotStart() {
        QueueableChainFinalizer.rethrowsInTests = false;
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false)).chain();
        Async.queueable(markerJob('B', false)).linkRecord(fakeAccountId(7)).delay(11).chain();
        Async.queueable(markerJob('C', false)).enqueue();
        Test.stopTest();

        List<AsyncResult__c> rows = [
            SELECT Status__c, (SELECT Key__c FROM Links__r)
            FROM AsyncResult__c
            ORDER BY ChainSequence__c
        ];
        Assert.areEqual(3, rows.size(), 'The waiting row turns into the failure, C keeps its row.');
        Assert.areEqual(QueueableManager.STATUS_COMPLETED, rows[0].Status__c);
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, rows[1].Status__c);
        Assert.areEqual(1, rows[1].Links__r.size(), 'The failure stays visible on its record.');
        Assert.areEqual(QueueableManager.STATUS_ENQUEUED, rows[2].Status__c);
    }

    @IsTest
    private static void shouldShowTheFailedAttemptToTheRetryReset() {
        HistoryReadingResetJob job = new HistoryReadingResetJob();
        job.maxRetries = 1;
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainRunning(job);

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(committed());

        HistoryReadingResetJob retry = (HistoryReadingResetJob) chain.jobs[0];
        Assert.isTrue(
            retry.historySeenByReset?.contains('Attempt 1') == true,
            'The reset has no other way to see why the last attempt failed: ' +
            retry.historySeenByReset
        );
    }

    @IsTest
    private static void shouldSkipJobsThatDependOnAJobThatCouldNotStart() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.Result broken = Async.queueable(markerJob('B', false))
            .delay(11)
            .continueOnJobEnqueueFail()
            .chain();
        Async.queueable(markerJob('C', false))
            .name('Compensation')
            .dependsOn(Async.after(broken).failed())
            .enqueue();
        Test.stopTest();

        AsyncResult__c compensation = [
            SELECT Status__c
            FROM AsyncResult__c
            WHERE JobName__c = 'Compensation'
        ];
        Assert.areEqual(
            QueueableManager.STATUS_SKIPPED_DEPENDENCY,
            compensation.Status__c,
            'A job that never ran has no outcome, not even a failure.'
        );
    }

    @IsTest
    private static void shouldRecordAJobThatCouldNotStartAsFailed() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false)).chain();
        Async.queueable(markerJob('B', false))
            .name('Broken')
            .delay(11)
            .continueOnJobEnqueueFail()
            .chain();
        Async.queueable(markerJob('C', false)).enqueue();
        Test.stopTest();

        AsyncResult__c broken = [
            SELECT Status__c, ExceptionMessage__c
            FROM AsyncResult__c
            WHERE JobName__c = 'Broken'
        ];
        Assert.areEqual(
            QueueableManager.STATUS_FAILED,
            broken.Status__c,
            'A job that never ran did not complete.'
        );
        Assert.isTrue(broken.ExceptionMessage__c.contains('Delay'), broken.ExceptionMessage__c);
        Assert.areEqual(1, accountCount('C'), 'The chain goes on without it.');
    }

    @IsTest
    private static void shouldStartTheNextJobFromAScheduleWhenTheFinalizerCannotEnqueue() {
        QueueableChain chain = chainRunning(markerJob('RAN', false));
        chain.addJob(markerJob('WAITING', false));
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        useUpAllQueueableJobs();

        chain.enqueueNextJobIfAnyFromFinalizer(committed());

        Assert.areEqual(
            1,
            scheduledChainStarts(),
            'Something in the finalizer used its only enqueue, and the chain still goes on.'
        );
    }

    @IsTest
    private static void shouldStartTheNextJobFromAScheduleAtTheSixthFailedRun() {
        QueueableChain chain = chainOfMarkerJobs(7);

        settleRuns(chain, 5, rolledBack());
        Integer startsAfterFiveFailedRuns = scheduledChainStarts();
        settleRuns(chain, 1, rolledBack());

        Assert.areEqual(
            0,
            startsAfterFiveFailedRuns,
            'Salesforce lets a finalizer enqueue after five failed runs.'
        );
        Assert.areEqual(
            1,
            scheduledChainStarts(),
            'It refuses at the sixth, so the next job starts from a schedule.'
        );
    }

    @IsTest
    private static void shouldKeepCountingFailedRunsAfterARunThatSucceeds() {
        QueueableChain chain = chainOfMarkerJobs(8);

        settleRuns(chain, 5, rolledBack());
        settleRuns(chain, 1, committed());
        settleRuns(chain, 1, rolledBack());

        Assert.areEqual(
            1,
            scheduledChainStarts(),
            'Salesforce does not start its count again when a run succeeds.'
        );
    }

    @IsTest
    private static void shouldCountFailedRunsFromZeroAfterAScheduledStart() {
        QueueableChain chain = chainOfMarkerJobs(8);
        settleRuns(chain, 6, rolledBack());

        chain.enqueueNextJobIfAny();
        settleRuns(chain, 1, rolledBack());

        Assert.areEqual(1, scheduledChainStarts(), 'Only the sixth failure needed a schedule.');
        Assert.isNotNull(
            chain.jobs[7].salesforceJobId,
            'A scheduled start is a new run for Salesforce, so the finalizer may enqueue again.'
        );
    }

    @IsTest
    private static void shouldRecordAScheduledStartThatCannotEnqueueItsJob() {
        QueueableChainFinalizer.rethrowsInTests = false;
        QueueableChain chain = chainThatCannotStart();

        Test.startTest();
        chain.executeOrReplaceInitialQueueableChainSchedulableJob();
        Test.stopTest();

        AsyncResult__c failure = [SELECT Status__c, ExceptionMessage__c FROM AsyncResult__c];
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, failure.Status__c);
        Assert.isTrue(failure.ExceptionMessage__c.contains('Delay'), failure.ExceptionMessage__c);
        Assert.areEqual(
            0,
            scheduledChainStarts(),
            'A start that failed must not fire again tomorrow.'
        );
    }

    @IsTest
    private static void shouldFailATestWhoseScheduledStartCannotEnqueueItsJob() {
        QueueableChainSchedulable scheduledStart = new QueueableChainSchedulable(
            chainThatCannotStart()
        );

        try {
            scheduledStart.execute(null);
            Assert.fail('A test of a chain that cannot start has to fail.');
        } catch (Exception expectedFrameworkFailure) {
            Assert.isTrue(
                expectedFrameworkFailure.getMessage().contains('Delay'),
                expectedFrameworkFailure.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRecordTheFailureOnThePageAfterWhichAChunkRunCannotGoOn() {
        QueueableChainFinalizer.rethrowsInTests = false;
        List<Account> accounts = new List<Account>{
            new Account(Name = '1'),
            new Account(Name = '2')
        };
        insert accounts;

        Test.startTest();
        Async.chunk(new FailingChunkResetJob(), ChunkSource.of(accounts)).chunkSize(1).enqueue();
        Test.stopTest();

        AsyncResult__c failure = [
            SELECT Status__c, ChunkRunId__c, ChunkPage__c, ExceptionMessage__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, failure.Status__c);
        Assert.isNotNull(failure.ChunkRunId__c, 'The page shows that the run has ended.');
        Assert.areEqual(1, failure.ChunkPage__c);
        Assert.isTrue(failure.ExceptionMessage__c.contains(CUSTOM_ERROR_MESSAGE));
    }

    @IsTest
    private static void shouldRecordAFrameworkFailureWhenNoDmlIsLeft() {
        useUpAllDmlStatements();

        Boolean isRecorded = new AsyncResultWriter()
            .recordFrameworkFailure('chain', null, new DmlException('Original failure'));
        Test.getEventBus().deliver();

        Assert.isTrue(isRecorded);
        AsyncResult__c failure = [SELECT Status__c, ChainId__c FROM AsyncResult__c];
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, failure.Status__c);
        Assert.areEqual('chain', failure.ChainId__c);
    }

    @IsTest
    private static void shouldRecordAFailureOnTheChainWhenEveryJobHasItsResult() {
        QueueableJob recordedJob = markerJob('RECORDED', false);
        recordedJob.isProcessed = true;
        recordedJob.resultCreated = true;
        QueueableChain chain = new QueueableChain();
        chain.addJob(recordedJob);

        chain.recordFrameworkFailure(new DmlException('Failed after the last result'));

        AsyncResult__c failure = [SELECT ChainId__c, CustomJobId__c FROM AsyncResult__c];
        Assert.areEqual(recordedJob.chainId, failure.ChainId__c);
        Assert.isNull(failure.CustomJobId__c, 'The job keeps its own result row.');
    }

    @IsTest
    private static void shouldRecordAFrameworkFailureOfAJobWhosePayloadDoesNotFitAnEvent() {
        QueueableJob failedJob = markerJob('FAILED', true);
        failedJob.customJobId = 'failed-job';
        failedJob.hasFailed = true;
        failedJob.requeueStatus = AsyncRequeue.STATUS_STORED;
        failedJob.requeuePayload = 'x'.repeat(131072);
        useUpAllDmlStatements();

        Boolean isRecorded = new AsyncResultWriter()
            .recordFrameworkFailure('chain', failedJob, new DmlException('Original failure'));
        Test.getEventBus().deliver();

        Assert.isTrue(isRecorded);
        AsyncResult__c failure = [
            SELECT CustomJobId__c, JobPayload__c, RequeueStatus__c
            FROM AsyncResult__c
        ];
        Assert.areEqual('failed-job', failure.CustomJobId__c);
        Assert.isNull(failure.JobPayload__c);
        Assert.isNull(failure.RequeueStatus__c, 'A row without a payload cannot be requeued.');
    }

    @IsTest
    private static void shouldThrowWhenAFrameworkFailureCannotBeRecordedAnywhere() {
        QueueableChainFinalizer.rethrowsInTests = false;
        QueueableChain chain = new QueueableChain();
        chain.addJob(markerJob('NEVER-RAN', false));
        useUpAllDmlStatements();
        useUpAllEventPublishes();
        Exception thrown;

        try {
            new QueueableChainFinalizer(chain).execute(committed());
        } catch (Exception frameworkFailure) {
            thrown = frameworkFailure;
        }

        Assert.isNotNull(thrown, 'A failure is recorded or thrown, never lost.');
    }

    @IsTest
    private static void shouldRecordTheFailureOnTheJobWhoseResultCannotBeSaved() {
        QueueableChainFinalizer.rethrowsInTests = false;
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(new UnsavableResultJob()).name('Ran').continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        AsyncResult__c failure = [SELECT Status__c, JobName__c FROM AsyncResult__c];
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, failure.Status__c);
        Assert.areEqual('Ran', failure.JobName__c, 'Not the urgent job that sorts before it.');
    }

    @IsTest
    private static void shouldTurnTheWaitingRowIntoTheFailureWhenTheResultCannotBeSaved() {
        QueueableChainFinalizer.rethrowsInTests = false;
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(new UnsavableResultJob()).name('Ran').continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        AsyncResult__c onlyRow = [SELECT Status__c FROM AsyncResult__c WHERE JobName__c = 'Ran'];
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, onlyRow.Status__c);
    }

    @IsTest
    private static void shouldCutAFailureMessageThatIsTooLongForItsField() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(longMessageJob(tooLongFor(AsyncResult__c.ExceptionMessage__c)))
            .continueOnJobExecuteFail()
            .chain();
        Async.queueable(markerJob('AFTER', false)).enqueue();
        Test.stopTest();

        AsyncResult__c failure = [
            SELECT ExceptionMessage__c
            FROM AsyncResult__c
            WHERE Status__c = :QueueableManager.STATUS_FAILED
        ];
        Assert.areEqual(
            AsyncResult__c.ExceptionMessage__c.getDescribe().getLength(),
            failure.ExceptionMessage__c.length()
        );
        Assert.areEqual(1, accountCount('AFTER'), 'A long message must not stop the chain.');
    }

    @IsTest
    private static void shouldCutARetryHistoryThatIsTooLongForItsField() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        Integer historyLength = AsyncResult__c.RetryHistory__c.getDescribe().getLength();
        String messageThatFitsOnce = 'x'.repeat(historyLength / 2);

        Test.startTest();
        Async.queueable(longMessageJob(messageThatFitsOnce))
            .continueOnJobExecuteFail()
            .retry(1)
            .chain();
        Async.queueable(markerJob('AFTER', false)).enqueue();
        Test.stopTest();

        AsyncResult__c failure = [
            SELECT RetryHistory__c
            FROM AsyncResult__c
            WHERE Status__c = :QueueableManager.STATUS_FAILED
        ];
        Assert.areEqual(historyLength, failure.RetryHistory__c.length());
        Assert.areEqual(1, accountCount('AFTER'), 'A long history must not stop the chain.');
    }

    @IsTest
    private static void shouldMoveTheWaitingRowToTheNextAttemptWhenItsHistoryIsTooLong() {
        RequeueableJob job = trackedJob();
        AsyncResultWriter writer = new AsyncResultWriter();
        writer.createEnqueuedPlaceholders(new List<QueueableJob>{ job }, null);
        job.retryHistory = tooLongFor(AsyncResult__c.RetryHistory__c);

        writer.updatePlaceholderForRetry(job, 1, 0);

        Assert.areEqual(1, [SELECT RetryAttempts__c FROM AsyncResult__c].RetryAttempts__c);
    }

    @IsTest
    private static void shouldCutAFrameworkFailureThatIsTooLongForItsField() {
        new AsyncResultWriter()
            .recordFrameworkFailure('chain', null, new DmlException('x'.repeat(40000)));

        Assert.areEqual(
            AsyncResult__c.ExceptionMessage__c.getDescribe().getLength(),
            [SELECT ExceptionMessage__c FROM AsyncResult__c].ExceptionMessage__c.length()
        );
    }

    @IsTest
    private static void shouldRecordWhyAFailureWasNotRetriedWhenItsTypeIsNotListed() {
        SuccessfulQueueableTest job = new SuccessfulQueueableTest();
        job.maxRetries = 2;
        job.retryOnExceptionTypes = new Set<String>{ 'System.DmlException' };

        job.recordFailure(new CustomException(CUSTOM_ERROR_MESSAGE));

        Assert.isFalse(job.retryDecision, 'The type is not in the allow list.');
        Assert.isTrue(
            job.retryHistory.contains('is not in retryOn'),
            'A retry skipped on a type mismatch must not be silent, it is usually a typo.'
        );
    }

    @IsTest
    private static void shouldKeepEveryAttemptInRetryHistoryAfterDiscardingChainChanges() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        QueueableManager.get().setChain(chain);

        Test.startTest();
        Async.queueable(new FinalizerAttachingRetryJob())
            .continueOnJobExecuteFail()
            .retry(2)
            .enqueue();
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, RetryAttempts__c, RetryHistory__c, ExceptionMessage__c
            FROM AsyncResult__c
            WHERE ClassName__c LIKE '%FinalizerAttachingRetryJob'
        ];
        Assert.areEqual(QueueableManager.STATUS_FAILED, result.Status__c);
        Assert.areEqual(2, result.RetryAttempts__c, 'Every attempt is still counted.');
        Assert.areEqual(CUSTOM_ERROR_MESSAGE, result.ExceptionMessage__c);
        for (String attempt : new List<String>{ 'Attempt 1', 'Attempt 2', 'Attempt 3' }) {
            Assert.isTrue(
                result.RetryHistory__c.contains(attempt),
                'Discarding a failed attempt must not lose ' + attempt + ' from the history.'
            );
        }
    }

    @IsTest
    private static void shouldReportNoRetryConfiguredWhenJobHasNoRetryPolicy() {
        Test.startTest();
        Async.queueable(new FailureHookJob()).continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        Assert.areEqual(
            'NOT_CONFIGURED|HAS-TRACE|0/0',
            hookRecord().Description,
            'A job with no retry policy did not stop because of a retry decision.'
        );
    }

    @IsTest
    private static void shouldReportRetriesExhaustedAndFireOnlyOnce() {
        Test.startTest();
        Async.queueable(new FailureHookJob()).continueOnJobExecuteFail().retry(2).enqueue();
        Test.stopTest();

        Assert.areEqual(1, accountCount('HOOK'), 'The hook fires once, after the last attempt.');
        Assert.areEqual('EXHAUSTED|HAS-TRACE|2/2', hookRecord().Description);
    }

    @IsTest
    private static void shouldReportNotRetryableWhenExceptionTypeIsExcluded() {
        Test.startTest();
        Async.queueable(new FailureHookJob())
            .continueOnJobExecuteFail()
            .retry(2)
            .retryOn(System.DmlException.class)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            'NOT_RETRYABLE|HAS-TRACE|0/2',
            hookRecord().Description,
            'The retryOn filter rejected the type, so no attempt was ever retried.'
        );
    }

    @IsTest
    private static void shouldNotCallOnFinalFailureWhenJobSucceeds() {
        Test.startTest();
        Async.queueable(new SucceedingHookJob()).enqueue();
        Test.stopTest();

        Assert.areEqual(0, accountCount('HOOK'), 'A job that succeeded never failed finally.');
    }

    @IsTest
    private static void shouldNotCallOnFinalFailureWhenJobIsSkipped() {
        Test.startTest();
        Async.Result gate = Async.queueable(markerJob('GATE', true))
            .continueOnJobExecuteFail()
            .chain();
        Async.queueable(new FailureHookJob()).dependsOn(Async.after(gate).succeeded()).enqueue();
        Test.stopTest();

        Assert.areEqual(0, accountCount('HOOK'), 'A skipped job never ran, so it never failed.');
    }

    @IsTest
    private static void shouldKeepChainRunningWhenOnFinalFailureThrows() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        QueueableManager.get().setChain(chain);

        Test.startTest();
        Async.queueable(new ExplodingHookJob()).continueOnJobExecuteFail().chain();
        Async.queueable(markerJob('AFTER-HOOK', false)).enqueue();
        Test.stopTest();

        Assert.areEqual(1, accountCount('AFTER-HOOK'), 'A throwing hook must not stop the chain.');

        AsyncResult__c result = [
            SELECT RetryHistory__c
            FROM AsyncResult__c
            WHERE ClassName__c LIKE '%ExplodingHookJob'
        ];
        Assert.isTrue(
            result.RetryHistory__c.contains('onFinalFailure() override threw'),
            'A throwing hook is recorded instead of being swallowed silently.'
        );
    }

    @IsTest
    private static void shouldStopTheChainFromAFailureHook() {
        QueueableChain chain = chainRunning(new ChainStoppingHookJob());
        MarkerJob waiting = markerJob('WAITING', false);
        chain.addJob(waiting);

        failFirstJobWithAFinalizerInItsOwnTransaction(chain);

        Assert.areEqual(
            QueueableManager.STATUS_SKIPPED_CHAIN_STOPPED,
            waiting.skipStatus,
            'The statics of a finalizer start empty, and the hook still reaches its chain.'
        );
    }

    @IsTest
    private static void shouldSkipAJobFromAFailureHook() {
        JobSkippingHookJob failing = new JobSkippingHookJob();
        QueueableChain chain = chainRunning(failing);
        MarkerJob waiting = markerJob('WAITING', false);
        chain.addJob(waiting);
        failing.customJobIdToSkip = waiting.customJobId;

        failFirstJobWithAFinalizerInItsOwnTransaction(chain);

        Assert.areEqual(
            QueueableManager.STATUS_SKIPPED_EXPLICIT,
            waiting.skipStatus,
            'Async.skipJob() in the hook finds the job in its chain.'
        );
    }

    @IsTest
    private static void shouldLinkRecordsFromAFailureHook() {
        QueueableChain chain = chainRunning(new RecordLinkingHookJob());

        failFirstJobWithAFinalizerInItsOwnTransaction(chain);

        Assert.areEqual(
            2,
            [SELECT COUNT() FROM AsyncResultLink__c WHERE AsyncResult__r.Status__c = 'FAILED'],
            'A record and an external record, both linked to the job that failed.'
        );
    }

    @IsTest
    private static void shouldPlaceAJobNextInChainFromAFailureHook() {
        QueueableChain chain = chainRunning(new JobPlacingHookJob());
        MarkerJob waiting = markerJob('WAITING', false);
        chain.addJob(waiting);

        failFirstJobWithAFinalizerInItsOwnTransaction(chain);

        Assert.areEqual(3, chain.jobs.size(), 'The hook placed its job.');
        Assert.areEqual(3, waiting.chainSequence, 'It runs before the job that was waiting.');
    }

    @IsTest
    private static void shouldChainTheJobAFailureHookStarts() {
        QueueableChain chain = chainRunning(new JobStartingHookJob());
        chain.addJob(markerJob('WAITING', false));

        failFirstJobWithAFinalizerInItsOwnTransaction(chain);

        Assert.areEqual(3, chain.jobs.size(), 'The job of the hook waits in the chain.');
        Assert.areEqual(
            2,
            Limits.getQueueableJobs(),
            'One enqueue started the chain. A finalizer has one more, and the next job needs it.'
        );
    }

    @IsTest
    private static void shouldCallOnFinalFailureForEveryFailedChunkPage() {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 4; i++) {
            accounts.add(new Account(Name = 'Chunk Hook ' + i));
        }
        insert accounts;

        Test.startTest();
        Async.chunk(new FailingChunkHookJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(2, accountCount('HOOK'), 'Each failed page is its own final failure.');
    }

    @IsTest
    private static void shouldOrderFinalizerBeforeRegularJob() {
        QueueableJobTest1 finalizerJob = new QueueableJobTest1();
        finalizerJob.parentCustomJobId = 'parent';
        QueueableJobTest1 regularJob = new QueueableJobTest1();

        Assert.areEqual(-1, finalizerJob.compareTo(regularJob), 'Finalizer sorts first.');
        Assert.areEqual(
            1,
            regularJob.compareTo(finalizerJob),
            'Regular job sorts after finalizer.'
        );
    }

    @IsTest
    private static void shouldNotMatchBlankExceptionType() {
        QueueableJobTest1 job = new QueueableJobTest1();

        Assert.isFalse(job.matchesRetryOnTypes(null), 'A null type name never matches.');
        Assert.isFalse(job.matchesRetryOnTypes(''), 'A blank type name never matches.');
    }

    @IsTest
    private static void shouldExposeQueueableJobContextAccessors() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.queueableCtx = new AsyncMock.MockQueueableContext();

        Async.QueueableJobContext ctx = new Async.QueueableJobContext();
        ctx.currentJob = job;

        Assert.areEqual(job.queueableCtx, ctx.queueableCtx, 'Exposes the job queueable context.');
        Assert.isNull(ctx.finalizerCtx, 'Finalizer context is null when none was attached.');
    }

    @IsTest
    private static void shouldBuildFinishedDependency() {
        Async.Dependency dependency = Async.afterPrevious().finished();

        Assert.areEqual(
            Async.Outcome.COMPLETED,
            dependency.requiredOutcome,
            'finished() requires the COMPLETED outcome.'
        );
    }

    @IsTest
    private static void shouldSetBackoffViaBuilder() {
        Test.startTest();
        Async.Result result = Async.queueable(new QueueableJobTest1())
            .retry(2)
            .backoff(Backoff.fixed(5))
            .enqueue();
        Test.stopTest();

        Assert.isNotNull(result.job.backoff, 'backoff() registers a policy on the job.');
        Assert.areEqual(5, result.job.backoff.delayMinutes(1));
    }

    @IsTest
    private static void shouldRejectNullChain() {
        try {
            QueueableManager.get().setChain(null);
            Assert.fail('Should reject a null chain.');
        } catch (Exception ex) {
            Assert.isNotNull(ex.getMessage());
        }
    }

    @IsTest
    private static void shouldRejectNullFinalizerJob() {
        try {
            QueueableManager.get().attachFinalizer(null);
            Assert.fail('Should reject a null finalizer job.');
        } catch (Exception ex) {
            Assert.isNotNull(ex.getMessage());
        }
    }

    @IsTest
    private static void shouldRejectNullChainedJob() {
        try {
            QueueableManager.get().chain(null);
            Assert.fail('Should reject a null chained job.');
        } catch (Exception ex) {
            Assert.isNotNull(ex.getMessage());
        }
    }

    @IsTest
    private static void shouldReturnEarlyWhenChainHasNoJobs() {
        QueueableChain chain = new QueueableChain();
        QueueableManager.get().setChain(chain);

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());

        Assert.areEqual(0, chain.jobs.size(), 'An empty chain has nothing to execute.');
    }

    @IsTest
    private static void shouldApplyCmdtRetryWithBlankExceptionList() {
        QueueableJobTest1 job = new QueueableJobTest1();

        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                DeveloperName = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRetries__c = 2,
                RetryableExceptions__c = '   '
            )
        };
        chain.addJob(job);

        Assert.areEqual(2, job.maxRetries);
        Assert.isNull(
            job.retryOnExceptionTypes,
            'A blank CMDT exception list leaves no type filter.'
        );
    }

    @IsTest
    private static void shouldLabelSkipReasonWithRawIdWhenTargetNotInChain() {
        SuccessfulQueueableTest jobA = new SuccessfulQueueableTest();
        SuccessfulQueueableTest jobB = new SuccessfulQueueableTest();
        jobB.dependencies = new List<Async.Dependency>{
            dependencyOn('ghost-custom-job-id', Async.Outcome.SUCCESS)
        };

        QueueableChain chain = new QueueableChain();
        chain.addJob(jobA);
        chain.addJob(jobB);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.isTrue(jobB.isProcessed, 'A job depending on an unknown id is skipped.');
        Assert.isTrue(
            jobB.skipReason.contains('ghost-custom-job-id'),
            'An unresolved target falls back to its raw custom job id.'
        );
    }

    @IsTest
    private static void shouldThrowWhenDeepCloneClassCannotBeResolved() {
        DeepCloneFailJob job = new DeepCloneFailJob();
        job.deepClone = true;

        try {
            job.cloneJob();
            Assert.fail('A failed deep clone must surface a helpful error.');
        } catch (Exception ex) {
            Assert.isTrue(ex.getMessage().contains('deepClone'));
        }
    }

    @IsTest
    private static void shouldDeepCloneJobWithDottedClassName() {
        QueueableJobTest1 job = new QueueableJobTest1();
        job.deepClone = true;

        try {
            Assert.isNotNull(job.cloneJob());
        } catch (Exception ex) {
            Assert.isTrue(ex.getMessage().contains('deepClone'));
        }
    }

    @IsTest
    private static void shouldCacheClassNamePerInstanceWithoutCrossContamination() {
        SuccessfulQueueableTest jobA = new SuccessfulQueueableTest();
        FailureQueueableTest jobB = new FailureQueueableTest();

        String jobAClassName = jobA.className;
        String jobBClassName = jobB.className;

        Assert.areEqual(
            getClassNameWithNamespaceDotPrefix('AsyncTest.SuccessfulQueueableTest'),
            jobAClassName
        );
        Assert.areEqual(
            getClassNameWithNamespaceDotPrefix('AsyncTest.FailureQueueableTest'),
            jobBClassName
        );
        Assert.areEqual(jobAClassName, jobA.className, 'Repeated access returns the same name.');
        Assert.areEqual(
            jobAClassName,
            jobA.cloneJob().className,
            'A shallow clone reports its own class name.'
        );

        SuccessfulQueueableTest roundTripped = (SuccessfulQueueableTest) JSON.deserialize(
            JSON.serialize(jobA),
            SuccessfulQueueableTest.class
        );
        Assert.areEqual(
            jobAClassName,
            roundTripped.className,
            'A JSON round trip recomputes the name from the runtime type.'
        );
    }

    @IsTest
    private static void shouldDeleteOnlyOldFailedResultsWhenOnlyFailedRetentionIsSet() {
        List<AsyncResult__c> oldFailedResults = new List<AsyncResult__c>();
        for (Integer i = 0; i < 200; i++) {
            oldFailedResults.add(new AsyncResult__c(Status__c = QueueableManager.STATUS_FAILED));
        }
        insert oldFailedResults;
        for (AsyncResult__c result : oldFailedResults) {
            Test.setCreatedDate(result.Id, System.now().addDays(-31));
        }
        AsyncResult__c recentFailed = insertAsyncResultWithAge(QueueableManager.STATUS_FAILED, 5);
        AsyncResult__c veryOldCompleted = insertAsyncResultWithAge(
            QueueableManager.STATUS_COMPLETED,
            400
        );

        Test.startTest();
        Async.batchable(new AsyncResultCleanupBatch().failedOlderThanDays(30)).execute();
        Test.stopTest();

        Set<Id> remainingIds = new Map<Id, AsyncResult__c>([SELECT Id FROM AsyncResult__c])
            .keySet();
        Assert.areEqual(2, remainingIds.size(), 'Only the two out-of-track results survive.');
        Assert.isTrue(remainingIds.contains(recentFailed.Id), 'Recent failed results survive.');
        Assert.isTrue(
            remainingIds.contains(veryOldCompleted.Id),
            'Non-failed results are untouched when their track has no retention.'
        );
    }

    @IsTest
    private static void shouldDeleteOnlyOldNonFailedResultsWhenOnlyOthersRetentionIsSet() {
        insertAsyncResultWithAge(QueueableManager.STATUS_COMPLETED, 31);
        insertAsyncResultWithAge(QueueableManager.STATUS_SKIPPED_DEPENDENCY, 31);
        AsyncResult__c veryOldFailed = insertAsyncResultWithAge(
            QueueableManager.STATUS_FAILED,
            400
        );
        AsyncResult__c recentCompleted = insertAsyncResultWithAge(
            QueueableManager.STATUS_COMPLETED,
            5
        );

        Test.startTest();
        Async.batchable(new AsyncResultCleanupBatch().othersOlderThanDays(30)).execute();
        Test.stopTest();

        Set<Id> remainingIds = new Map<Id, AsyncResult__c>([SELECT Id FROM AsyncResult__c])
            .keySet();
        Assert.areEqual(2, remainingIds.size(), 'Old completed and skipped results are deleted.');
        Assert.isTrue(
            remainingIds.contains(veryOldFailed.Id),
            'Failed results are untouched when their track has no retention.'
        );
        Assert.isTrue(
            remainingIds.contains(recentCompleted.Id),
            'Recent non-failed results survive.'
        );
    }

    @IsTest
    private static void shouldApplySeparateRetentionCutoffsPerTrack() {
        insertAsyncResultWithAge(QueueableManager.STATUS_FAILED, 100);
        AsyncResult__c failedWithinCutoff = insertAsyncResultWithAge(
            QueueableManager.STATUS_FAILED,
            60
        );
        insertAsyncResultWithAge(QueueableManager.STATUS_COMPLETED, 60);
        AsyncResult__c completedWithinCutoff = insertAsyncResultWithAge(
            QueueableManager.STATUS_COMPLETED,
            10
        );

        Test.startTest();
        Async.batchable(
                new AsyncResultCleanupBatch().failedOlderThanDays(90).othersOlderThanDays(30)
            )
            .execute();
        Test.stopTest();

        Set<Id> remainingIds = new Map<Id, AsyncResult__c>([SELECT Id FROM AsyncResult__c])
            .keySet();
        Assert.areEqual(2, remainingIds.size(), 'Each track applies its own cutoff.');
        Assert.isTrue(
            remainingIds.contains(failedWithinCutoff.Id),
            'A failed result younger than the failed retention survives.'
        );
        Assert.isTrue(
            remainingIds.contains(completedWithinCutoff.Id),
            'A non-failed result younger than the others retention survives.'
        );
    }

    @IsTest
    private static void shouldThrowWhenNoRetentionTrackIsConfigured() {
        try {
            new AsyncResultCleanupBatch().start(null);
            Assert.fail('Running the cleanup with no retention configured must throw.');
        } catch (IllegalArgumentException ex) {
            Assert.areEqual(
                AsyncResultCleanupBatch.ERROR_MESSAGE_NO_RETENTION_CONFIGURED,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRejectNonPositiveRetentionDays() {
        try {
            new AsyncResultCleanupBatch().failedOlderThanDays(0);
            Assert.fail('Zero retention days must be rejected.');
        } catch (IllegalArgumentException ex) {
            Assert.areEqual(
                AsyncResultCleanupBatch.ERROR_MESSAGE_INVALID_RETENTION_DAYS,
                ex.getMessage()
            );
        }

        try {
            new AsyncResultCleanupBatch().othersOlderThanDays(null);
            Assert.fail('Null retention days must be rejected.');
        } catch (IllegalArgumentException ex) {
            Assert.areEqual(
                AsyncResultCleanupBatch.ERROR_MESSAGE_INVALID_RETENTION_DAYS,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldProcessFirstChunkThroughEnqueue() {
        List<Account> accounts = createAccounts(5);

        Test.startTest();
        Async.Result result = Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(5)
            .enqueue();
        Test.stopTest();

        Assert.areNotEqual(null, result.salesforceJobId);
        Assert.areEqual(
            5,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'The single chunk should process every record in the source.'
        );
    }

    @IsTest
    private static void shouldProcessAllInMemoryChunksAcrossPages() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts)).chunkSize(3).enqueue();
        Test.stopTest();

        Assert.areEqual(
            6,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'Self-chaining must process every page of the run.'
        );
    }

    @IsTest
    private static void shouldProcessAllCursorChunksAcrossPages() {
        createAccounts(6);

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.query('SELECT Id FROM Account'))
            .chunkSize(3)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            6,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'A cursor must survive re-enqueue and fetch every page.'
        );
    }

    @IsTest
    private static void shouldCarryJobMemberStateAcrossChunks() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new LabelingChunkJob('RUN_LABEL'), ChunkSource.of(accounts))
            .chunkSize(2)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            6,
            [SELECT COUNT() FROM Account WHERE Site = 'RUN_LABEL'],
            'Job member state must survive cloning and serialization across every page.'
        );
    }

    @IsTest
    private static void shouldContinueToNextChunkAfterAFailedChunk() {
        List<Account> accounts = accountsWithOneFailingRecord();

        Test.startTest();
        Async.chunk(new FailMarkedChunkJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(
            4,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'A failed chunk must not stop the remaining chunks by default.'
        );
    }

    @IsTest
    private static void shouldStopAfterFailedChunkWhenConfigured() {
        List<Account> accounts = new List<Account>{
            new Account(Name = 'FAIL first'),
            new Account(Name = 'ok second'),
            new Account(Name = 'ok third'),
            new Account(Name = 'ok fourth')
        };
        insert accounts;

        Test.startTest();
        Async.chunk(new FailMarkedChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .stopRemainingChunksOnFailure()
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'stopRemainingChunksOnFailure must halt the run after a failed chunk.'
        );
    }

    @IsTest
    private static void shouldApplyAllChunkBuilderOptions() {
        List<Account> accounts = createAccounts(2);

        Test.startTest();
        Async.Result result = Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .priority(3)
            .delay(1)
            .delayBetweenChunks(1)
            .retry(2)
            .backoff(Backoff.fixed(1))
            .retryOn(CustomException.class)
            .mockId('chunk-mock')
            .keepChunkPages()
            .stopRemainingChunksOnFailure()
            .enqueue();
        Test.stopTest();

        Assert.areNotEqual(
            null,
            result.salesforceJobId,
            'Every builder option should still enqueue.'
        );
    }

    @IsTest
    private static void shouldProcessFirstChunkInBulk() {
        List<Account> accounts = createAccounts(200);

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts)).chunkSize(200).enqueue();
        Test.stopTest();

        Assert.areEqual(
            200,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'A 200-record chunk should process in one bulk-safe page.'
        );
    }

    @IsTest
    private static void shouldFetchCorrectOffsetForLaterChunk() {
        List<Account> accounts = createAccounts(10);
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(accounts), 5, false, null, false);
        job.getRun().position = 5;

        job.work();

        Set<Id> laterHalf = new Set<Id>();
        for (Integer i = 5; i < 10; i++) {
            laterHalf.add(accounts[i].Id);
        }
        List<Account> processed = [SELECT Id FROM Account WHERE Site = :CHUNK_PROCESSED];
        Assert.areEqual(
            5,
            processed.size(),
            'Only the second page of records should be processed.'
        );
        for (Account processedAccount : processed) {
            Assert.isTrue(
                laterHalf.contains(processedAccount.Id),
                'Offset fetch must return records from position 5 onward.'
            );
        }
    }

    @IsTest
    private static void shouldRejectChunkJobRunningOutsideAChunkRun() {
        try {
            new MarkingChunkJob().work();
            Assert.fail('A ChunkJob without a configured run must not execute.');
        } catch (IllegalArgumentException ex) {
            Assert.areEqual(ChunkRun.ERROR_MESSAGE_RUN_NOT_STARTED, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldCreateResultRowForChunk() {
        List<Account> accounts = createAccounts(3);
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        QueueableManager.get().setChain(chain);
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts)).chunkSize(3).enqueue();
        Test.stopTest();

        List<AsyncResult__c> results = [
            SELECT Id, Status__c, ChainId__c, ClassName__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(1, results.size(), 'A completed chunk page should record one AsyncResult.');
        Assert.areEqual(QueueableManager.STATUS_COMPLETED, results[0].Status__c);
        Assert.areNotEqual(null, results[0].ChainId__c);
    }

    @IsTest
    private static void shouldReturnNextChunkWhenRecordsRemain() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(createAccounts(10)), 5, false, null, false);

        ChunkJob nextPage = job.nextPageOrNull();

        Assert.areNotEqual(null, nextPage, 'A next page is expected while records remain.');
        Assert.areEqual(5, nextPage.getRun().position, 'The next page must advance by chunkSize.');
    }

    @IsTest
    private static void shouldNotCarryInitialDelayToLaterChunks() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(createAccounts(10)), 5, false, null, false);
        job.delay = 5;

        ChunkJob nextPage = job.nextPageOrNull();

        Assert.areEqual(null, nextPage.delay, 'An initial delay must not repeat on every page.');
    }

    @IsTest
    private static void shouldApplyDelayBetweenChunks() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(createAccounts(10)), 5, false, 3, false);

        ChunkJob nextPage = job.nextPageOrNull();

        Assert.areEqual(3, nextPage.delay, 'delayBetweenChunks must throttle each later page.');
    }

    @IsTest
    private static void shouldRejectDeepCloneChunkJob() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.deepClone = true;

        try {
            Async.chunk(job, ChunkSource.of(createAccounts(2)));
            Assert.fail('A deepClone ChunkJob should be rejected at build time.');
        } catch (Exception ex) {
            Assert.areEqual(ChunkBuilder.ERROR_MESSAGE_DEEP_CLONE_UNSUPPORTED, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldPruneSettledPagesByDefault() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(createAccounts(4)), 2, false, null, false);

        Assert.isFalse(job.getRun().keepPages, 'Settled pages are pruned by default.');
    }

    @IsTest
    private static void shouldKeepSettledPagesWhenRequested() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .keepChunkPages()
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            6,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'A kept-pages run still processes every page.'
        );
    }

    @IsTest
    private static void shouldReturnNoNextChunkAtEndOfSource() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(createAccounts(10)), 5, false, null, false);
        job.getRun().position = 5;

        Assert.areEqual(null, job.nextPageOrNull(), 'No page should follow the final chunk.');
    }

    @IsTest
    private static void shouldHaltRunAfterFailedPageWhenConfigured() {
        MarkingChunkJob stopping = new MarkingChunkJob();
        stopping.getRun().configure(ChunkSource.of(createAccounts(10)), 5, true, null, false);

        Assert.isTrue(
            stopping.getRun().isHaltedBy(true),
            'A failed page must halt the run when stopRemainingChunksOnFailure is set.'
        );
        Assert.isFalse(
            stopping.getRun().isHaltedBy(false),
            'A page that succeeded must not halt the run.'
        );
    }

    @IsTest
    private static void shouldContinueRemainingChunksOnFailureByDefault() {
        MarkingChunkJob continuing = new MarkingChunkJob();
        continuing.getRun().configure(ChunkSource.of(createAccounts(10)), 5, false, null, false);

        Assert.isFalse(
            continuing.getRun().isHaltedBy(true),
            'A failed chunk must not halt the run by default.'
        );
        Assert.areNotEqual(
            null,
            continuing.nextPageOrNull(),
            'The run continues to the next page after a failed page.'
        );
    }

    @IsTest
    private static void shouldCarryFailedPageFlagToLaterPages() {
        MarkingChunkJob job = new MarkingChunkJob();
        job.getRun().configure(ChunkSource.of(createAccounts(6)), 2, false, null, false);
        job.hasFailed = true;

        ChunkJob nextPage = job.nextPageOrNull();

        Assert.isTrue(
            nextPage.getRun().hasFailedPage,
            'The run remembers a failed page so the run outcome stays FAILURE.'
        );
        Assert.isFalse(nextPage.hasFailed, 'The next page starts clean.');
    }

    @IsTest
    private static void shouldTreatEmptySourceAsNoOp() {
        Async.Result result = Async.chunk(
                new MarkingChunkJob(),
                ChunkSource.of(new List<Account>())
            )
            .enqueue();

        Assert.areEqual(null, result.salesforceJobId, 'An empty source should enqueue nothing.');
        Assert.isTrue(result.queueableChainState.jobs.isEmpty());
    }

    @IsTest
    private static void shouldStillRunChainedJobsWhenSourceIsEmpty() {
        Test.startTest();
        Async.queueable(new ProcessedCountMarkerJob('EMPTY_SOURCE'))
            .chunk(new MarkingChunkJob(), ChunkSource.of(new List<Account>()))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE Name = 'EMPTY_SOURCE'],
            'An empty chunk source must not swallow the jobs already chained.'
        );
    }

    @IsTest
    private static void shouldKeepThePreviousJobForAfterPreviousAcrossAnEmptyRun() {
        MarkerJob first = new MarkerJob();
        first.tag = 'BEFORE-EMPTY-RUN';
        MarkerJob dependent = new MarkerJob();
        dependent.tag = 'AFTER-EMPTY-RUN';

        Test.startTest();
        Async.queueable(first)
            .chunk(new MarkingChunkJob(), ChunkSource.of(new List<Account>()))
            .chain(dependent)
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            accountCount('AFTER-EMPTY-RUN'),
            'afterPrevious() must resolve to the job before the empty run, and that job succeeded.'
        );
    }

    @IsTest
    private static void shouldKeepThePreviousJobForAfterPreviousAcrossTwoEmptyRuns() {
        MarkerJob first = new MarkerJob();
        first.tag = 'BEFORE-TWO-EMPTY-RUNS';

        Async.queueable(first)
            .chunk(new MarkingChunkJob(), ChunkSource.of(new List<Account>()))
            .chunk(new MarkingChunkJob(), ChunkSource.of(new List<Account>()))
            .dependsOn(Async.afterPrevious().succeeded());

        Assert.areEqual(
            1,
            QueueableManager.get().getChain().getJobs().size(),
            'Only the first job is chained; both empty runs vanished without dropping its id.'
        );
    }

    @IsTest
    private static void shouldStillRejectAfterPreviousWhenNothingPrecededTheEmptyRun() {
        try {
            Async.chunk(new MarkingChunkJob(), ChunkSource.of(new List<Account>()))
                .chain(new MarkerJob())
                .dependsOn(Async.afterPrevious().succeeded());
            Assert.fail('There is no previous job, chained or vanished.');
        } catch (IllegalArgumentException expected) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_DEPENDS_ON_PREVIOUS_WITHOUT_JOB,
                expected.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRejectInvalidChunkSize() {
        ChunkBuilder builder = Async.chunk(
            new MarkingChunkJob(),
            ChunkSource.of(createAccounts(1))
        );
        for (Integer invalid : new List<Integer>{ 0, -1, null }) {
            try {
                builder.chunkSize(invalid);
                Assert.fail('chunkSize ' + invalid + ' should be rejected.');
            } catch (Exception ex) {
                Assert.areEqual(ChunkBuilder.ERROR_MESSAGE_INVALID_CHUNK_SIZE, ex.getMessage());
            }
        }
    }

    @IsTest
    private static void shouldRejectChunkSizeAboveTheCursorFetchCap() {
        createAccounts(1);
        ChunkBuilder builder = Async.chunk(
            new MarkingChunkJob(),
            ChunkSource.query('SELECT Id FROM Account')
        );

        try {
            builder.chunkSize(2001);
            Assert.fail('A cursor source cannot page more than 2000 records at a time.');
        } catch (Exception ex) {
            Assert.areEqual(
                'chunkSize must be between 1 and 2000 for this source',
                ex.getMessage()
            );
        }
        Assert.areNotEqual(
            null,
            builder.chunkSize(2000),
            'A chunk size at the cursor fetch cap is allowed.'
        );
    }

    @IsTest
    private static void shouldNotCapChunkSizeForAnInMemorySource() {
        ChunkBuilder builder = Async.chunk(
            new MarkingChunkJob(),
            ChunkSource.of(createAccounts(1))
        );

        Assert.areEqual(
            null,
            ChunkSource.of(new List<Account>()).maxChunkSize(),
            'An in-memory source has no cursor fetch ceiling.'
        );
        Assert.areNotEqual(
            null,
            builder.chunkSize(5000),
            'An in-memory source is bounded by the job body, not by a page ceiling.'
        );
    }

    @IsTest
    private static void shouldExposeCursorFetchCapOnCursorSource() {
        createAccounts(1);

        Assert.areEqual(2000, ChunkSource.query('SELECT Id FROM Account').maxChunkSize());
    }

    @IsTest
    private static void shouldRejectNullJobAndSource() {
        try {
            Async.chunk(null, ChunkSource.of(createAccounts(1)));
            Assert.fail('A null job should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(ChunkBuilder.ERROR_MESSAGE_NULL_JOB, ex.getMessage());
        }
        try {
            Async.chunk(new MarkingChunkJob(), null);
            Assert.fail('A null source should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(ChunkBuilder.ERROR_MESSAGE_NULL_SOURCE, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldRejectRetryAboveCapOnChunk() {
        ChunkBuilder builder = Async.chunk(
            new MarkingChunkJob(),
            ChunkSource.of(createAccounts(1))
        );
        try {
            builder.retry(QueueableManager.MAX_RETRY_CAP + 1);
            Assert.fail('Retry above the cap should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_MAX_RETRIES_EXCEEDS_CAP,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldAccumulateJobStateAcrossChunks() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new TotallingChunkJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Set<String> runningTotals = new Set<String>();
        for (Account marker : [SELECT Site FROM Account WHERE Name = 'RUNNING_TOTAL']) {
            runningTotals.add(marker.Site);
        }
        Assert.areEqual(
            new Set<String>{ '2', '4', '6' },
            runningTotals,
            'A member mutated in work() keeps accumulating on every later page.'
        );
    }

    @IsTest
    private static void shouldPageRecordsFromAConsumerDefinedSource() {
        Test.startTest();
        Async.chunk(new CountingChunkJob(), new SyntheticChunkSource(2500))
            .chunkSize(1000)
            .enqueue();
        Test.stopTest();

        Set<String> runningTotals = new Set<String>();
        for (Account marker : [SELECT Site FROM Account WHERE Name = 'SYNTHETIC_TOTAL']) {
            runningTotals.add(marker.Site);
        }
        Assert.areEqual(
            new Set<String>{ '1000', '2000', '2500' },
            runningTotals,
            'A custom ChunkSource pages 2500 fabricated records without any DML behind it.'
        );
    }

    @IsTest
    private static void shouldInjectQueueableMockIntoAChunkPage() {
        List<Account> accounts = createAccounts(2);
        Id mockJobId = fakeAsyncApexJobId();
        AsyncMock.whenQueueable('chunk-page')
            .thenReturn(new AsyncMock.MockQueueableContext().setJobId(mockJobId));

        Test.startTest();
        Async.chunk(new ContextReadingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .mockId('chunk-page')
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            String.valueOf(mockJobId),
            [SELECT Site FROM Account WHERE Name = 'MOCKED_CONTEXT' LIMIT 1].Site,
            'A chunk page reads the mocked QueueableContext like any other job.'
        );
    }

    @IsTest
    private static void shouldFailAJobFromAQueueableMock() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        AsyncMock.whenQueueable('mocked-failure')
            .thenThrow(new CustomException(CUSTOM_ERROR_MESSAGE));

        Test.startTest();
        QueueableManager.get().setChain(chain);
        Async.queueable(new AccountCreatorJob('never runs'))
            .mockId('mocked-failure')
            .continueOnJobExecuteFail()
            .enqueue();
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, ExceptionType__c, ExceptionMessage__c
            FROM AsyncResult__c
            LIMIT 1
        ];
        Assert.areEqual(
            QueueableManager.STATUS_FAILED,
            result.Status__c,
            'A mocked failure settles through the same path a real one does.'
        );
        Assert.areEqual(CUSTOM_ERROR_MESSAGE, result.ExceptionMessage__c);
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account],
            'The job body never runs when its execution is mocked to throw.'
        );
    }

    @IsTest
    private static void shouldFailOnlyTheMockedChunkPage() {
        List<Account> accounts = createAccounts(6);
        AsyncMock.whenQueueable('recalc-run')
            .thenReturn(new AsyncMock.MockQueueableContext())
            .thenThrow(new CustomException(CUSTOM_ERROR_MESSAGE))
            .thenReturn(new AsyncMock.MockQueueableContext());

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .mockId('recalc-run')
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            4,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'The mock queue picks which page fails; the rest of the run still processes.'
        );
    }

    @IsTest
    private static void shouldHaltRunFromAMockedPageFailure() {
        List<Account> accounts = createAccounts(6);
        AsyncMock.whenQueueable('recalc-run')
            .thenReturn(new AsyncMock.MockQueueableContext())
            .thenThrow(new CustomException(CUSTOM_ERROR_MESSAGE));

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .mockId('recalc-run')
            .stopRemainingChunksOnFailure()
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            2,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'A mocked page failure halts the run like a real one.'
        );
    }

    @IsTest
    private static void shouldMockFinalizerOutcomeForAChunkPage() {
        List<Account> accounts = createAccounts(2);
        AsyncMock.whenFinalizer('chunk-error-handler').thenThrow(new DmlException('Page blew up'));

        Test.startTest();
        Async.chunk(new FinalizerAttachingChunkJob('chunk-error-handler'), ChunkSource.of(accounts))
            .chunkSize(2)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            'Page blew up',
            [SELECT Description FROM Account WHERE Name = 'Error Log' LIMIT 1].Description,
            'A page finalizer can be told its page failed without the page actually failing.'
        );
    }

    @IsTest
    private static void shouldFailAndRetryAPageWhenTheSourceThrows() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        QueueableManager.get().setChain(chain);
        Async.chunk(new MarkingChunkJob(), new ExplodingChunkSource())
            .chunkSize(2)
            .retry(1)
            .enqueue();
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, ExceptionMessage__c, RetryAttempts__c
            FROM AsyncResult__c
            LIMIT 1
        ];
        Assert.areEqual(
            QueueableManager.STATUS_FAILED,
            result.Status__c,
            'A source that throws fails the page instead of silently ending the run.'
        );
        Assert.areEqual(CUSTOM_ERROR_MESSAGE, result.ExceptionMessage__c);
        Assert.areEqual(1, result.RetryAttempts__c, 'The page retried before it settled.');
    }

    @IsTest
    private static void shouldChainRunWithoutEnqueueingIt() {
        List<Account> accounts = createAccounts(2);

        Async.Result result = Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .chain();

        Assert.areNotEqual(
            null,
            result.customJobId,
            'chain() returns the run handle so later jobs can depend on it.'
        );
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'chain() adds the run to the chain without enqueuing anything.'
        );
    }

    @IsTest
    private static void shouldRunASecondChunkRunAfterTheFirstOneFinishes() {
        List<Account> accounts = createAccounts(4);

        Test.startTest();
        Async.chunk(new LabelingChunkJob('FIRST'), ChunkSource.of(accounts))
            .chunkSize(2)
            .chunk(new LabelingChunkJob('SECOND'), ChunkSource.of(accounts))
            .chunkSize(2)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            4,
            [SELECT COUNT() FROM Account WHERE Site = 'SECOND'],
            'The second run overwrites the first, so it ran after every page of run one.'
        );
    }

    @IsTest
    private static void shouldGateASecondChunkRunOnTheFirstRunOutcome() {
        List<Account> accounts = accountsWithOneFailingRecord();

        Test.startTest();
        Async.chunk(new FailMarkedChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .chunk(new LabelingChunkJob('SECOND'), ChunkSource.of(accounts))
            .chunkSize(2)
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account WHERE Site = 'SECOND'],
            'dependsOn(previous) resolves against the first run outcome, which failed.'
        );
    }

    @IsTest
    private static void shouldOpenACursorInTheRequestedAccessLevel() {
        createAccounts(2);

        ChunkSource userMode = ChunkSource.query('SELECT Id FROM Account', AccessLevel.USER_MODE);
        ChunkSource systemMode = ChunkSource.query(
            'SELECT Id FROM Account WHERE Name LIKE :prefix',
            new Map<String, Object>{ 'prefix' => 'Chunk%' },
            AccessLevel.SYSTEM_MODE
        );

        Assert.areEqual(2, userMode.getNumRecords(), 'The admin running the test sees both.');
        Assert.areEqual(2, systemMode.getNumRecords(), 'Binds and access level combine.');
    }

    @IsTest
    private static void shouldChainNothingWhenSourceIsEmpty() {
        Async.Result result = Async.chunk(
                new MarkingChunkJob(),
                ChunkSource.of(new List<Account>())
            )
            .chain();

        Assert.areEqual(null, result.customJobId, 'An empty source chains no run.');
        Assert.isTrue(result.queueableChainState.jobs.isEmpty());
    }

    @IsTest
    private static void shouldRunChunkRunWhenItsDependencySucceeded() {
        List<Account> accounts = createAccounts(4);

        Test.startTest();
        Async.queueable(new ProcessedCountMarkerJob('GATE'))
            .chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            4,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'The run starts once the job it depends on succeeded.'
        );
    }

    @IsTest
    private static void shouldSkipChunkRunWhenItsDependencyFailed() {
        List<Account> accounts = createAccounts(4);

        Test.startTest();
        Async.queueable(new FailureQueueableTest())
            .continueOnJobExecuteFail()
            .chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'The whole run is skipped when the job it depends on failed.'
        );
    }

    @IsTest
    private static void shouldRejectInvalidDependencyOnChunk() {
        ChunkBuilder builder = Async.chunk(
            new MarkingChunkJob(),
            ChunkSource.of(createAccounts(1))
        );
        try {
            builder.dependsOn(null);
            Assert.fail('A dependency without an outcome should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(QueueableManager.ERROR_MESSAGE_INVALID_DEPENDENCY, ex.getMessage());
        }
        try {
            builder.dependsOn(Async.afterPrevious().succeeded());
            Assert.fail('afterPrevious() without a previously chained job should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(
                QueueableManager.ERROR_MESSAGE_DEPENDS_ON_PREVIOUS_WITHOUT_JOB,
                ex.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldYieldIdOnlyShellsWhenSourceIsBuiltFromIds() {
        List<Account> accounts = createAccounts(5);
        ChunkSource source = ChunkSource.ofIds(new Map<Id, Account>(accounts).keySet());

        List<SObject> page = source.fetch(0, 5);

        Assert.areEqual(5, page.size());
        Assert.areEqual(
            new Map<Id, Account>(accounts).keySet(),
            new Map<Id, SObject>(page).keySet(),
            'A job reads ids straight off the page with new Map<Id, SObject>(chunk).keySet().'
        );
    }

    @IsTest
    private static void shouldExposeInMemorySourceRecordsAndSize() {
        List<Account> accounts = createAccounts(5);
        ChunkSource source = ChunkSource.of(accounts);

        Assert.areEqual(5, source.getNumRecords());
        Assert.areEqual(2, source.fetch(0, 2).size());
        Assert.areEqual(
            1,
            source.fetch(4, 5).size(),
            'A short final page must clamp to the remainder.'
        );
    }

    @IsTest
    private static void shouldBuildIdSourceRecordsWithIds() {
        List<Account> accounts = createAccounts(3);
        Set<Id> ids = new Map<Id, Account>(accounts).keySet();
        ChunkSource source = ChunkSource.ofIds(ids);

        Assert.areEqual(3, source.getNumRecords());
        Set<Id> fetched = new Set<Id>();
        for (SObject record : source.fetch(0, 3)) {
            fetched.add(record.Id);
        }
        Assert.areEqual(ids, fetched);
    }

    @IsTest
    private static void shouldTreatNullRecordsAsEmptySource() {
        Assert.areEqual(0, ChunkSource.ofIds(null).getNumRecords());
        Assert.areEqual(0, ChunkSource.of(null).getNumRecords());
    }

    @IsTest
    private static void shouldDelegateToCursorSource() {
        createAccounts(5);
        ChunkSource source = ChunkSource.cursor(Database.getCursor('SELECT Id FROM Account'));

        Assert.areEqual(5, source.getNumRecords());
        Assert.areEqual(2, source.fetch(0, 2).size());
    }

    @IsTest
    private static void shouldOpenCursorFromQuery() {
        createAccounts(4);
        ChunkSource source = ChunkSource.query('SELECT Id FROM Account');

        Assert.areEqual(4, source.getNumRecords());
        Assert.areEqual(3, source.fetch(1, 3).size());
    }

    @IsTest
    private static void shouldOpenCursorFromQueryWithBinds() {
        createAccounts(4);
        ChunkSource source = ChunkSource.query(
            'SELECT Id FROM Account WHERE Name = :accountName',
            new Map<String, Object>{ 'accountName' => 'Chunk 1' }
        );

        Assert.areEqual(1, source.getNumRecords(), 'Bind variables must reach the cursor.');
    }

    @IsTest
    private static void shouldRejectNullCursorAndBlankQuery() {
        try {
            ChunkSource.cursor(null);
            Assert.fail('A null cursor should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(ChunkSource.ERROR_MESSAGE_NULL_CURSOR, ex.getMessage());
        }
        try {
            ChunkSource.query('   ');
            Assert.fail('A blank query should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(ChunkSource.ERROR_MESSAGE_BLANK_QUERY, ex.getMessage());
        }
        try {
            ChunkSource.query('   ', new Map<String, Object>());
            Assert.fail('A blank query with binds should be rejected.');
        } catch (Exception ex) {
            Assert.areEqual(ChunkSource.ERROR_MESSAGE_BLANK_QUERY, ex.getMessage());
        }
    }

    @IsTest
    private static void shouldOrderJobsOfEqualPriorityByChainSequence() {
        QueueableJobTest1 first = new QueueableJobTest1();
        first.uniqueName = 'first';
        first.chainSequence = 1;
        QueueableJobTest2 second = new QueueableJobTest2();
        second.uniqueName = 'second';
        second.chainSequence = 2;

        List<QueueableJob> jobs = new List<QueueableJob>{ second, first };
        jobs.sort();

        Assert.areEqual('first', jobs[0].uniqueName, 'Equal priority keeps the chained order.');
        Assert.areEqual('second', jobs[1].uniqueName);
    }

    @IsTest
    private static void shouldRunEveryChunkBeforeTheNextChainedJob() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .chain(new ProcessedCountMarkerJob('AFTER_RUN'))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            '6',
            processedCountSeenBy('AFTER_RUN'),
            'A job chained after the run must wait for every page.'
        );
    }

    @IsTest
    private static void shouldRunChunkRunAfterAnEarlierChainedJob() {
        List<Account> accounts = createAccounts(4);

        Test.startTest();
        Async.queueable(new ProcessedCountMarkerJob('BEFORE_RUN'))
            .chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            '0',
            processedCountSeenBy('BEFORE_RUN'),
            'A job chained before the run must run first.'
        );
        Assert.areEqual(4, [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED]);
    }

    @IsTest
    private static void shouldLetHigherPriorityJobPreemptTheNextChunk() {
        List<Account> accounts = createAccounts(6);
        PreemptingChunkJob job = new PreemptingChunkJob();
        job.preemptPriority = 1;

        Test.startTest();
        Async.chunk(job, ChunkSource.of(accounts)).chunkSize(2).priority(5).enqueue();
        Test.stopTest();

        Assert.areEqual(
            '2',
            processedCountSeenBy('PREEMPT'),
            'A higher priority job added mid-run runs before the next page.'
        );
        Assert.areEqual(
            6,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'The run resumes after the preempting job.'
        );
    }

    @IsTest
    private static void shouldRunLowerPriorityJobAfterTheWholeRun() {
        List<Account> accounts = createAccounts(6);
        PreemptingChunkJob job = new PreemptingChunkJob();
        job.preemptPriority = 9;

        Test.startTest();
        Async.chunk(job, ChunkSource.of(accounts)).chunkSize(2).priority(5).enqueue();
        Test.stopTest();

        Assert.areEqual(
            '6',
            processedCountSeenBy('PREEMPT'),
            'A lower priority job added mid-run waits for the whole run.'
        );
    }

    @IsTest
    private static void shouldRunDependentJobWhenEveryChunkSucceeded() {
        List<Account> accounts = createAccounts(6);

        Test.startTest();
        Async.chunk(new MarkingChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .chain(new ProcessedCountMarkerJob('DEPENDENT'))
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            '6',
            processedCountSeenBy('DEPENDENT'),
            'The run outcome is SUCCESS when every page passed.'
        );
    }

    @IsTest
    private static void shouldSkipDependentJobWhenAnyChunkFailed() {
        List<Account> accounts = accountsWithOneFailingRecord();

        Test.startTest();
        Async.chunk(new FailMarkedChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .chain(new ProcessedCountMarkerJob('DEPENDENT'))
            .dependsOn(Async.afterPrevious().succeeded())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account WHERE Name = 'DEPENDENT'],
            'One failed page makes the whole run outcome FAILURE.'
        );
    }

    @IsTest
    private static void shouldRunDependentJobOnFinishedRunEvenAfterAFailedChunk() {
        List<Account> accounts = accountsWithOneFailingRecord();

        Test.startTest();
        Async.chunk(new FailMarkedChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .chain(new ProcessedCountMarkerJob('DEPENDENT'))
            .dependsOn(Async.afterPrevious().finished())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE Name = 'DEPENDENT'],
            'finished() runs the dependent job whatever the run outcome was.'
        );
    }

    @IsTest
    private static void shouldRecordSummaryResultWhenRunHaltsOnFailure() {
        List<Account> accounts = accountsWithOneFailingRecord();
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        QueueableManager.get().setChain(chain);
        Async.chunk(new FailMarkedChunkJob(), ChunkSource.of(accounts))
            .chunkSize(2)
            .stopRemainingChunksOnFailure()
            .enqueue();
        Test.stopTest();

        List<AsyncResult__c> stopped = [
            SELECT SkipReason__c
            FROM AsyncResult__c
            WHERE Status__c = :QueueableManager.STATUS_SKIPPED_CHUNK_STOPPED
        ];
        Assert.areEqual(1, stopped.size(), 'A halted run records one summary result.');
        Assert.isTrue(
            stopped[0].SkipReason__c.contains('page 3 of 3'),
            'The summary states where the run stopped: ' + stopped[0].SkipReason__c
        );
        Assert.isTrue(
            stopped[0].SkipReason__c.contains('2 record(s) were not processed'),
            'The summary states how much work was left: ' + stopped[0].SkipReason__c
        );
    }

    @IsTest
    private static void shouldRecordSummaryResultWhenChainStopsDuringRun() {
        List<Account> accounts = createAccounts(6);
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        QueueableManager.get().setChain(chain);
        Async.chunk(new ChainStoppingChunkJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(
            2,
            [SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED],
            'Async.stopChain() ends the run wherever it is.'
        );
        List<AsyncResult__c> stopped = [
            SELECT SkipReason__c
            FROM AsyncResult__c
            WHERE
                Status__c = :QueueableManager.STATUS_SKIPPED_CHAIN_STOPPED
                AND SkipReason__c LIKE '%not processed%'
        ];
        Assert.areEqual(1, stopped.size(), 'A stopped chain records what the run left behind.');
        Assert.isTrue(
            stopped[0].SkipReason__c.contains('page 2 of 3'),
            'The summary points at the first page that never ran: ' + stopped[0].SkipReason__c
        );
    }

    @IsTest
    private static void shouldStoreAPayloadWhenCustomMetadataTurnsItOn() {
        RequeueableJob job = new RequeueableJob('STORED');

        chainStoringPayloads().addJob(job);

        Assert.areEqual(AsyncRequeue.STATUS_STORED, job.requeueStatus);
        Assert.isTrue(
            job.requeuePayload.contains('STORED'),
            'The payload must carry the state the job was enqueued with: ' + job.requeuePayload
        );
        Assert.areEqual(job.requeuePayload.length(), job.requeuePayloadSize);
    }

    @IsTest
    private static void shouldNotTouchTheJobWhenPayloadStorageIsOff() {
        RequeueableJob job = new RequeueableJob('NOT-STORED');

        new QueueableChain().addJob(job);

        Assert.isNull(job.requeueStatus, 'Storing payloads has to be opted into.');
        Assert.isNull(job.requeuePayload);
    }

    @IsTest
    private static void shouldLetAJobRecordOptOutOfOrgWidePayloadStorage() {
        RequeueableJob job = new RequeueableJob('SENSITIVE');
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = payloadStorageOn();
        QueueableJobSettings.jobSettingByName.put(
            job.className,
            new QueueableJobSetting__mdt(
                QueueableJobName__c = job.className,
                StoreJobPayload__c = 'No'
            )
        );

        chain.addJob(job);

        Assert.isNull(
            job.requeueStatus,
            'A job carrying sensitive data must be able to opt out of an org-wide Yes.'
        );
    }

    @IsTest
    private static void shouldNotStoreAPayloadForChunkJobs() {
        QueueableJobSettings.jobSettingByName = payloadStorageOn();

        Async.Result chunked = Async.chunk(
                new StateCarryingChunkJob(),
                ChunkSource.of(new List<Account>{ new Account(Name = 'PAGE') })
            )
            .chain();

        Assert.areEqual(
            AsyncRequeue.STATUS_NOT_SERIALIZABLE,
            chunked.job.requeueStatus,
            'A chunk run holds a source that cannot be stored, and a half-read cursor is not ' +
            'a meaningful thing to replay.'
        );
    }

    @IsTest
    private static void shouldRecordTooLargeRatherThanBreakTheInsert() {
        BulkyRequeueableJob job = new BulkyRequeueableJob();
        for (Integer i = 0; i < 70; i++) {
            job.payloadParts.add('x'.repeat(2000));
        }

        chainStoringPayloads().addJob(job);

        Assert.areEqual(AsyncRequeue.STATUS_TOO_LARGE, job.requeueStatus);
        Assert.isNull(
            job.requeuePayload,
            'An oversized payload would fail the insert and lose the failure record with it.'
        );
        Assert.isTrue(
            job.requeuePayloadSize > JobPayload.MAX_CHARS,
            'The size is recorded even when the payload is not, so it can be reported on.'
        );
    }

    @IsTest
    private static void shouldWriteAFailureRowEvenWhenResultCreationIsOff() {
        FailingRequeueableJob job = new FailingRequeueableJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainStoringPayloads();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, RequeueStatus__c, JobPayload__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :job.customJobId
        ];
        Assert.areEqual(QueueableManager.STATUS_FAILED, result.Status__c);
        Assert.areEqual(
            AsyncRequeue.STATUS_STORED,
            result.RequeueStatus__c,
            'A payload with no row to sit on could never be replayed.'
        );
        Assert.isNotNull(result.JobPayload__c);
    }

    @IsTest
    private static void shouldNotWriteASuccessRowWhenOnlyPayloadStorageIsOn() {
        RequeueableJob job = new RequeueableJob('SUCCEEDS');
        QueueableChain chain = chainStoringPayloads();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM AsyncResult__c],
            'Jobs that succeeded still obey CreateResult__c, so the added volume stays bounded ' +
            'by the failure rate.'
        );
    }

    @IsTest
    private static void shouldWriteASkippedRowSoAChainWideReplayStaysPossible() {
        FailureQueueableTest blocker = new FailureQueueableTest();
        blocker.continueOnJobExecuteFail = true;
        RequeueableJob blocked = new RequeueableJob('NEVER-RAN');
        QueueableChain chain = chainStoringPayloads();
        chain.addJob(blocker);
        blocked.dependencies = new List<Async.Dependency>{
            dependencyOn(blocker.customJobId, Async.Outcome.SUCCESS)
        };
        chain.addJob(blocked);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        AsyncResult__c skipped = [
            SELECT Status__c, RequeueStatus__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :blocked.customJobId
        ];
        Assert.areEqual(QueueableManager.STATUS_SKIPPED_DEPENDENCY, skipped.Status__c);
        Assert.areEqual(
            AsyncRequeue.STATUS_STORED,
            skipped.RequeueStatus__c,
            'A job blocked by a dependency never failed, and it is exactly the one a chain-wide ' +
            'replay has to rebuild.'
        );
    }

    @IsTest
    private static void shouldDropThePayloadFromTheJobOnceItIsOnTheRecord() {
        FailingRequeueableJob job = new FailingRequeueableJob();
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainStoringPayloads();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.isNull(
            job.requeuePayload,
            'The payload rides the serialized job into every later context, so keeping it would ' +
            'carry the job size twice for the rest of the chain.'
        );
    }

    @IsTest
    private static void shouldRequeueAStoredJobAndLinkItBackToTheOriginal() {
        RequeueableJob job = new RequeueableJob('REPLAYED');
        chainStoringPayloads().addJob(job);
        QueueableJobSettings.jobSettingByName.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL)
            .CreateResult__c = true;
        AsyncResult__c original = storedResultFor(job);

        Test.startTest();
        Async.RequeueSummary summary = Async.requeue(original.Id);
        Test.stopTest();

        Assert.areEqual(new List<Id>{ original.Id }, summary.requeued);
        Assert.isNotNull(
            summary.enqueueResult?.salesforceJobId,
            'A requeue is an enqueue, so the caller gets the same handle on the chain.'
        );
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE Name = 'REPLAYED'],
            'The rebuilt job has to run with the state it was enqueued with.'
        );
        Assert.areEqual(
            AsyncRequeue.STATUS_REQUEUED,
            [SELECT RequeueStatus__c FROM AsyncResult__c WHERE Id = :original.Id].RequeueStatus__c,
            'Marking the source is what stops a scheduled replay picking it up again.'
        );
        Assert.areEqual(
            original.Id,
            [
                SELECT RequeuedFrom__c
                FROM AsyncResult__c
                WHERE Id != :original.Id
                LIMIT 1
            ]
            .RequeuedFrom__c,
            'A replay runs in a new chain, so this lookup is the only link back.'
        );
    }

    @IsTest
    private static void shouldRequeueTwoHundredResultsAsOneChainInOneCall() {
        RequeueableJob job = new RequeueableJob('BULK');
        chainStoringPayloads().addJob(job);
        List<AsyncResult__c> stored = new List<AsyncResult__c>();
        for (Integer i = 0; i < 200; i++) {
            stored.add(
                new AsyncResult__c(
                    ClassName__c = job.className,
                    Status__c = QueueableManager.STATUS_FAILED,
                    JobPayload__c = job.requeuePayload,
                    PayloadSize__c = job.requeuePayloadSize,
                    RequeueStatus__c = AsyncRequeue.STATUS_STORED
                )
            );
        }
        insert stored;
        Map<Id, AsyncResult__c> storedById = new Map<Id, AsyncResult__c>(stored);

        Async.RequeueSummary summary = Async.requeue(storedById.keySet());

        Assert.areEqual(200, summary.requeued.size());
        Assert.isTrue(summary.skipReasonByResultId.isEmpty(), '' + summary.skipReasonByResultId);
        Assert.areEqual(
            200,
            summary.enqueueResult.queueableChainState.jobs.size(),
            'Every replay has to land in the one chain, not in 200 separate enqueues.'
        );
        Assert.areEqual(
            200,
            [
                SELECT COUNT()
                FROM AsyncResult__c
                WHERE
                    Id IN :storedById.keySet()
                    AND RequeueStatus__c = :AsyncRequeue.STATUS_REQUEUED
            ],
            'Every source row has to be marked in the same call.'
        );
    }

    @IsTest
    private static void shouldNotStoreAPayloadOnTheRowOfAJobThatSucceeded() {
        RequeueableJob job = new RequeueableJob('SUCCEEDED');
        QueueableChain chain = chainStoringPayloads();
        QueueableJobSettings.jobSettingByName.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL)
            .CreateResult__c = true;
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );
        Test.stopTest();

        AsyncResult__c result = [
            SELECT Status__c, RequeueStatus__c, JobPayload__c
            FROM AsyncResult__c
            WHERE CustomJobId__c = :job.customJobId
        ];
        Assert.areEqual(QueueableManager.STATUS_COMPLETED, result.Status__c);
        Assert.isNull(
            result.RequeueStatus__c,
            'There is nothing to replay about a job that worked, and a Stored status here would ' +
            'let a bulk replay re-run it.'
        );
        Assert.isNull(result.JobPayload__c);
    }

    @IsTest
    private static void shouldKeepThePayloadThroughARetryThatRestoresEnqueuedState() {
        QueueableJobSettings.jobSettingByName = payloadStorageOn();

        Test.startTest();
        Async.queueable(new FailingRequeueableJob())
            .retry(1)
            .restoreStateOnRetry()
            .continueOnJobExecuteFail()
            .enqueue();
        Test.stopTest();

        AsyncResult__c result = [
            SELECT RetryAttempts__c, RequeueStatus__c, JobPayload__c
            FROM AsyncResult__c
            LIMIT 1
        ];
        Assert.areEqual(1, result.RetryAttempts__c, 'The retry has to have run.');
        Assert.areEqual(
            AsyncRequeue.STATUS_STORED,
            result.RequeueStatus__c,
            'A job that exhausted its retries after an outage is the one requeue exists for.'
        );
        Assert.isNotNull(result.JobPayload__c);
    }

    @IsTest
    private static void shouldKeepThePayloadThroughADeepClonedRetry() {
        QueueableJobSettings.jobSettingByName = payloadStorageOn();

        Test.startTest();
        Async.queueable(new FailingRequeueableJob())
            .deepClone()
            .retry(1)
            .continueOnJobExecuteFail()
            .enqueue();
        Test.stopTest();

        AsyncResult__c result = [
            SELECT RetryAttempts__c, RequeueStatus__c, JobPayload__c
            FROM AsyncResult__c
            LIMIT 1
        ];
        Assert.areEqual(1, result.RetryAttempts__c, 'The retry has to have run.');
        Assert.areEqual(AsyncRequeue.STATUS_STORED, result.RequeueStatus__c);
        Assert.isNotNull(
            result.JobPayload__c,
            'The deep copy strips the payload out of the JSON it makes; the copy still has to get it back.'
        );
    }

    @IsTest
    private static void shouldDropThePayloadFromASupersededAttempt() {
        FailureQueueableTest job = new FailureQueueableTest();
        job.maxRetries = 1;
        job.continueOnJobExecuteFail = true;
        QueueableChain chain = chainStoringPayloads();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);
        String payload = job.requeuePayload;

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );

        Assert.isNull(
            job.requeuePayload,
            'The failed attempt stays in the chain; it must not carry the payload too.'
        );
        Assert.areEqual(
            payload,
            chain.jobs[0].requeuePayload,
            'The retry attempt is the one that will produce the row, so it carries the payload.'
        );
    }

    @IsTest
    private static void shouldDegradeWhenTheRegisteredSerializerReturnsNull() {
        QueueableChain chain = chainStoringPayloads();
        QueueableJobSettings.jobSettingByName.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL)
            .JobSerializerClass__c = loggerName('NullReturningJobSerializer');
        RequeueableJob job = new RequeueableJob('NULL-SERIALIZER');

        chain.addJob(job);

        Assert.areEqual(AsyncRequeue.STATUS_NOT_SERIALIZABLE, job.requeueStatus);
        Assert.isTrue(
            job.retryHistory.contains(QueueableManager.CAUSE_SERIALIZER_RETURNED_NULL),
            'A registered class is configuration, and configuration mistakes degrade with a ' +
                'reason rather than stopping every enqueue: ' +
                job.retryHistory
        );
    }

    @IsTest
    private static void shouldCaptureTheJobBeforeAnyChainBookkeepingLandsOnIt() {
        RequeueableJob job = new RequeueableJob('PRISTINE');
        QueueableJobSettings.jobSettingByName = payloadStorageOn();
        QueueableJobSettings.jobSettingByName.put(
            job.className,
            new QueueableJobSetting__mdt(QueueableJobName__c = job.className, MaxRetries__c = 3)
        );

        Async.queueable(job).chain();

        RequeueableJob rebuilt = (RequeueableJob) JSON.deserialize(
            QueueableManager.get().getChain().getJobs()[0].requeuePayload,
            RequeueableJob.class
        );
        Assert.isNull(rebuilt.customJobId, 'The replay gets a fresh id.');
        Assert.isNull(rebuilt.chainSequence, 'The replay takes its place in its own chain.');
        Assert.areEqual(
            0,
            rebuilt.maxRetries,
            'Custom Metadata defaults are applied again at replay, from the metadata of that day.'
        );
    }

    @IsTest
    private static void shouldSkipAJobWhoseClassNoLongerDeclaresHowItsStateResets() {
        RequeueableJob job = new RequeueableJob('CHANGED-CLASS');
        chainStoringPayloads().addJob(job);
        job.requeuePayload = job.requeuePayload.replace('"maxRetries":0', '"maxRetries":2');
        AsyncResult__c stored = storedResultFor(job);

        Async.RequeueSummary summary = Async.requeue(new Set<Id>{ stored.Id });

        Assert.isTrue(summary.requeued.isEmpty(), 'The gate has to hold on replay too.');
        Assert.isTrue(
            summary.skipReasonByResultId.get(stored.Id).contains('Async.Retryable'),
            'One bad class is one skipped row with the gate message, not an abandoned batch: ' +
            summary.skipReasonByResultId.get(stored.Id)
        );
    }

    @IsTest
    private static void shouldStillWriteTheReplayRowWhenTheSourceWasDeletedMeanwhile() {
        FailingRequeueableJob job = new FailingRequeueableJob();
        job.continueOnJobExecuteFail = true;
        chainStoringPayloads().addJob(job);
        AsyncResult__c original = storedResultFor(job);

        Test.startTest();
        Async.requeue(new Set<Id>{ original.Id });
        delete original;
        Test.stopTest();

        AsyncResult__c replay = [
            SELECT Status__c, RequeuedFrom__c
            FROM AsyncResult__c
            LIMIT 1
        ];
        Assert.areEqual(QueueableManager.STATUS_FAILED, replay.Status__c);
        Assert.isNull(
            replay.RequeuedFrom__c,
            'A lookup to a row the cleanup batch removed would fail the insert and lose the row.'
        );
    }

    @IsTest
    private static void shouldDoNothingWhenAskedToRequeueNothing() {
        Async.RequeueSummary summary = Async.requeue(new Set<Id>());

        Assert.isTrue(summary.requeued.isEmpty());
        Assert.isTrue(summary.skipReasonByResultId.isEmpty());
        Assert.isNull(summary.enqueueResult, 'Nothing was replayed, so there is no chain.');
    }

    @IsTest
    private static void shouldMergeInfoMapsOnBothBuilders() {
        Async.Result queued = Async.queueable(new SuccessfulQueueableTest())
            .info('team', 'platform')
            .info(new Map<String, String>{ 'package' => 'billing', 'team' => 'billing' })
            .chain();
        Async.Result chunked = Async.chunk(
                new StateCarryingChunkJob(),
                ChunkSource.of(new List<Account>{ new Account(Name = 'PAGE') })
            )
            .info('team', 'platform')
            .info(new Map<String, String>{ 'package' => 'billing' })
            .chain();

        Assert.areEqual(
            new Map<String, String>{ 'team' => 'billing', 'package' => 'billing' },
            queued.job.info,
            'A later info() call adds keys and overwrites the ones it repeats.'
        );
        Assert.areEqual(
            new Map<String, String>{ 'team' => 'platform', 'package' => 'billing' },
            chunked.job.info
        );
    }

    @IsTest
    private static void shouldWarnOnceWhenTheLoggerConstructorThrows() {
        QueueableChain chain = chainWithLogger(loggerName('UnconstructableLogger'));
        QueueableManager.get().setChain(chain);
        SuccessfulQueueableTest first = new SuccessfulQueueableTest();
        SuccessfulQueueableTest second = new SuccessfulQueueableTest();

        chain.addJob(first);
        chain.addJob(second);

        Assert.isTrue(
            first.retryHistory.contains('could not be constructed'),
            'The warning has to say the class was found but not built: ' + first.retryHistory
        );
        Assert.isTrue(
            first.retryHistory.contains(LOGGER_CONSTRUCTOR_FAILURE),
            'The constructor message has to reach the job: ' + first.retryHistory
        );
        Assert.isNull(
            second.retryHistory,
            'The same broken class is reported once per transaction, not once per job.'
        );
    }

    @IsTest
    private static void shouldExplainEveryResultItRefusedToRequeue() {
        AsyncResult__c noPayload = new AsyncResult__c(Status__c = QueueableManager.STATUS_FAILED);
        AsyncResult__c alreadyRequeued = new AsyncResult__c(
            Status__c = QueueableManager.STATUS_FAILED,
            RequeueStatus__c = AsyncRequeue.STATUS_REQUEUED
        );
        AsyncResult__c tooLarge = new AsyncResult__c(
            Status__c = QueueableManager.STATUS_FAILED,
            RequeueStatus__c = AsyncRequeue.STATUS_TOO_LARGE
        );
        insert new List<AsyncResult__c>{ noPayload, alreadyRequeued, tooLarge };
        AsyncResult__c deleted = new AsyncResult__c(Status__c = QueueableManager.STATUS_FAILED);
        insert deleted;
        Id deletedId = deleted.Id;
        delete deleted;

        Test.startTest();
        Async.RequeueSummary summary = Async.requeue(
            new Set<Id>{ noPayload.Id, alreadyRequeued.Id, tooLarge.Id, deletedId }
        );
        Test.stopTest();

        Assert.isTrue(summary.requeued.isEmpty(), 'None of these can be replayed.');
        Assert.areEqual(
            QueueableManager.REQUEUE_SKIPPED_NO_PAYLOAD,
            summary.skipReasonByResultId.get(noPayload.Id)
        );
        Assert.areEqual(
            QueueableManager.REQUEUE_SKIPPED_ALREADY_REQUEUED,
            summary.skipReasonByResultId.get(alreadyRequeued.Id)
        );
        Assert.isTrue(
            summary.skipReasonByResultId.get(tooLarge.Id).contains(AsyncRequeue.STATUS_TOO_LARGE),
            'The reason has to name the status, but was: ' +
            summary.skipReasonByResultId.get(tooLarge.Id)
        );
        Assert.areEqual(
            QueueableManager.REQUEUE_SKIPPED_NO_RECORD,
            summary.skipReasonByResultId.get(deletedId)
        );
    }

    @IsTest
    private static void shouldRefuseToRequeueMoreCharactersThanItCanHold() {
        List<AsyncResult__c> heavy = new List<AsyncResult__c>();
        for (Integer i = 0; i < 20; i++) {
            heavy.add(
                new AsyncResult__c(
                    Status__c = QueueableManager.STATUS_FAILED,
                    RequeueStatus__c = AsyncRequeue.STATUS_STORED,
                    PayloadSize__c = JobPayload.MAX_CHARS
                )
            );
        }
        insert heavy;
        Map<Id, AsyncResult__c> heavyById = new Map<Id, AsyncResult__c>(heavy);

        try {
            Async.requeue(heavyById.keySet());
            Assert.fail('Deserializing this many payloads at once would blow the heap.');
        } catch (Async.IllegalArgumentException expected) {
            Assert.isTrue(
                expected.getMessage().contains(String.valueOf(AsyncRequeue.MAX_CHARS_PER_REQUEUE)),
                'The caller has to be told the limit, but was: ' + expected.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRouteBothHalvesThroughARegisteredSerializer() {
        QueueableChain chain = chainStoringPayloads();
        QueueableJobSettings.jobSettingByName.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL)
            .JobSerializerClass__c = loggerName('RecordingJobSerializer');
        RequeueableJob job = new RequeueableJob('VIA-SERIALIZER');
        chain.addJob(job);
        AsyncResult__c original = storedResultFor(job);

        Test.startTest();
        Async.requeue(new Set<Id>{ original.Id });
        Test.stopTest();

        Assert.isTrue(
            loggedEvents.contains('serialize:' + job.className),
            'Capture has to run in the consumer namespace too: ' + loggedEvents
        );
        Assert.isTrue(
            loggedEvents.contains('deserialize:' + job.className),
            'Rebuild has to run in the consumer namespace: ' + loggedEvents
        );
    }

    @IsTest
    private static void shouldRejectARegisteredClassThatIsNotASerializer() {
        QueueableChain chain = chainStoringPayloads();
        QueueableJobSettings.jobSettingByName.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL)
            .JobSerializerClass__c = loggerName('RecordingLogger');
        RequeueableJob job = new RequeueableJob('NOT-A-SERIALIZER');

        chain.addJob(job);

        Assert.areEqual(AsyncRequeue.STATUS_NOT_SERIALIZABLE, job.requeueStatus);
        Assert.isTrue(
            job.retryHistory.contains('JobSerializerClass__c'),
            'The misconfigured field has to be named, but was: ' + job.retryHistory
        );
    }

    @IsTest
    private static void shouldReportWhenTheStoredClassNoLongerExists() {
        AsyncResult__c topLevel = orphanResultFor('NoSuchJobClass');
        AsyncResult__c nested = orphanResultFor('NoSuch.JobClass');
        insert new List<AsyncResult__c>{ topLevel, nested };

        Test.startTest();
        Async.RequeueSummary summary = Async.requeue(new Set<Id>{ topLevel.Id, nested.Id });
        Test.stopTest();

        Assert.isTrue(
            summary.skipReasonByResultId.get(topLevel.Id).contains('NoSuchJobClass'),
            'A renamed or deleted class must be named, but was: ' +
            summary.skipReasonByResultId.get(topLevel.Id)
        );
        Assert.isTrue(
            summary.skipReasonByResultId.get(nested.Id).contains('NoSuch.JobClass'),
            'An inner class name goes through the two-argument lookup too: ' +
            summary.skipReasonByResultId.get(nested.Id)
        );
        Assert.areEqual(
            2,
            [
                SELECT COUNT()
                FROM AsyncResult__c
                WHERE RequeueStatus__c = :AsyncRequeue.STATUS_STORED
            ],
            'A row that could not be replayed must stay replayable once the class is back.'
        );
    }

    private static QueueableChain chainWithLogger(String loggerClassName) {
        return chainWithSettings(
            new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                LoggerClass__c = loggerClassName
            )
        );
    }

    @IsTest
    private static void shouldRecordAFailedBatchScopeWithItsRecordIds() {
        resultsAndLoggerForBatches(null);
        List<Account> accounts = batchAccounts(3);
        AsyncTestBatch.executeFails = true;

        Id batchJobId = runBatchAndDeliverFailures(new AsyncTestBatch());

        AsyncResult__c failure = [
            SELECT
                Status__c,
                Result__c,
                ClassName__c,
                SalesforceJobId__c,
                ExceptionType__c,
                ExceptionMessage__c,
                BatchPhase__c,
                BatchScope__c,
                BatchScopeTruncated__c,
                RequeueStatus__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(QueueableManager.STATUS_FAILED, failure.Status__c);
        Assert.areEqual('UNHANDLED_EXCEPTION', failure.Result__c);
        Assert.areEqual(batchClassName(), failure.ClassName__c);
        Assert.areEqual(
            (String) batchJobId,
            failure.SalesforceJobId__c,
            'The id Database.executeBatch returned, not the worker job the event reports.'
        );
        Assert.isTrue(
            failure.ExceptionType__c.contains('BatchFailedException'),
            failure.ExceptionType__c
        );
        Assert.areEqual(AsyncTestBatch.FAILURE_MESSAGE, failure.ExceptionMessage__c);
        Assert.areEqual(BatchFailureRecorder.PHASE_EXECUTE, failure.BatchPhase__c);
        Assert.isFalse(failure.BatchScopeTruncated__c);
        Assert.isNull(failure.RequeueStatus__c, 'Open until it is requeued.');
        for (Account account : accounts) {
            Assert.isTrue(
                failure.BatchScope__c.contains(account.Id),
                'Every record of the failed scope is listed: ' + failure.BatchScope__c
            );
        }
    }

    @IsTest
    private static void shouldRecordABatchThatFailedInStartWithoutAScope() {
        resultsAndLoggerForBatches(null);
        AsyncTestBatch.startFails = true;

        runBatchAndDeliverFailures(new AsyncTestBatch());

        AsyncResult__c failure = [SELECT BatchPhase__c, BatchScope__c FROM AsyncResult__c];
        Assert.areEqual('START', failure.BatchPhase__c);
        Assert.isNull(failure.BatchScope__c, 'start() has no records yet.');
    }

    @IsTest
    private static void shouldNotRecordABatchFailureWhenResultsAreOff() {
        batchAccounts(1);
        AsyncTestBatch.executeFails = true;

        runBatchAndDeliverFailures(new AsyncTestBatch());

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM AsyncResult__c],
            'CreateResult__c gates batch failures the same way it gates queueable results.'
        );
    }

    @IsTest
    private static void shouldTellTheLoggerAboutABatchFailure() {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = batchClassName(),
                    LoggerClass__c = loggerName('BatchFailureLogger')
                )
            }
        );
        List<Account> accounts = batchAccounts(2);
        AsyncTestBatch.executeFails = true;

        Id batchJobId = runBatchAndDeliverFailures(new AsyncTestBatch());

        Assert.isNotNull(loggedBatchFailure, 'The registered logger hears about batch failures.');
        Assert.areEqual(Async.AsyncType.BATCHABLE, loggedBatchFailure.asyncType);
        Assert.areEqual(batchJobId, loggedBatchFailure.salesforceJobId);
        Assert.areEqual(batchClassName(), loggedBatchFailure.className);
        Assert.areEqual(BatchFailureRecorder.PHASE_EXECUTE, loggedBatchFailure.batchPhase);
        Assert.isTrue(loggedBatchFailure.batchScope.contains(accounts[0].Id));
        Assert.isFalse(loggedBatchFailure.batchScopeTruncated);
        Assert.areEqual(AsyncTestBatch.FAILURE_MESSAGE, loggedBatchFailure.failure.message);
        Assert.areEqual(Async.RetryOutcome.NOT_CONFIGURED, loggedBatchFailure.retryOutcome);
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM AsyncResult__c],
            'A logger works without CreateResult__c.'
        );
    }

    @IsTest
    private static void shouldStillRecordTheBatchFailureWhenTheLoggerThrows() {
        resultsAndLoggerForBatches(loggerName('ThrowingBatchFailureLogger'));
        batchAccounts(1);
        AsyncTestBatch.executeFails = true;

        runBatchAndDeliverFailures(new AsyncTestBatch());

        Assert.areEqual(1, [SELECT COUNT() FROM AsyncResult__c], 'A broken logger loses nothing.');
    }

    @IsTest
    private static void shouldTellQueueableContextsWhichJobFailed() {
        QueueableChain chain = chainWithLogger(loggerName('BatchFailureLogger'));
        QueueableManager.get().setChain(chain);
        chain.addJob(new SuccessfulQueueableTest());

        Test.startTest();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION)
        );
        Test.stopTest();

        Assert.areEqual(Async.AsyncType.QUEUEABLE, loggedBatchFailure.asyncType);
        Assert.isNull(loggedBatchFailure.batchPhase, 'Batch fields stay empty for a queueable.');
    }

    @IsTest
    private static void shouldRequeueAFailedScopeThroughTheBatchWithTheFieldsItReads() {
        List<Account> accounts = batchAccounts(3);
        AsyncResult__c failure = failedScope(accounts);

        Test.startTest();
        Async.RequeueSummary summary = Async.requeueBatchFailures(
            new AsyncTestBatch(),
            FAILED_BATCH_JOB_ID,
            new List<SObjectField>{ Account.Name }
        );
        Test.stopTest();

        Assert.areEqual(new List<Id>{ failure.Id }, summary.requeued);
        Assert.isTrue(summary.skipReasonByResultId.isEmpty(), '' + summary.skipReasonByResultId);
        Assert.isNotNull(summary.enqueueResult.salesforceJobId);
        Assert.areEqual(Async.AsyncType.BATCHABLE, summary.enqueueResult.asyncType);
        for (Account account : [SELECT Name, Site FROM Account]) {
            Assert.areEqual(
                'processed:' + account.Name,
                account.Site,
                'The batch own execute() ran on the reloaded record.'
            );
        }
        Assert.areEqual(AsyncRequeue.STATUS_REQUEUED, requeueStatusOf(failure));
    }

    @IsTest
    private static void shouldReloadParentFieldsGivenAsStrings() {
        List<Account> accounts = batchAccounts(1);
        failedScope(accounts);

        Test.startTest();
        AsyncTestBatch.readsOwner = true;
        Async.requeueBatchFailures(
            new AsyncTestBatch(),
            FAILED_BATCH_JOB_ID,
            new List<String>{ 'Name', 'Owner.Name' }
        );
        Test.stopTest();

        Assert.areEqual(
            'owner:' + UserInfo.getName(),
            [SELECT Site FROM Account].Site,
            'A parent path reaches the batch as a queried relationship.'
        );
    }

    @IsTest
    private static void shouldReloadThroughALoaderWhenFieldsAreNotEnough() {
        List<Account> accounts = batchAccounts(2);
        failedScope(accounts);

        Test.startTest();
        Async.requeueBatchFailures(
            new AsyncTestBatch(),
            FAILED_BATCH_JOB_ID,
            new FirstAccountOnlyLoader()
        );
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE Site LIKE 'processed:%'],
            'The batch gets exactly what the loader returned.'
        );
    }

    @IsTest
    private static void shouldPassOnlyIdsWhenTheFieldListIsEmpty() {
        List<Account> accounts = batchAccounts(1);
        failedScope(accounts);

        Test.startTest();
        AsyncTestBatch.readsOnlyId = true;
        Async.requeueBatchFailures(
            new AsyncTestBatch(),
            FAILED_BATCH_JOB_ID,
            new List<SObjectField>()
        );
        Test.stopTest();

        Assert.areEqual('id-only', [SELECT Site FROM Account].Site);
    }

    @IsTest
    private static void shouldKeepTheFailureOpenWhenTheRequeuedScopeFailsAgain() {
        List<Account> accounts = batchAccounts(2);
        AsyncResult__c failure = failedScope(accounts);
        AsyncTestBatch.executeFails = true;

        try {
            Test.startTest();
            Async.requeueBatchFailures(
                new AsyncTestBatch(),
                FAILED_BATCH_JOB_ID,
                new List<SObjectField>{ Account.Name }
            );
            Test.stopTest();
            Assert.fail('The batch throws again.');
        } catch (AsyncTestBatch.BatchFailedException expected) {
            Assert.areEqual(AsyncTestBatch.FAILURE_MESSAGE, expected.getMessage());
        }

        Assert.isNull(
            requeueStatusOf(failure),
            'A scope that fails again must stay open so it can be requeued again.'
        );
    }

    @IsTest
    private static void shouldExplainEveryBatchFailureItCannotRequeue() {
        List<Account> accounts = batchAccounts(1);
        AsyncResult__c inStart = batchFailure('START', null);
        AsyncResult__c truncated = batchFailure(BatchFailureRecorder.PHASE_EXECUTE, accounts[0].Id);
        truncated.BatchScopeTruncated__c = true;
        AsyncResult__c alreadyRequeued = batchFailure(
            BatchFailureRecorder.PHASE_EXECUTE,
            accounts[0].Id
        );
        alreadyRequeued.RequeueStatus__c = AsyncRequeue.STATUS_REQUEUED;
        insert new List<AsyncResult__c>{ inStart, truncated, alreadyRequeued };

        Test.startTest();
        Async.RequeueSummary summary = Async.requeueBatchFailures(
            new AsyncTestBatch(),
            FAILED_BATCH_JOB_ID,
            new List<SObjectField>{ Account.Name }
        );
        Test.stopTest();

        Assert.isTrue(summary.requeued.isEmpty(), 'Nothing here can run again.');
        Assert.isNull(summary.enqueueResult, 'No batch is started for nothing.');
        Assert.areEqual(
            String.format(
                QueueableManager.REQUEUE_SKIPPED_BATCH_PHASE,
                new List<String>{ 'START' }
            ),
            summary.skipReasonByResultId.get(inStart.Id)
        );
        Assert.areEqual(
            QueueableManager.REQUEUE_SKIPPED_BATCH_SCOPE_TRUNCATED,
            summary.skipReasonByResultId.get(truncated.Id)
        );
        Assert.areEqual(
            QueueableManager.REQUEUE_SKIPPED_ALREADY_REQUEUED,
            summary.skipReasonByResultId.get(alreadyRequeued.Id)
        );
    }

    @IsTest
    private static void shouldReturnAnEmptySummaryWhenTheBatchJobHadNoFailures() {
        batchAccounts(1);
        Id batchJobId = runBatchAndDeliverFailures(new AsyncTestBatch());

        Async.RequeueSummary summary = Async.requeueBatchFailures(
            new AsyncTestBatch(),
            batchJobId,
            new List<SObjectField>{ Account.Name }
        );

        Assert.isTrue(summary.requeued.isEmpty());
        Assert.isTrue(summary.skipReasonByResultId.isEmpty());
        Assert.isNull(summary.enqueueResult);
    }

    @IsTest
    private static void shouldRejectABatchJobIdItCannotFind() {
        Assert.isTrue(
            rejectionOf(new AsyncTestBatch(), FAILED_BATCH_JOB_ID, new List<String>())
                .contains('No batch job with id'),
            'An id that matches nothing must not look like a job with nothing to requeue.'
        );
    }

    @IsTest
    private static void shouldRejectAFailedBatchJobWhoseFailuresItCannotSee() {
        batchAccounts(1);
        AsyncTestBatch.executeFails = true;
        Id batchJobId = runBatchAndDeliverFailures(new AsyncTestBatch());
        BatchRequeueGuard.failedScopesReportedInTest = 1;

        String rejection = rejectionOf(new AsyncTestBatch(), batchJobId, new List<String>());

        Assert.isTrue(
            rejection.contains('no AsyncResult__c failure record for it is visible to you'),
            'Failed scopes with no visible record are unrecorded or inaccessible, never "nothing to do": ' +
            rejection
        );
    }

    @IsTest
    private static void shouldRejectARequeueThatDoesNotSayWhatFailedOrHowToReloadIt() {
        failedScope(batchAccounts(1));
        List<SObjectField> noFields;
        Async.BatchRecordLoader noLoader;

        Assert.isTrue(
            rejectionOf(null, FAILED_BATCH_JOB_ID, new List<String>())
                .contains(QueueableManager.ERROR_MESSAGE_NOT_A_BATCH)
        );
        Assert.isTrue(
            rejectionOf(new QueueableJobTest1(), FAILED_BATCH_JOB_ID, new List<String>())
                .contains(QueueableManager.ERROR_MESSAGE_NOT_A_BATCH)
        );
        Assert.isTrue(
            rejectionOf(new AsyncTestBatch(), null, new List<String>())
                .contains(QueueableManager.ERROR_MESSAGE_BATCH_JOB_ID_REQUIRED)
        );
        Assert.isTrue(
            rejectionOf(
                    new AsyncTestBatch(),
                    FAILED_BATCH_JOB_ID,
                    new List<String>{ 'Name FROM Account' }
                )
                .contains('is not a field path')
        );
        Assert.isTrue(
            rejectionOf(
                    new AsyncTestBatch(),
                    FAILED_BATCH_JOB_ID,
                    new List<String>{ 'NoSuchField__c' }
                )
                .contains('cannot be reloaded')
        );
        try {
            Async.requeueBatchFailures(new AsyncTestBatch(), FAILED_BATCH_JOB_ID, noFields);
            Assert.fail('A missing field list is not the same as an empty one.');
        } catch (Async.IllegalArgumentException expected) {
            Assert.isTrue(
                expected.getMessage().contains('BatchRecordLoader'),
                expected.getMessage()
            );
        }
        try {
            Async.requeueBatchFailures(new AsyncTestBatch(), FAILED_BATCH_JOB_ID, noLoader);
            Assert.fail('A requeue cannot guess how to reload the records.');
        } catch (Async.IllegalArgumentException expected) {
            Assert.isTrue(
                expected.getMessage().contains('BatchRecordLoader'),
                expected.getMessage()
            );
        }
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM AsyncApexJob WHERE JobType = 'BatchApex'],
            'Every rejection happens before a batch is started.'
        );
    }

    @IsTest
    private static void shouldRejectABatchOfADifferentClassThanTheOneThatFailed() {
        AsyncResult__c failure = batchFailure(
            BatchFailureRecorder.PHASE_EXECUTE,
            batchAccounts(1)[0].Id
        );
        failure.ClassName__c = 'SomeOtherBatch';
        insert failure;

        try {
            Async.requeueBatchFailures(
                new AsyncTestBatch(),
                FAILED_BATCH_JOB_ID,
                new List<SObjectField>()
            );
            Assert.fail('Running one batch over the failures of another must be refused.');
        } catch (Async.IllegalArgumentException expected) {
            Assert.isTrue(expected.getMessage().contains('SomeOtherBatch'), expected.getMessage());
        }
    }

    @IsTest
    private static void shouldPointABatchFailureAtItsOwnRequeueCall() {
        AsyncResult__c failure = failedScope(batchAccounts(1));

        Async.RequeueSummary summary = Async.requeue(failure.Id);

        Assert.isTrue(summary.requeued.isEmpty());
        Assert.isTrue(
            summary.skipReasonByResultId.get(failure.Id).contains('requeueBatchFailures'),
            summary.skipReasonByResultId.get(failure.Id)
        );
    }

    @IsTest
    private static void shouldRecordAFailureWhoseBatchJobCanNoLongerBeFound() {
        resultsAndLoggerForBatches(null);

        BatchFailureRecorder.record(
            new List<BatchApexErrorEvent>{ batchFailureEvent('System.DmlException') }
        );

        AsyncResult__c failure = [
            SELECT SalesforceJobId__c, ClassName__c, BatchPhase__c, ExceptionType__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(
            (String) FAILED_BATCH_JOB_ID,
            failure.SalesforceJobId__c,
            'With no job to resolve, the id the event reported is the best there is.'
        );
        Assert.isNull(failure.ClassName__c, 'The class is unknown without the job.');
        Assert.areEqual(BatchFailureRecorder.PHASE_EXECUTE, failure.BatchPhase__c);
        Assert.areEqual('System.DmlException', failure.ExceptionType__c);
    }

    @IsTest
    private static void shouldNameABatchClassWithItsNamespace() {
        AsyncApexJob packagedBatchJob = (AsyncApexJob) JSON.deserialize(
            '{"attributes":{"type":"AsyncApexJob"},"ApexClass":{"attributes":{"type":"ApexClass"},"Name":"InvoiceBatch","NamespacePrefix":"acme"}}',
            AsyncApexJob.class
        );

        Assert.areEqual(
            'acme.InvoiceBatch',
            BatchFailureRecorder.classNameOf(packagedBatchJob),
            'requeueBatchFailures compares this name with the runtime type, which carries the namespace.'
        );
    }

    @IsTest
    private static void shouldNotThrowFromTheTriggerWhenAFailureCannotBeRecorded() {
        resultsAndLoggerForBatches(null);
        String tooLongForExceptionType = 'X'.repeat(256);

        BatchFailureRecorder.record(
            new List<BatchApexErrorEvent>{ batchFailureEvent(tooLongForExceptionType) }
        );

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM AsyncResult__c],
            'The insert failed, and the trigger swallowed it instead of failing the whole delivery.'
        );
    }

    @IsTest
    private static void shouldStillRecordTheBatchFailureWhenTheLoggerCannotBeConstructed() {
        resultsAndLoggerForBatches(loggerName('UnconstructableLogger'));

        BatchFailureRecorder.record(
            new List<BatchApexErrorEvent>{ batchFailureEvent('System.DmlException') }
        );

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM AsyncResult__c],
            'A logger that cannot be built must not cost the failure record.'
        );
    }

    @IsTest
    private static void shouldRejectALoaderClassThatIsNotSavedInTheOrg() {
        try {
            BatchRequeueGuard.assertIsSavedClass('LoaderDeclaredInAnonymousApex');
            Assert.fail('The requeue batch could never rebuild this loader.');
        } catch (Async.IllegalArgumentException expected) {
            Assert.areEqual(
                String.format(
                    QueueableManager.ERROR_MESSAGE_LOADER_NOT_A_SAVED_CLASS,
                    new List<String>{ 'LoaderDeclaredInAnonymousApex' }
                ),
                expected.getMessage()
            );
        }
    }

    @IsTest
    private static void shouldRefuseToReloadAScopeThatMixesObjects() {
        Account account = batchAccounts(1)[0];
        Contact contact = new Contact(LastName = 'Mixed', AccountId = account.Id);
        insert contact;

        try {
            new BatchFieldReload(new List<String>{ 'Name' })
                .load(new Set<Id>{ account.Id, contact.Id });
            Assert.fail('One field list cannot describe two objects.');
        } catch (Async.IllegalArgumentException expected) {
            Assert.areEqual(
                String.format(
                    QueueableManager.ERROR_MESSAGE_RELOAD_MIXED_TYPES,
                    new List<String>{ QueueableManager.API_PREFIX }
                ),
                expected.getMessage()
            );
        }
    }

    private static String rejectionOf(Object batch, Id batchJobId, List<String> fields) {
        try {
            Async.requeueBatchFailures(batch, batchJobId, fields);
        } catch (Async.IllegalArgumentException expected) {
            return expected.getMessage();
        }
        Assert.fail('The requeue should have been rejected.');
        return null;
    }

    private static void resultsAndLoggerForBatches(String loggerClassName) {
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    CreateResult__c = true,
                    LoggerClass__c = loggerClassName
                )
            }
        );
    }

    private static Id runBatchAndDeliverFailures(Object batch) {
        Id batchJobId;
        try {
            Test.startTest();
            batchJobId = Async.batchable(batch).execute().salesforceJobId;
            Test.stopTest();
        } catch (AsyncTestBatch.BatchFailedException rethrownByStopTest) {
            Assert.areEqual(AsyncTestBatch.FAILURE_MESSAGE, rethrownByStopTest.getMessage());
        }
        Test.getEventBus().deliver();
        return batchJobId;
    }

    private static List<Account> batchAccounts(Integer howMany) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < howMany; i++) {
            accounts.add(new Account(Name = AsyncTestBatch.ACCOUNT_NAME_PREFIX + i));
        }
        insert accounts;
        return accounts;
    }

    private static AsyncResult__c failedScope(List<Account> accounts) {
        AsyncResult__c failure = batchFailure(
            BatchFailureRecorder.PHASE_EXECUTE,
            String.join(new List<Id>(new Map<Id, Account>(accounts).keySet()), ',')
        );
        insert failure;
        return failure;
    }

    private static AsyncResult__c batchFailure(String phase, String scope) {
        return new AsyncResult__c(
            Status__c = QueueableManager.STATUS_FAILED,
            ClassName__c = batchClassName(),
            SalesforceJobId__c = FAILED_BATCH_JOB_ID,
            BatchPhase__c = phase,
            BatchScope__c = scope
        );
    }

    private static String requeueStatusOf(AsyncResult__c failure) {
        return [SELECT RequeueStatus__c FROM AsyncResult__c WHERE Id = :failure.Id]
        .RequeueStatus__c;
    }

    private static BatchApexErrorEvent batchFailureEvent(String exceptionType) {
        return (BatchApexErrorEvent) JSON.deserialize(
            JSON.serialize(
                new Map<String, Object>{
                    'attributes' => new Map<String, String>{ 'type' => 'BatchApexErrorEvent' },
                    'AsyncApexJobId' => FAILED_BATCH_JOB_ID,
                    'ReplayId' => '1',
                    'Phase' => BatchFailureRecorder.PHASE_EXECUTE,
                    'ExceptionType' => exceptionType,
                    'Message' => AsyncTestBatch.FAILURE_MESSAGE,
                    'DoesExceedJobScopeMaxLength' => false
                }
            ),
            BatchApexErrorEvent.class
        );
    }

    private static String batchClassName() {
        return getClassNameWithNamespaceDotPrefix('AsyncTestBatch');
    }

    @IsTest
    private static void shouldSortNextInChainJobsAfterFinalizersAndBeforePriority() {
        QueueableJob finalizer = new StopChainFinalizer();
        finalizer.parentCustomJobId = 'parent';
        finalizer.chainSequence = 4;
        QueueableJob prioritized = new SuccessfulQueueableTest();
        prioritized.priority = 1;
        prioritized.chainSequence = 3;
        QueueableJob inserted = new SuccessfulQueueableTest();
        inserted.nextInChain = true;
        inserted.chainSequence = 9;
        QueueableJob plain = new SuccessfulQueueableTest();
        plain.chainSequence = 2;
        List<QueueableJob> jobs = new List<QueueableJob>{ plain, inserted, prioritized, finalizer };

        jobs.sort();

        Assert.areEqual(
            new List<Integer>{ 4, 9, 3, 2 },
            chainSequencesOf(jobs),
            'Order is finalizer, nextInChain, priority, sequence.'
        );
    }

    @IsTest
    private static void shouldDedupeLinksKeepingOrder() {
        Id first = fakeAccountId(1);
        Id second = fakeAccountId(2);
        Id third = fakeAccountId(3);
        QueueableJob job = new SuccessfulQueueableTest();

        job.linkRecords(new List<Id>{ first, second, first, third });
        job.linkRecords(new List<Id>{ second });
        job.linkRecords(null);
        job.linkExternalRecords(
            new List<Async.RecordLink>{
                new Async.RecordLink('NetSuite', 'Customer', '123'),
                new Async.RecordLink('NetSuite', 'Customer', '123'),
                new Async.RecordLink(null, null, '123')
            }
        );

        Assert.areEqual(
            new List<String>{ first, second, third, '123', '123' },
            keysOf(job.links),
            'Same key under another source is another link.'
        );
        Assert.areEqual(
            new List<String>{ 'Salesforce', 'Salesforce', 'Salesforce', 'NetSuite', null },
            sourcesOf(job.links)
        );
        Assert.areEqual('Account', job.links[0].objectName, 'Set from the Id for Salesforce.');
        Assert.areEqual('Customer', job.links[3].objectName, 'As given for an external key.');
    }

    @IsTest
    private static void shouldRejectAnExternalLinkWithoutAKey() {
        String message;
        try {
            Async.queueable(new SuccessfulQueueableTest())
                .linkExternalRecord('NetSuite', 'Customer', ' ');
        } catch (IllegalArgumentException e) {
            message = e.getMessage();
        }
        Assert.areEqual(QueueableManager.ERROR_MESSAGE_LINK_KEY_REQUIRED, message);
    }

    private static List<String> keysOf(List<Async.RecordLink> links) {
        List<String> keys = new List<String>();
        for (Async.RecordLink link : links) {
            keys.add(link.key);
        }
        return keys;
    }

    private static List<String> sourcesOf(List<Async.RecordLink> links) {
        List<String> sources = new List<String>();
        for (Async.RecordLink link : links) {
            sources.add(link.source);
        }
        return sources;
    }

    @IsTest
    private static void shouldClampMaxRecordLinksAndWarn() {
        QueueableJob job = new SuccessfulQueueableTest();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                MaxRecordLinks__c = 9000
            )
        };

        Integer limitApplied = QueueableManager.maxRecordLinksFor(job);

        Assert.areEqual(QueueableManager.MAX_RECORD_LINKS_CAP, limitApplied);
        Assert.areEqual(
            String.format(
                QueueableManager.WARNING_MAX_RECORD_LINKS_EXCEEDS_CAP,
                new List<String>{
                    '9000',
                    job.className,
                    String.valueOf(QueueableManager.MAX_RECORD_LINKS_CAP)
                }
            ),
            job.retryHistory
        );
    }

    @IsTest
    private static void shouldFallBackToDefaultMaxRecordLinks() {
        QueueableJob job = new SuccessfulQueueableTest();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>();

        Assert.areEqual(
            QueueableManager.DEFAULT_MAX_RECORD_LINKS,
            QueueableManager.maxRecordLinksFor(job)
        );

        QueueableJobSettings.jobSettingByName.put(
            job.className,
            new QueueableJobSetting__mdt(
                QueueableJobName__c = job.className,
                MaxRecordLinks__c = 10
            )
        );

        Assert.areEqual(10, QueueableManager.maxRecordLinksFor(job));
        Assert.isNull(job.retryHistory, 'A value inside the cap records no warning.');
    }

    @IsTest
    private static void shouldCarryNamesAndLinksOnTheJob() {
        Async.Result result = Async.queueable(new SuccessfulQueueableTest())
            .name('Reserve stock')
            .chainName('Order pipeline')
            .linkRecord(new Account(Id = fakeAccountId(1)))
            .linkRecord(fakeAccountId(2))
            .linkRecords(new List<SObject>{ new Account(Id = fakeAccountId(3)) })
            .linkRecords(new List<Id>{ fakeAccountId(4) })
            .linkRecords(new Set<Id>{ fakeAccountId(5) })
            .chain();

        Assert.areEqual('Reserve stock', result.job.jobName);
        Assert.areEqual('Order pipeline', result.job.chainName);
        Assert.areEqual(
            new List<String>{
                fakeAccountId(1),
                fakeAccountId(2),
                fakeAccountId(3),
                fakeAccountId(4),
                fakeAccountId(5)
            },
            keysOf(result.job.links)
        );
    }

    @IsTest
    private static void shouldCarryNamesAndEveryLinkFormOnAChunkJob() {
        Async.Result result = Async.chunk(
                new OrderMarkerChunkJob(),
                ChunkSource.of(createAccounts(1))
            )
            .name('Reprice')
            .chainName('Nightly')
            .linkRecord(new Account(Id = fakeAccountId(1)))
            .linkRecord(fakeAccountId(2))
            .linkRecords(new List<SObject>{ new Account(Id = fakeAccountId(3)) })
            .linkRecords(new List<Id>{ fakeAccountId(4) })
            .linkRecords(new Set<Id>{ fakeAccountId(5) })
            .linkExternalRecord('NetSuite', 'Customer', '4711')
            .linkExternalRecords(
                new List<Async.RecordLink>{ new Async.RecordLink('SAP', 'Order', '42') }
            )
            .chain();

        Assert.areEqual('Reprice', result.job.jobName);
        Assert.areEqual('Nightly', result.job.chainName);
        Assert.areEqual(
            new List<String>{
                fakeAccountId(1),
                fakeAccountId(2),
                fakeAccountId(3),
                fakeAccountId(4),
                fakeAccountId(5),
                '4711',
                '42'
            },
            keysOf(result.job.links)
        );
    }

    @IsTest
    private static void shouldRejectPriorityCombinedWithNextInChainOnAChunkJob() {
        String priorityFirst;
        String nextInChainFirst;

        try {
            Async.chunk(new UngatedChunkJob(), ChunkSource.of(createAccounts(1)))
                .priority(1)
                .nextInChain();
        } catch (Exception ex) {
            priorityFirst = ex.getMessage();
        }
        try {
            Async.chunk(new UngatedChunkJob(), ChunkSource.of(createAccounts(1)))
                .nextInChain()
                .priority(1);
        } catch (Exception ex) {
            nextInChainFirst = ex.getMessage();
        }

        Assert.areEqual(QueueableManager.ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN, priorityFirst);
        Assert.areEqual(
            QueueableManager.ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN,
            nextInChainFirst
        );
    }

    @IsTest
    private static void shouldTakeAListOfExternalLinksOnTheQueueableBuilder() {
        Async.Result result = Async.queueable(new SuccessfulQueueableTest())
            .linkExternalRecords(
                new List<Async.RecordLink>{ new Async.RecordLink('SAP', 'Order', '42') }
            )
            .chain();

        Assert.areEqual(new List<String>{ '42' }, keysOf(result.job.links));
        Assert.areEqual(new List<String>{ 'SAP' }, sourcesOf(result.job.links));
    }

    @IsTest
    private static void shouldBufferEveryLinkFormFromInsideARunningJob() {
        QueueableChain chain = new QueueableChain();
        chain.addJob(new EveryLinkFormJob());
        QueueableManager.get().setChain(chain);

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());

        Assert.areEqual(
            new List<String>{
                fakeAccountId(1),
                fakeAccountId(2),
                fakeAccountId(3),
                fakeAccountId(4),
                '4711',
                '42'
            },
            keysOf(chain.getCurrentJob().links)
        );
    }

    @IsTest
    private static void shouldRejectAnExternalLinkOutsideAJob() {
        String message;

        try {
            Async.linkExternalRecord('NetSuite', 'Customer', '4711');
        } catch (Exception ex) {
            message = ex.getMessage();
        }

        Assert.areEqual(QueueableManager.ERROR_MESSAGE_LINK_RECORD_OUTSIDE_JOB, message);
    }

    @IsTest
    private static void shouldHaveNoOutcomeForAStatusThatIsNotFinal() {
        Assert.isNull(QueueableManager.outcomeOf(QueueableManager.STATUS_ENQUEUED));
    }

    @IsTest
    private static void shouldKeepEachChainTogetherWhenRequeueingSeveral() {
        QueueableChain firstCapture = chainStoringPayloads();
        QueueableChain secondCapture = chainStoringPayloads();
        RequeueableJob firstOfA = new RequeueableJob('A1');
        RequeueableJob secondOfA = new RequeueableJob('A2');
        RequeueableJob firstOfB = new RequeueableJob('B1');
        RequeueableJob secondOfB = new RequeueableJob('B2');
        firstCapture.addJob(firstOfA);
        firstCapture.addJob(secondOfA);
        secondCapture.addJob(firstOfB);
        secondCapture.addJob(secondOfB);
        Set<Id> rowIds = new Set<Id>{
            storedRowInChain(secondOfB, 2, null).Id,
            storedRowInChain(secondOfA, 2, null).Id,
            storedRowInChain(firstOfB, 1, null).Id,
            storedRowInChain(firstOfA, 1, null).Id
        };

        Async.RequeueSummary summary = Async.requeue(rowIds);

        Assert.areNotEqual(firstOfA.chainId, firstOfB.chainId);
        Boolean chainAFirst = firstOfA.chainId.compareTo(firstOfB.chainId) < 0;
        Assert.areEqual(
            chainAFirst
                ? new List<String>{ 'A1', 'A2', 'B1', 'B2' }
                : new List<String>{ 'B1', 'B2', 'A1', 'A2' },
            tagsOf(summary.enqueueResult.queueableChainState.jobs)
        );
    }

    @IsTest
    private static void shouldRequeueOldestFirstWhenRowsShareASequence() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob newer = new RequeueableJob('NEWER');
        RequeueableJob older = new RequeueableJob('OLDER');
        capture.addJob(newer);
        capture.addJob(older);
        AsyncResult__c newerRow = storedRowInChain(newer, 1, null);
        AsyncResult__c olderRow = storedRowInChain(older, 1, null);
        Test.setCreatedDate(newerRow.Id, System.now().addHours(-1));
        Test.setCreatedDate(olderRow.Id, System.now().addHours(-2));

        Async.RequeueSummary summary = Async.requeue(new Set<Id>{ newerRow.Id, olderRow.Id });

        Assert.areEqual(
            new List<String>{ 'OLDER', 'NEWER' },
            tagsOf(summary.enqueueResult.queueableChainState.jobs)
        );
    }

    @IsTest
    private static void shouldRecordWhyAFrameworkFailureWasRefused() {
        new AsyncResultWriter()
            .recordFrameworkFailure(
                tooLongForChainId(),
                null,
                new DmlException('Original failure')
            );
        Test.getEventBus().deliver();

        AsyncResult__c refusal = [SELECT ClassName__c, ExceptionMessage__c FROM AsyncResult__c];
        Assert.areEqual(AsyncLibEventSubscriber.class.getName(), refusal.ClassName__c);
        Assert.isTrue(
            refusal.ExceptionMessage__c.startsWith(AsyncResultWriter.EVENT_FRAMEWORK_FAILED),
            refusal.ExceptionMessage__c
        );
    }

    @IsTest
    private static void shouldNotThrowWhenAnEventFailureCannotBeRecordedEither() {
        AsyncResultWriter.recordEventFailure('x'.repeat(256), 'Failure', 'Original failure');

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResult__c]);
    }

    @IsTest
    private static void shouldNotRecordAJobThatAlreadyHasAResult() {
        RequeueableJob job = trackedJob();
        job.resultCreated = true;

        new AsyncResultWriter()
            .recordResults(new List<QueueableJob>{ job }, new Map<String, Async.Outcome>());

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResult__c]);
    }

    @IsTest
    private static void shouldWarnAndCarryOnWhenTheEnqueuedRowCannotBeInserted() {
        RequeueableJob job = trackedJob();
        job.chainId = tooLongForChainId();

        new AsyncResultWriter().createEnqueuedPlaceholders(new List<QueueableJob>{ job }, null);

        Assert.isTrue(
            hasWarning(job, QueueableManager.WARNING_PROGRESS_ROW_NOT_WRITTEN),
            job.retryHistory
        );
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResult__c]);
    }

    @IsTest
    private static void shouldWarnWhenAResequencedRowCannotBeUpdated() {
        RequeueableJob job = trackedJob();
        AsyncResultWriter writer = writerWhoseEnqueuedRowWasDeleted(job);
        writer.markResequenced(job.customJobId);

        writer.createEnqueuedPlaceholders(new List<QueueableJob>{ job }, null);

        Assert.isTrue(
            hasWarning(job, QueueableManager.WARNING_PROGRESS_ROW_NOT_WRITTEN),
            job.retryHistory
        );
    }

    @IsTest
    private static void shouldWarnWhenAnEnqueuedRowCannotBeDeleted() {
        RequeueableJob job = trackedJob();
        AsyncResultWriter writer = writerWhoseEnqueuedRowWasDeleted(job);

        writer.deletePlaceholdersOfUnprocessedJobs(new List<QueueableJob>{ job }, job);

        Assert.isTrue(
            hasWarning(job, QueueableManager.WARNING_PROGRESS_ROW_NOT_WRITTEN),
            job.retryHistory
        );
    }

    @IsTest
    private static void shouldWarnWhenTheEnqueuedRowCannotBeMovedToTheNextAttempt() {
        RequeueableJob job = trackedJob();
        AsyncResultWriter writer = writerWhoseEnqueuedRowWasDeleted(job);

        writer.updatePlaceholderForRetry(job, 1, 0);

        Assert.isTrue(
            hasWarning(job, QueueableManager.WARNING_PROGRESS_ROW_NOT_WRITTEN),
            job.retryHistory
        );
    }

    @IsTest
    private static void shouldWarnAndKeepTheRowWhenARecordLinkCannotBeWritten() {
        RequeueableJob job = trackedJob();
        job.linkExternalRecords(
            new List<Async.RecordLink>{
                new Async.RecordLink('NetSuite', 'Customer', 'k'.repeat(256))
            }
        );

        new AsyncResultWriter().createEnqueuedPlaceholders(new List<QueueableJob>{ job }, null);

        Assert.isTrue(
            hasWarning(job, QueueableManager.WARNING_RECORD_LINKS_NOT_WRITTEN),
            job.retryHistory
        );
        Assert.areEqual(1, [SELECT COUNT() FROM AsyncResult__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResultLink__c]);
    }

    private static RequeueableJob trackedJob() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        RequeueableJob job = new RequeueableJob('TRACKED');
        new QueueableChain().addJob(job);
        return job;
    }

    private static AsyncResultWriter writerWhoseEnqueuedRowWasDeleted(QueueableJob job) {
        AsyncResultWriter writer = new AsyncResultWriter();
        writer.createEnqueuedPlaceholders(new List<QueueableJob>{ job }, null);
        delete [SELECT Id FROM AsyncResult__c];
        return writer;
    }

    @SuppressWarnings('PMD.OperationWithLimitsInLoop')
    private static void useUpAllDmlStatements() {
        while (Limits.getDmlStatements() < Limits.getLimitDmlStatements()) {
            Database.setSavepoint();
        }
    }

    private static void useUpAllEventPublishes() {
        while (Limits.getPublishImmediateDML() < Limits.getLimitPublishImmediateDML()) {
            EventBus.publish(new AsyncLibEvent__e(Type__c = 'FILLER', Payload__c = '[]'));
        }
    }

    private static String tooLongForChainId() {
        return tooLongFor(AsyncResult__c.ChainId__c);
    }

    private static String tooLongFor(SObjectField field) {
        return 'x'.repeat(field.getDescribe().getLength() + 1);
    }

    private static Boolean hasWarning(QueueableJob job, String warningTemplate) {
        String expectedStart = String.format(
            warningTemplate.substringBefore('{1}'),
            new List<String>{ job.className }
        );
        return job.retryHistory?.contains(expectedStart) == true;
    }

    @IsTest
    private static void shouldRejectPriorityCombinedWithNextInChain() {
        String priorityFirst;
        String nextInChainFirst;

        try {
            Async.queueable(new SuccessfulQueueableTest()).priority(1).nextInChain();
        } catch (Exception ex) {
            priorityFirst = ex.getMessage();
        }
        try {
            Async.queueable(new SuccessfulQueueableTest()).nextInChain().priority(1);
        } catch (Exception ex) {
            nextInChainFirst = ex.getMessage();
        }

        Assert.areEqual(QueueableManager.ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN, priorityFirst);
        Assert.areEqual(
            QueueableManager.ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN,
            nextInChainFirst
        );
    }

    @IsTest
    private static void shouldRejectLinkRecordOutsideAJob() {
        String message;

        try {
            Async.linkRecord(fakeAccountId(1));
        } catch (Exception ex) {
            message = ex.getMessage();
        }

        Assert.areEqual(QueueableManager.ERROR_MESSAGE_LINK_RECORD_OUTSIDE_JOB, message);
    }

    @IsTest
    private static void shouldBufferLinkedRecordsOnTheCurrentJobWithoutDml() {
        RecordLinkingJob job = new RecordLinkingJob();
        job.toLink = fakeAccountId(7);
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());

        Assert.areEqual(0, dmlStatementsAfterLink, 'Linking buffers ids, it never writes.');
        Assert.areEqual(new List<String>{ fakeAccountId(7) }, keysOf(chain.getCurrentJob().links));
    }

    @IsTest
    private static void shouldExposeNamesOnLifecycleContexts() {
        Async.queueable(new ContextCapturingJob()).name('Named').chainName('Chain').chain();

        Assert.areEqual('Named', capturedJobContext.jobName);
        Assert.areEqual('Chain', capturedJobContext.chainName);
    }

    @IsTest
    private static void shouldInsertNextInChainJobRightAfterTheCurrentOne() {
        insertsByTag = new Map<String, List<String>>{ 'A' => new List<String>{ 'X' } };

        Test.startTest();
        Async.queueable(orderMarker('A')).chain(orderMarker('B')).chain(orderMarker('C')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'X', 'B', 'C' }, runOrder);
    }

    @IsTest
    private static void shouldRunNestedNextInChainJobsInInsertionOrder() {
        insertsByTag = new Map<String, List<String>>{
            'A' => new List<String>{ 'X', 'Y' },
            'X' => new List<String>{ 'Z' }
        };

        Test.startTest();
        Async.queueable(orderMarker('A')).chain(orderMarker('B')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'X', 'Z', 'Y', 'B' }, runOrder);
    }

    @IsTest
    private static void shouldRunNextInChainJobAfterTheCurrentChunkPage() {
        List<Account> accounts = createAccounts(6);
        insertsByTag = new Map<String, List<String>>{ 'page1' => new List<String>{ 'X' } };

        Test.startTest();
        Async.chunk(new OrderMarkerChunkJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'page1', 'X', 'page2', 'page3' }, runOrder);
    }

    @IsTest
    private static void shouldRejectNextInChainOutsideAChain() {
        String message;

        try {
            Async.queueable(orderMarker('X')).nextInChain().enqueue();
        } catch (Exception ex) {
            message = ex.getMessage();
        }

        Assert.areEqual(QueueableManager.ERROR_MESSAGE_NEXT_IN_CHAIN_OUTSIDE_CHAIN, message);
    }

    @IsTest
    private static void shouldNotLetPriorityOutrankNextInChain() {
        insertsByTag = new Map<String, List<String>>{ 'A' => new List<String>{ 'X' } };
        priorityChainByTag = new Map<String, String>{ 'A' => 'P' };

        Test.startTest();
        Async.queueable(orderMarker('A')).chain(orderMarker('B')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'X', 'P', 'B' }, runOrder);
    }

    @IsTest
    private static void shouldResequencePlaceholdersAfterANextInChainInsert() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        insertsByTag = new Map<String, List<String>>{ 'A' => new List<String>{ 'X' } };
        sequenceSnapshotTag = 'X';

        Test.startTest();
        Async.queueable(orderMarker('A')).chain(orderMarker('B')).chain(orderMarker('C')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'X', 'B', 'C' }, runOrder);
        Assert.areEqual(3, placeholderSequenceSeen.get('B'), 'B\'s placeholder moved behind X.');
        Assert.areEqual(4, placeholderSequenceSeen.get('C'));
    }

    @IsTest
    private static void shouldPlaceANextInChainChunkRunOnceForAllItsPages() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        chunkSourceRecords = createAccounts(6);

        Test.startTest();
        Async.queueable(new ChunkInsertingJob())
            .chain(orderMarker('B'))
            .chain(orderMarker('C'))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'page1', 'page2', 'page3', 'B', 'C' }, runOrder);
        AsyncResult__c inserter = [
            SELECT CustomJobId__c
            FROM AsyncResult__c
            WHERE ClassName__c LIKE '%ChunkInsertingJob'
        ];
        Map<String, AsyncResult__c> rowByName = new Map<String, AsyncResult__c>();
        for (AsyncResult__c row : [
            SELECT JobName__c, ChainSequence__c, AddedByCustomJobId__c, ChunkPage__c
            FROM AsyncResult__c
            WHERE JobName__c != NULL OR ChunkPage__c != NULL
        ]) {
            rowByName.put(row.JobName__c ?? 'page' + row.ChunkPage__c.intValue(), row);
        }
        Assert.areEqual(
            3,
            rowByName.get('B').ChainSequence__c,
            'Queued jobs shift once, not once per page.'
        );
        Assert.areEqual(4, rowByName.get('C').ChainSequence__c);
        for (Integer pageNumber = 1; pageNumber <= 3; pageNumber++) {
            AsyncResult__c pageRow = rowByName.get('page' + pageNumber);
            Assert.areEqual(2, pageRow.ChainSequence__c, 'Every page keeps the run slot.');
            Assert.areEqual(inserter.CustomJobId__c, pageRow.AddedByCustomJobId__c);
        }
    }

    @IsTest
    private static void shouldRunAJobSerializedBeforeTheProgressFieldsExisted() {
        Map<String, Object> serialized = (Map<String, Object>) JSON.deserializeUntyped(
            JSON.serialize(new SuccessfulQueueableTest())
        );
        serialized.remove('nextInChain');
        serialized.remove('recordLinksWritten');
        SuccessfulQueueableTest legacy = (SuccessfulQueueableTest) JSON.deserialize(
            JSON.serialize(serialized),
            SuccessfulQueueableTest.class
        );
        Assert.isNull(legacy.nextInChain, 'Pre-3.2 chain state has no such field.');

        Test.startTest();
        Async.queueable(legacy)
            .linkRecord(fakeAccountId(1))
            .chain(new SuccessfulQueueableTest())
            .enqueue();
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM Account]);
        Assert.areEqual(1, [SELECT COUNT() FROM AsyncResultLink__c]);
    }

    @IsTest
    private static void shouldReinsertTheResultWhenThePlaceholderWasDeletedMidFlight() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false)).chain(markerJob('B', false)).enqueue();
        delete [SELECT Id FROM AsyncResult__c WHERE Status__c = :QueueableManager.STATUS_ENQUEUED];
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM Account], 'The chain keeps running.');
        List<AsyncResult__c> rows = [
            SELECT Status__c, RetryHistory__c
            FROM AsyncResult__c
            WHERE Status__c = :QueueableManager.STATUS_COMPLETED
        ];
        Assert.areEqual(2, rows.size());
        Assert.isTrue(
            rows[0].RetryHistory__c.contains('could not be updated'),
            'The replaced row says why: ' + rows[0].RetryHistory__c
        );
    }

    @IsTest
    private static void shouldNotDuplicateALinkWrittenWithThePlaceholder() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        RecordLinkingJob job = new RecordLinkingJob();
        job.toLink = fakeAccountId(7);

        Test.startTest();
        Async.queueable(job).linkRecord(fakeAccountId(7)).enqueue();
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM AsyncResultLink__c]);
    }

    @IsTest
    private static void shouldKeepTheChainGoingWhenANameIsLongerThanItsField() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        String nameFromDynamicData = 'x'.repeat(120);

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .name(nameFromDynamicData)
            .chainName(nameFromDynamicData)
            .chain(markerJob('B', false))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM Account], 'The chain keeps running.');
        AsyncResult__c named = [
            SELECT JobName__c, ChainName__c
            FROM AsyncResult__c
            WHERE JobName__c != NULL
            LIMIT 1
        ];
        Assert.areEqual(80, named.JobName__c.length());
        Assert.areEqual(80, named.ChainName__c.length());
        Assert.isTrue(named.JobName__c.endsWith('...'), 'Shortened, not cut: ' + named.JobName__c);
    }

    @IsTest
    private static void shouldKeepTheChainGoingWhenANameIsLongerThanItsFieldWithProgressTracking() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        String nameFromDynamicData = 'x'.repeat(120);

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .name(nameFromDynamicData)
            .chain(markerJob('B', false))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM Account]);
        Assert.areEqual(
            2,
            [
                SELECT COUNT()
                FROM AsyncResult__c
                WHERE Status__c = :QueueableManager.STATUS_COMPLETED
            ]
        );
    }

    @IsTest
    private static void shouldKeepEnqueueTimeLinksOnADeepClonedJob() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(new QueueableJobTest1())
            .deepClone()
            .linkRecord(fakeAccountId(1))
            .linkExternalRecord('NetSuite', 'Customer', '4711')
            .enqueue();
        Test.stopTest();

        Assert.areEqual(new Set<String>{ fakeAccountId(1), '4711' }, linkKeysStored());
    }

    @IsTest
    private static void shouldKeepTwoLinksApartWhenTheSourceContainsTheSeparator() {
        String pipeInSource = QueueableManager.linkIdentityOf(
            new Async.RecordLink('A|B', null, 'C')
        );
        String pipeInKey = QueueableManager.linkIdentityOf(new Async.RecordLink('A', null, 'B|C'));
        String backslashBeforeSeparator = QueueableManager.linkIdentityOf(
            new Async.RecordLink('A\\', null, '|C')
        );

        Assert.areNotEqual(pipeInSource, pipeInKey);
        Assert.areNotEqual(pipeInSource, backslashBeforeSeparator);
        Assert.areNotEqual(pipeInKey, backslashBeforeSeparator);
    }

    @IsTest
    private static void shouldKeepTheLinkIdentityStoredRowsWereKeyedWithForAPlainSource() {
        Assert.areEqual(
            'NetSuite|4711',
            QueueableManager.linkIdentityOf(new Async.RecordLink('NetSuite', 'Customer', '4711'))
        );
        Assert.areEqual(
            '|4711',
            QueueableManager.linkIdentityOf(new Async.RecordLink(null, null, '4711'))
        );
    }

    private static Set<String> linkKeysStored() {
        Set<String> keys = new Set<String>();
        for (AsyncResultLink__c link : [SELECT Key__c FROM AsyncResultLink__c]) {
            keys.add(link.Key__c);
        }
        return keys;
    }

    @IsTest
    private static void shouldRecordTheDmlBudgetTruncationOnTheResultRow() {
        AsyncResultWriter.dmlRowReserve = Limits.getLimitDmlRows() - 3;

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .linkRecords(
                new List<Id>{
                    fakeAccountId(1),
                    fakeAccountId(2),
                    fakeAccountId(3),
                    fakeAccountId(4)
                }
            )
            .enqueue();
        Test.stopTest();

        AsyncResult__c row = [SELECT RetryHistory__c FROM AsyncResult__c];
        Assert.isTrue(
            row.RetryHistory__c?.contains('no DML rows left') == true,
            'The row says links were dropped: ' + row.RetryHistory__c
        );
        Assert.isTrue([SELECT COUNT() FROM AsyncResultLink__c] < 4);
    }

    @IsTest
    private static void shouldRemoveThePlaceholderWhenTheEnqueueFails() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        AsyncOptions options = new AsyncOptions();
        options.DuplicateSignature = QueueableDuplicateSignature.Builder()
            .addString(TEST_SIGNATURE_NAME)
            .build();
        String message;

        Test.startTest();
        Async.queueable(markerJob('A', false)).asyncOptions(options).enqueue();
        Async.queueable(markerJob('B', false))
            .asyncOptions(options)
            .continueOnJobEnqueueFail()
            .enqueue();
        try {
            Async.queueable(markerJob('C', false)).asyncOptions(options).enqueue();
        } catch (Exception ex) {
            message = ex.getMessage();
        }
        Integer placeholders = [
            SELECT COUNT()
            FROM AsyncResult__c
            WHERE Status__c = :QueueableManager.STATUS_ENQUEUED
        ];
        Test.stopTest();

        Assert.isNotNull(message, 'The duplicate signature rejects the third enqueue.');
        Assert.areEqual(1, placeholders, 'Only the job that was really enqueued keeps its row.');
    }

    @IsTest
    private static void shouldRecordAConfigurationWarningOnce() {
        QueueableJob job = new SuccessfulQueueableTest();

        job.recordConfigurationWarning('clamped');
        job.recordConfigurationWarning('clamped');

        Assert.areEqual('clamped', job.retryHistory);
    }

    @IsTest
    private static void shouldWriteEnqueuedPlaceholdersAtEnqueueWhenTrackingProgress() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .name('First')
            .chainName('Chain')
            .chain(markerJob('B', false))
            .chain(markerJob('C', false))
            .enqueue();
        List<AsyncResult__c> placeholders = [
            SELECT Status__c, SalesforceJobId__c, ChainSequence__c, JobName__c, ChainName__c
            FROM AsyncResult__c
            ORDER BY ChainSequence__c
        ];
        Test.stopTest();

        Assert.areEqual(3, placeholders.size(), 'Every job of the chain gets a row at enqueue.');
        for (AsyncResult__c placeholder : placeholders) {
            Assert.areEqual(QueueableManager.STATUS_ENQUEUED, placeholder.Status__c);
            Assert.areEqual('Chain', placeholder.ChainName__c);
        }
        Assert.isNotNull(placeholders[0].SalesforceJobId__c, 'The job handed to the platform.');
        Assert.isNull(placeholders[1].SalesforceJobId__c, 'Not handed over yet.');
        Assert.areEqual('First', placeholders[0].JobName__c);
        Assert.areEqual(
            new List<Decimal>{ 1, 2, 3 },
            new List<Decimal>{
                placeholders[0].ChainSequence__c,
                placeholders[1].ChainSequence__c,
                placeholders[2].ChainSequence__c
            }
        );
    }

    @IsTest
    private static void shouldUpdateThePlaceholderInsteadOfInsertingASecondRow() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false)).chain(markerJob('B', false)).enqueue();
        Test.stopTest();

        List<AsyncResult__c> rows = [
            SELECT Status__c, StartedAt__c, FinishedAt__c, SalesforceJobId__c, NextAttemptAt__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(2, rows.size(), 'The placeholder is updated, never duplicated.');
        for (AsyncResult__c row : rows) {
            Assert.areEqual(QueueableManager.STATUS_COMPLETED, row.Status__c);
            Assert.isNotNull(row.StartedAt__c);
            Assert.isTrue(row.FinishedAt__c >= row.StartedAt__c);
            Assert.isNotNull(row.SalesforceJobId__c);
            Assert.isNull(row.NextAttemptAt__c);
        }
    }

    @IsTest
    private static void shouldRecordRetryOnThePlaceholderRow() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        MarkerJob job = markerJob('F', true);
        job.rollbackOnJobExecuteFail = true;
        job.maxRetries = 1;
        job.backoff = Backoff.fixed(2);
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);
        chain.enqueueNextJobIfAny();

        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        chain.enqueueNextJobIfAnyFromFinalizer(
            new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS)
        );

        List<AsyncResult__c> rows = [
            SELECT Status__c, RetryAttempts__c, NextAttemptAt__c, RetryHistory__c, DelayMinutes__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(1, rows.size());
        Assert.areEqual(QueueableManager.STATUS_ENQUEUED, rows[0].Status__c);
        Assert.areEqual(1, rows[0].RetryAttempts__c);
        Assert.isTrue(rows[0].NextAttemptAt__c > System.now().addMinutes(1), 'Due in 2 minutes.');
        Assert.isNull(rows[0].DelayMinutes__c, 'A backoff is not a delay the caller asked for.');
        Assert.isTrue(rows[0].RetryHistory__c.contains('Attempt 1'));
    }

    @IsTest
    private static void shouldKeepPlaceholderThroughRetryAndRecordAttempts() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(markerJob('F', true)).retry(2).rollbackOnJobExecuteFail().enqueue();
        Test.stopTest();

        List<AsyncResult__c> rows = [
            SELECT Status__c, RetryAttempts__c, NextAttemptAt__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(1, rows.size(), 'One row for the job, across every attempt.');
        Assert.areEqual(QueueableManager.STATUS_FAILED, rows[0].Status__c);
        Assert.areEqual(2, rows[0].RetryAttempts__c);
        Assert.isNull(rows[0].NextAttemptAt__c, 'Cleared once the job settles.');
    }

    @IsTest
    private static void shouldWriteJunctionRowsForEnqueueTimeLinksAtPlaceholderTime() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        Account linked = new Account(Name = 'Linked');
        insert linked;

        Test.startTest();
        Async.queueable(markerJob('A', false)).linkRecord(linked).enqueue();
        Integer linksBeforeRun = [
            SELECT COUNT()
            FROM AsyncResultLink__c
            WHERE Key__c = :linked.Id
        ];
        Test.stopTest();

        Assert.areEqual(1, linksBeforeRun, 'Linked while still enqueued.');
        List<AsyncResultLink__c> links = [
            SELECT ObjectName__c, AsyncResult__r.Status__c
            FROM AsyncResultLink__c
            WHERE Key__c = :linked.Id
        ];
        Assert.areEqual(1, links.size(), 'The terminal write adds no second link.');
        Assert.areEqual('Account', links[0].ObjectName__c);
        Assert.areEqual(QueueableManager.STATUS_COMPLETED, links[0].AsyncResult__r.Status__c);
    }

    @IsTest
    private static void shouldWriteJunctionRowsForRuntimeLinksAtTerminalTime() {
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>();
        Account linked = new Account(Name = 'Linked');
        insert linked;
        RecordLinkingJob job = new RecordLinkingJob();
        job.toLink = linked.Id;

        Test.startTest();
        Async.queueable(job).enqueue();
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM AsyncResultLink__c WHERE Key__c = :linked.Id],
            'A runtime link forces the result row and lands with it.'
        );
    }

    @IsTest
    private static void shouldForceAResultRowForAJobWithRecordLinks() {
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>();

        Test.startTest();
        Async.queueable(markerJob('A', false)).linkRecord(fakeAccountId(1)).enqueue();
        Test.stopTest();

        Assert.areEqual(
            QueueableManager.STATUS_COMPLETED,
            [SELECT Status__c FROM AsyncResult__c].Status__c,
            'Linking a job to a record is opting into a row for it.'
        );
    }

    @IsTest
    private static void shouldWriteAnExternalLinkAsGiven() {
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>();

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .linkExternalRecord('NetSuite', 'Customer', '4711')
            .linkExternalRecord(null, null, '4711')
            .enqueue();
        Test.stopTest();

        List<AsyncResultLink__c> links = [
            SELECT Key__c, Source__c, ObjectName__c, UniqueKey__c, AsyncResult__c
            FROM AsyncResultLink__c
            ORDER BY CreatedDate, Id
        ];
        Assert.areEqual(2, links.size(), 'Same key under another source is another link.');
        Assert.areEqual('NetSuite', links[0].Source__c);
        Assert.areEqual('Customer', links[0].ObjectName__c);
        Assert.areEqual('4711', links[0].Key__c);
        Assert.isNull(links[1].Source__c, 'Nothing given, nothing stamped.');
        Assert.isNull(links[1].ObjectName__c);
        Assert.areEqual(59, links[0].UniqueKey__c.length(), 'Result id, colon, SHA1 hex.');
        Assert.isTrue(links[0].UniqueKey__c.startsWith(links[0].AsyncResult__c + ':'));
    }

    @IsTest
    private static void shouldCarryTheStoredLinksIntoTheReplay() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob job = new RequeueableJob('ONE');
        capture.addJob(job);
        AsyncResult__c row = storedRowInChain(job, 1, null);
        insert new List<AsyncResultLink__c>{
            new AsyncResultLink__c(
                AsyncResult__c = row.Id,
                Key__c = fakeAccountId(1),
                Source__c = QueueableManager.SOURCE_SALESFORCE,
                ObjectName__c = 'Account',
                UniqueKey__c = row.Id + ':a'
            ),
            new AsyncResultLink__c(
                AsyncResult__c = row.Id,
                Key__c = '4711',
                Source__c = 'NetSuite',
                ObjectName__c = 'Customer',
                UniqueKey__c = row.Id + ':b'
            )
        };

        Async.RequeueSummary summary = Async.requeue(new Set<Id>{ row.Id });

        QueueableJob replay = summary.enqueueResult.queueableChainState.jobs[0];
        Assert.areEqual(
            new List<String>{ fakeAccountId(1), '4711' },
            keysOf(replay.links),
            'Links come from the stored rows, so runtime links replay too.'
        );
        Assert.areEqual(
            new List<String>{ QueueableManager.SOURCE_SALESFORCE, 'NetSuite' },
            sourcesOf(replay.links)
        );
    }

    @IsTest
    private static void shouldLinkARecordWhosePrefixHasNoApexType() {
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>();
        Id noApexType = Id.valueOf(
            CaseComment.SObjectType.getDescribe().getKeyPrefix() + '1'.leftPad(12, '0')
        );

        Test.startTest();
        Async.queueable(markerJob('A', false)).linkRecord(noApexType).enqueue();
        Test.stopTest();

        AsyncResultLink__c link = [
            SELECT ObjectName__c
            FROM AsyncResultLink__c
            WHERE Key__c = :noApexType
        ];
        Assert.isNull(link.ObjectName__c, 'No type to name, the link is still written.');
        Assert.areEqual(1, accountCount('A'), 'The chain was not harmed.');
    }

    @IsTest
    private static void shouldTruncateRecordLinksAtTheConfiguredMaximumAndWarn() {
        Map<String, QueueableJobSetting__mdt> settings = resultsEnabledForAll();
        settings.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL).MaxRecordLinks__c = 3;
        QueueableJobSettings.jobSettingByName = settings;
        MarkerJob job = markerJob('A', false);

        Test.startTest();
        Async.queueable(job)
            .linkRecords(
                new List<Id>{
                    fakeAccountId(1),
                    fakeAccountId(2),
                    fakeAccountId(3),
                    fakeAccountId(4),
                    fakeAccountId(5)
                }
            )
            .enqueue();
        Test.stopTest();

        Assert.areEqual(3, [SELECT COUNT() FROM AsyncResultLink__c]);
        Assert.isTrue(
            [SELECT RetryHistory__c FROM AsyncResult__c]
                .RetryHistory__c.contains(
                    String.format(
                        QueueableManager.WARNING_RECORD_LINKS_TRUNCATED,
                        new List<String>{ '3', job.className, '5' }
                    )
                )
        );
    }

    @IsTest
    private static void shouldStampChainNameFromTheLastJobThatSetIt() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .chainName('First')
            .chain(markerJob('B', false))
            .chain(markerJob('C', false))
            .chainName('Last')
            .enqueue();
        Test.stopTest();

        for (AsyncResult__c row : [SELECT ChainName__c FROM AsyncResult__c]) {
            Assert.areEqual('Last', row.ChainName__c);
        }
    }

    @IsTest
    private static void shouldRecordChunkRunIdAndPageNumbersOnPageRows() {
        List<Account> accounts = createAccounts(6);
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.chunk(new OrderMarkerChunkJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        List<AsyncResult__c> pages = [
            SELECT ChunkRunId__c, ChunkPage__c, ChunkPages__c, CustomJobId__c
            FROM AsyncResult__c
            ORDER BY ChunkPage__c
        ];
        Assert.areEqual(3, pages.size());
        Assert.areEqual(
            pages[0].CustomJobId__c,
            pages[0].ChunkRunId__c,
            'The run id is the first page.'
        );
        for (Integer i = 0; i < 3; i++) {
            Assert.areEqual(pages[0].ChunkRunId__c, pages[i].ChunkRunId__c);
            Assert.areEqual(i + 1, pages[i].ChunkPage__c);
            Assert.areEqual(3, pages[i].ChunkPages__c);
        }
    }

    @IsTest
    private static void shouldKeepARetriedPageInTheChainAndTheRunOfItsPages() {
        List<Account> source = new List<Account>();
        for (Integer i = 1; i <= 6; i++) {
            source.add(new Account(Name = 'P' + i));
        }
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.chunk(new RetryingChunkJob(), ChunkSource.of(source))
            .chunkSize(2)
            .retry(1)
            .restoreStateOnRetry()
            .enqueue();
        Test.stopTest();

        List<AsyncResult__c> pages = [
            SELECT ChunkRunId__c, ChainId__c, RetryAttempts__c
            FROM AsyncResult__c
            ORDER BY ChunkPage__c
        ];
        Assert.areEqual(3, pages.size());
        Assert.areEqual(1, pages[1].RetryAttempts__c, 'The second page ran twice.');
        for (AsyncResult__c page : pages) {
            Assert.areEqual(pages[0].ChainId__c, page.ChainId__c);
            Assert.areEqual(pages[0].ChunkRunId__c, page.ChunkRunId__c);
        }
    }

    @IsTest
    private static void shouldNumberAPrioritizedJobInTheOrderItRuns() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(orderMarker('A')).chain();
        Async.queueable(orderMarker('B')).chain();
        Async.queueable(orderMarker('C')).priority(1).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'C', 'A', 'B' }, runOrder);
        Map<String, AsyncResult__c> rowByName = rowsByJobName();
        Assert.areEqual(1, rowByName.get('C').ChainSequence__c);
        Assert.areEqual(2, rowByName.get('A').ChainSequence__c);
        Assert.areEqual(3, rowByName.get('B').ChainSequence__c);
    }

    @IsTest
    private static void shouldNumberARuntimePriorityJobRightAfterTheRunningOne() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        priorityChainByTag = new Map<String, String>{ 'A' => 'P' };
        sequenceSnapshotTag = 'P';

        Test.startTest();
        Async.queueable(orderMarker('A')).chain(orderMarker('B')).chain(orderMarker('C')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'P', 'B', 'C' }, runOrder);
        Assert.areEqual(3, placeholderSequenceSeen.get('B'), 'B\'s placeholder moved behind P.');
        Assert.areEqual(4, placeholderSequenceSeen.get('C'));
        Map<String, AsyncResult__c> rowByName = rowsByJobName();
        Assert.areEqual(1, rowByName.get('A').ChainSequence__c, 'The running job holds its place.');
        Assert.areEqual(2, rowByName.get('P').ChainSequence__c);
    }

    @IsTest
    private static void shouldNumberNextInChainAheadOfARuntimePriorityJob() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        insertsByTag = new Map<String, List<String>>{ 'A' => new List<String>{ 'X' } };
        priorityChainByTag = new Map<String, String>{ 'A' => 'P' };

        Test.startTest();
        Async.queueable(orderMarker('A')).chain(orderMarker('B')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'A', 'X', 'P', 'B' }, runOrder);
        Map<String, AsyncResult__c> rowByName = rowsByJobName();
        Assert.areEqual(1, rowByName.get('A').ChainSequence__c);
        Assert.areEqual(2, rowByName.get('X').ChainSequence__c);
        Assert.areEqual(3, rowByName.get('P').ChainSequence__c);
        Assert.areEqual(4, rowByName.get('B').ChainSequence__c);
    }

    @IsTest
    private static void shouldKeepAChunkRunInOneSlotWhenAPriorityJobArrivesBetweenPages() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        chunkSourceRecords = createAccounts(6);
        priorityChainByTag = new Map<String, String>{ 'page1' => 'P' };

        Test.startTest();
        Async.chunk(new OrderMarkerChunkJob(), ChunkSource.of(chunkSourceRecords))
            .chunkSize(2)
            .chain(orderMarker('B'))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'page1', 'P', 'page2', 'page3', 'B' }, runOrder);
        for (AsyncResult__c page : [
            SELECT ChainSequence__c
            FROM AsyncResult__c
            WHERE ChunkPage__c != NULL
        ]) {
            Assert.areEqual(1, page.ChainSequence__c, 'Every page keeps the run slot.');
        }
        Map<String, AsyncResult__c> rowByName = rowsByJobName();
        Assert.areEqual(2, rowByName.get('P').ChainSequence__c);
        Assert.areEqual(3, rowByName.get('B').ChainSequence__c);
    }

    @IsTest
    private static void shouldRecordWhichRunningJobAddedAPlainChainedJob() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(new PlainChainingJob()).name('A').chain(orderMarker('B')).enqueue();
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'B', 'Y' }, runOrder);
        Map<String, AsyncResult__c> rowByName = rowsByJobName();
        Assert.areEqual(
            rowByName.get('A').CustomJobId__c,
            rowByName.get('Y').AddedByCustomJobId__c
        );
        Assert.areEqual(3, rowByName.get('Y').ChainSequence__c, 'A plain chain() appends.');
        Assert.isNull(
            rowByName.get('B').AddedByCustomJobId__c,
            'Nothing was running when B was chained.'
        );
    }

    @IsTest
    private static void shouldStopAtTheCapAndResumeAfterTheLastHandledEvent() {
        resultsAndLoggerForBatches(null);
        Integer cap = BatchFailureRecorder.MAX_EVENTS_PER_DELIVERY;
        List<BatchApexErrorEvent> events = batchFailureEvents(cap + 1);

        BatchFailureRecorder.record(events);

        Assert.areEqual(cap, [SELECT COUNT() FROM AsyncResult__c]);
        Assert.areEqual(
            events[cap - 1].ReplayId,
            BatchFailureRecorder.resumeCheckpoint,
            'The rest of the delivery has to come back.'
        );
    }

    @IsTest
    private static void shouldNotAskForRedeliveryWhenTheWholeDeliveryFits() {
        resultsAndLoggerForBatches(null);
        Integer cap = BatchFailureRecorder.MAX_EVENTS_PER_DELIVERY;

        BatchFailureRecorder.record(batchFailureEvents(cap));

        Assert.areEqual(cap, [SELECT COUNT() FROM AsyncResult__c]);
        Assert.isNull(BatchFailureRecorder.resumeCheckpoint);
    }

    @IsTest
    private static void shouldKeepTheRecordsWhenTheLoggerSpendsADmlOnEveryFailure() {
        resultsAndLoggerForBatches(loggerName('DmlBatchFailureLogger'));

        BatchFailureRecorder.record(batchFailureEvents(200));

        Assert.areEqual(
            BatchFailureRecorder.MAX_EVENTS_PER_DELIVERY,
            [
                SELECT COUNT()
                FROM AsyncResult__c
            ]
        );
    }

    @IsTest
    private static void shouldKeepTheDelayOnTheRowAndTheTimeOnlyOnceTheJobIsEnqueued() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(orderMarker('A')).delay(5).chain(orderMarker('B')).delay(10).enqueue();
        Map<String, AsyncResult__c> rowByName = delayRowsByJobName();
        Test.stopTest();

        Assert.areEqual(5, rowByName.get('A').DelayMinutes__c);
        Assert.isTrue(
            rowByName.get('A').NextAttemptAt__c > System.now().addMinutes(4),
            'A is enqueued, so its start is known.'
        );
        Assert.areEqual(10, rowByName.get('B').DelayMinutes__c);
        Assert.isNull(
            rowByName.get('B').NextAttemptAt__c,
            'B waits for A to finish, so its start is not known yet.'
        );
        AsyncResult__c settled = delayRowsByJobName().get('A');
        Assert.areEqual(5, settled.DelayMinutes__c, 'Details still say what was asked for.');
        Assert.isNull(settled.NextAttemptAt__c);
    }

    @IsTest
    private static void shouldTreatADelayInAsyncOptionsLikeAnyOtherDelay() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();
        AsyncOptions options = new AsyncOptions();
        options.MinimumQueueableDelayInMinutes = 3;

        Test.startTest();
        Async.queueable(orderMarker('A')).asyncOptions(options).enqueue();
        AsyncResult__c row = delayRowsByJobName().get('A');
        Test.stopTest();

        Assert.areEqual(3, row.DelayMinutes__c);
        Assert.isNotNull(row.NextAttemptAt__c);
    }

    @IsTest
    private static void shouldNotSetAStartTimeForAJobWithoutADelay() {
        QueueableJobSettings.jobSettingByName = trackProgressForAll();

        Test.startTest();
        Async.queueable(orderMarker('A')).enqueue();
        AsyncResult__c row = delayRowsByJobName().get('A');
        Test.stopTest();

        Assert.isNull(row.DelayMinutes__c);
        Assert.isNull(row.NextAttemptAt__c);
    }

    @IsTest
    private static void shouldRecordParentCustomJobIdOnFinalizerRows() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.queueable(new FinalizerAttachingJob()).enqueue();
        Test.stopTest();

        AsyncResult__c parent = [
            SELECT CustomJobId__c
            FROM AsyncResult__c
            WHERE ParentCustomJobId__c = NULL
        ];
        AsyncResult__c finalizer = [
            SELECT ParentCustomJobId__c, AddedByCustomJobId__c
            FROM AsyncResult__c
            WHERE ParentCustomJobId__c != NULL
        ];
        Assert.areEqual(parent.CustomJobId__c, finalizer.ParentCustomJobId__c);
        Assert.isNull(finalizer.AddedByCustomJobId__c, 'A finalizer already names its parent.');
    }

    @IsTest
    private static void shouldRecordAddedByAndSequenceOnNextInChainRows() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();
        insertsByTag = new Map<String, List<String>>{ 'A' => new List<String>{ 'X' } };

        Test.startTest();
        Async.queueable(orderMarker('A')).priority(3).chain(orderMarker('B')).enqueue();
        Test.stopTest();

        Map<String, AsyncResult__c> rowByName = new Map<String, AsyncResult__c>();
        for (AsyncResult__c row : [
            SELECT JobName__c, CustomJobId__c, AddedByCustomJobId__c, ChainSequence__c, Priority__c
            FROM AsyncResult__c
        ]) {
            rowByName.put(row.JobName__c, row);
        }
        Assert.areEqual(
            rowByName.get('A').CustomJobId__c,
            rowByName.get('X').AddedByCustomJobId__c
        );
        Assert.isNull(rowByName.get('B').AddedByCustomJobId__c);
        Assert.areEqual(1, rowByName.get('A').ChainSequence__c);
        Assert.areEqual(2, rowByName.get('X').ChainSequence__c);
        Assert.areEqual(3, rowByName.get('B').ChainSequence__c, 'Shifted to make room.');
        Assert.areEqual(3, rowByName.get('A').Priority__c);
    }

    @IsTest
    private static void shouldStoreDependenciesJsonOnTheRow() {
        QueueableJobSettings.jobSettingByName = resultsEnabledForAll();

        Test.startTest();
        Async.Result first = Async.queueable(markerJob('A', false)).chain();
        Async.queueable(markerJob('B', false)).dependsOn(Async.after(first).succeeded()).enqueue();
        Test.stopTest();

        AsyncResult__c dependent = [
            SELECT Dependencies__c
            FROM AsyncResult__c
            WHERE CustomJobId__c != :first.customJobId
        ];
        List<Async.Dependency> stored = (List<Async.Dependency>) JSON.deserialize(
            dependent.Dependencies__c,
            List<Async.Dependency>.class
        );
        Assert.areEqual(1, stored.size());
        Assert.areEqual(first.customJobId, stored[0].resolvedTargetCustomJobId);
        Assert.areEqual(Async.Outcome.SUCCESS, stored[0].requiredOutcome);
    }

    @IsTest
    private static void shouldNotWriteAnythingNewWhenNothingIsOptedIn() {
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>();

        Test.startTest();
        Async.queueable(markerJob('A', false))
            .name('Named anyway')
            .chain(markerJob('B', false))
            .enqueue();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResult__c], 'Names alone write nothing.');
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncResultLink__c]);
    }

    @IsTest
    private static void shouldRequeueRowsInChainOrderRegardlessOfInputOrder() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob one = new RequeueableJob('ONE');
        RequeueableJob two = new RequeueableJob('TWO');
        RequeueableJob three = new RequeueableJob('THREE');
        capture.addJob(one);
        capture.addJob(two);
        capture.addJob(three);
        AsyncResult__c rowThree = storedRowInChain(three, 3, null);
        AsyncResult__c rowOne = storedRowInChain(one, 1, null);
        AsyncResult__c rowTwo = storedRowInChain(two, 2, null);

        Async.RequeueSummary summary = Async.requeue(
            new Set<Id>{ rowThree.Id, rowOne.Id, rowTwo.Id }
        );

        Assert.areEqual(
            new List<String>{ 'ONE', 'TWO', 'THREE' },
            tagsOf(summary.enqueueResult.queueableChainState.jobs),
            'Replays run in the order the original chain had.'
        );
    }

    @IsTest
    private static void shouldRebuildDependencyBetweenRequeuedRows() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob a = new RequeueableJob('A');
        RequeueableJob b = new RequeueableJob('B');
        capture.addJob(a);
        capture.addJob(b);
        AsyncResult__c rowA = storedRowInChain(a, 1, null);
        AsyncResult__c rowB = storedRowInChain(
            b,
            2,
            new List<Async.Dependency>{ dependencyOn(a.customJobId, Async.Outcome.SUCCESS) }
        );

        Test.startTest();
        Async.RequeueSummary summary = Async.requeue(new Set<Id>{ rowA.Id, rowB.Id });
        Test.stopTest();

        List<QueueableJob> replay = summary.enqueueResult.queueableChainState.jobs;
        Assert.areEqual(2, replay.size());
        Assert.areEqual(
            replay[0].customJobId,
            replay[1].dependencies[0].resolvedTargetCustomJobId,
            'B now depends on the replayed A.'
        );
        Assert.areEqual(Async.Outcome.SUCCESS, replay[1].dependencies[0].requiredOutcome);
        Assert.isTrue(summary.droppedDependencyByResultId.isEmpty());
        Assert.areEqual(1, accountCount('A'));
        Assert.areEqual(1, accountCount('B'), 'A succeeded, so B ran.');
    }

    @IsTest
    private static void shouldSkipDependentAgainWhenTheReplayedBlockerFailsAgain() {
        QueueableChain capture = chainStoringPayloads();
        QueueableJobSettings.jobSettingByName.get(QueueableManager.QUEUEABLE_JOB_SETTING_ALL)
            .CreateResult__c = true;
        FailingRequeueableJob a = new FailingRequeueableJob();
        a.continueOnJobExecuteFail = true;
        RequeueableJob b = new RequeueableJob('B');
        capture.addJob(a);
        capture.addJob(b);
        AsyncResult__c rowA = storedRowInChain(a, 1, null);
        AsyncResult__c rowB = storedRowInChain(
            b,
            2,
            new List<Async.Dependency>{ dependencyOn(a.customJobId, Async.Outcome.SUCCESS) }
        );

        Test.startTest();
        Async.requeue(new Set<Id>{ rowA.Id, rowB.Id });
        Test.stopTest();

        Assert.areEqual(0, accountCount('B'), 'A failed again, so B was skipped again.');
        Assert.areEqual(
            QueueableManager.STATUS_SKIPPED_DEPENDENCY,
            [SELECT Status__c FROM AsyncResult__c WHERE RequeuedFrom__c = :rowB.Id].Status__c
        );
    }

    @IsTest
    private static void shouldDropDependencyOnAJobOutsideTheSetThatSatisfiedIt() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob b = new RequeueableJob('B');
        capture.addJob(b);
        insert new AsyncResult__c(
            ClassName__c = 'CreateInvoiceJob',
            CustomJobId__c = 'a-id',
            ChainId__c = b.chainId,
            ChainSequence__c = 1,
            JobName__c = 'Create invoice',
            Status__c = QueueableManager.STATUS_COMPLETED
        );
        AsyncResult__c rowB = storedRowInChain(
            b,
            2,
            new List<Async.Dependency>{ dependencyOn('a-id', Async.Outcome.COMPLETED) }
        );

        Async.RequeueSummary summary = Async.requeue(rowB.Id);

        Assert.areEqual(new List<Id>{ rowB.Id }, summary.requeued);
        Assert.areEqual(
            String.format(
                QueueableManager.REQUEUE_DEPENDENCY_DROPPED,
                new List<String>{ 'Create invoice', 'SUCCESS' }
            ),
            summary.droppedDependencyByResultId.get(rowB.Id)
        );
        Assert.isNull(summary.enqueueResult.queueableChainState.jobs[0].dependencies);
    }

    @IsTest
    private static void shouldSkipRowWhoseDependencyOutsideTheSetWasNotMet() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob b = new RequeueableJob('B');
        capture.addJob(b);
        insert new AsyncResult__c(
            ClassName__c = 'CreateInvoiceJob',
            CustomJobId__c = 'a-id',
            ChainId__c = b.chainId,
            ChainSequence__c = 1,
            JobName__c = 'Create invoice',
            Status__c = QueueableManager.STATUS_FAILED
        );
        AsyncResult__c rowB = storedRowInChain(
            b,
            2,
            new List<Async.Dependency>{ dependencyOn('a-id', Async.Outcome.SUCCESS) }
        );

        Async.RequeueSummary summary = Async.requeue(rowB.Id);

        Assert.isTrue(summary.requeued.isEmpty(), 'Nothing runs without its blocker.');
        Assert.areEqual(
            String.format(
                QueueableManager.REQUEUE_SKIPPED_DEPENDENCY_UNMET,
                new List<String>{ 'Create invoice', 'SUCCESS', 'FAILURE' }
            ),
            summary.skipReasonByResultId.get(rowB.Id)
        );
        Assert.isNull(summary.enqueueResult);
        Assert.areEqual(
            AsyncRequeue.STATUS_STORED,
            [SELECT RequeueStatus__c FROM AsyncResult__c WHERE Id = :rowB.Id].RequeueStatus__c,
            'A skipped row stays replayable.'
        );
    }

    @IsTest
    private static void shouldSkipRowWhoseDependencyTargetRowIsGone() {
        QueueableChain capture = chainStoringPayloads();
        RequeueableJob b = new RequeueableJob('B');
        capture.addJob(b);
        AsyncResult__c rowB = storedRowInChain(
            b,
            2,
            new List<Async.Dependency>{ dependencyOn('gone-id', Async.Outcome.SUCCESS) }
        );

        Async.RequeueSummary summary = Async.requeue(rowB.Id);

        Assert.isTrue(summary.requeued.isEmpty());
        Assert.areEqual(
            String.format(
                QueueableManager.REQUEUE_SKIPPED_DEPENDENCY_UNKNOWN,
                new List<String>{ 'gone-id' }
            ),
            summary.skipReasonByResultId.get(rowB.Id)
        );
    }

    private static AsyncResult__c storedRowInChain(
        QueueableJob capturedJob,
        Integer sequence,
        List<Async.Dependency> dependencies
    ) {
        AsyncResult__c stored = new AsyncResult__c(
            ClassName__c = capturedJob.className,
            CustomJobId__c = capturedJob.customJobId,
            ChainId__c = capturedJob.chainId,
            ChainSequence__c = sequence,
            JobName__c = capturedJob.jobName,
            Status__c = QueueableManager.STATUS_FAILED,
            JobPayload__c = capturedJob.requeuePayload,
            PayloadSize__c = capturedJob.requeuePayloadSize,
            RequeueStatus__c = AsyncRequeue.STATUS_STORED,
            Dependencies__c = dependencies == null ? null : JSON.serialize(dependencies)
        );
        insert stored;
        return stored;
    }

    private static List<String> tagsOf(List<QueueableJob> jobs) {
        List<String> tags = new List<String>();
        for (QueueableJob job : jobs) {
            tags.add(((RequeueableJob) job).tag);
        }
        return tags;
    }

    private static Map<String, QueueableJobSetting__mdt> trackProgressForAll() {
        return new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                DeveloperName = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                TrackJobProgress__c = 'Yes'
            )
        };
    }

    private static void insertNextInChainFor(String tag) {
        for (String next : insertsByTag.get(tag) ?? new List<String>()) {
            Async.queueable(orderMarker(next)).nextInChain().enqueue();
        }
        String prioritized = priorityChainByTag.get(tag);
        if (prioritized != null) {
            Async.queueable(orderMarker(prioritized)).priority(1).enqueue();
        }
    }

    private static Map<String, AsyncResult__c> rowsByJobName() {
        Map<String, AsyncResult__c> rowByName = new Map<String, AsyncResult__c>();
        for (AsyncResult__c row : [
            SELECT JobName__c, CustomJobId__c, AddedByCustomJobId__c, ChainSequence__c
            FROM AsyncResult__c
        ]) {
            rowByName.put(row.JobName__c, row);
        }
        return rowByName;
    }

    private static Map<String, AsyncResult__c> delayRowsByJobName() {
        Map<String, AsyncResult__c> rowByName = new Map<String, AsyncResult__c>();
        for (AsyncResult__c row : [
            SELECT JobName__c, DelayMinutes__c, NextAttemptAt__c
            FROM AsyncResult__c
        ]) {
            rowByName.put(row.JobName__c, row);
        }
        return rowByName;
    }

    private static List<BatchApexErrorEvent> batchFailureEvents(Integer count) {
        List<BatchApexErrorEvent> events = new List<BatchApexErrorEvent>();
        for (Integer i = 0; i < count; i++) {
            events.add(batchFailureEvent('System.DmlException'));
        }
        return events;
    }

    private static OrderMarkerJob orderMarker(String tag) {
        OrderMarkerJob job = new OrderMarkerJob();
        job.tag = tag;
        job.jobName = tag;
        return job;
    }

    private static List<Integer> chainSequencesOf(List<QueueableJob> jobs) {
        List<Integer> sequences = new List<Integer>();
        for (QueueableJob job : jobs) {
            sequences.add(job.chainSequence);
        }
        return sequences;
    }

    private static Id fakeAccountId(Integer index) {
        return Id.valueOf('001' + String.valueOf(index).leftPad(12, '0'));
    }

    private static String loggerName(String simpleName) {
        return getClassNameWithNamespaceDotPrefix('AsyncTest.' + simpleName);
    }

    private static Async.Dependency dependencyOn(String customJobId, Async.Outcome outcome) {
        Async.Dependency dependency = new Async.Dependency();
        dependency.resolvedTargetCustomJobId = customJobId;
        dependency.requiredOutcome = outcome;
        return dependency;
    }

    private static Map<String, QueueableJobSetting__mdt> resultsEnabledForAll() {
        return new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                DeveloperName = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                CreateResult__c = true
            )
        };
    }

    private static MarkerJob markerJob(String tag, Boolean shouldFail) {
        MarkerJob job = new MarkerJob();
        job.tag = tag;
        job.shouldFail = shouldFail;
        return job;
    }

    private static LongMessageJob longMessageJob(String message) {
        LongMessageJob job = new LongMessageJob();
        job.message = message;
        return job;
    }

    private static Integer accountCount(String name) {
        return [SELECT COUNT() FROM Account WHERE Name = :name];
    }

    private static Account hookRecord() {
        return [SELECT Description FROM Account WHERE Name = 'HOOK' LIMIT 1];
    }

    private static String getClassNameWithNamespaceDotPrefix(String className) {
        return getNamespaceDotPrefix() + className;
    }

    private static String getNamespaceDotPrefix() {
        String className = AsyncTest.class.getName();
        return className.contains('.') ? className.substringBefore('.') + '.' : '';
    }

    public Iterable<Account> start(Database.BatchableContext bc) {
        // This is just a placeholder to start the batch.
        return new List<Account>{ new Account() };
    }

    public void execute(Database.BatchableContext ctx, List<Account> scope) {
        for (Account acc : scope) {
            acc.Description = 'Processed by: ' + ctx.getJobId();
        }
        if (!scope.isEmpty() && scope[0].Id != null) {
            update scope;
        }
    }

    public void finish(Database.BatchableContext bc) {
        insert new Account(Name = 'Batch Complete', Description = 'Job: ' + bc.getJobId());
    }

    private static AsyncResult__c insertAsyncResultWithAge(String status, Integer ageDays) {
        AsyncResult__c result = new AsyncResult__c(Status__c = status);
        insert result;
        Test.setCreatedDate(result.Id, System.now().addDays(-ageDays));
        return result;
    }

    private static Integer followUpsLeftIn(QueueableChain chain) {
        Integer followUps = 0;
        for (QueueableJob job : chain.jobs) {
            if (job instanceof MarkerJob) {
                followUps++;
            }
        }
        return followUps;
    }

    private static QueueableChain chainWithSettings(QueueableJobSetting__mdt setting) {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = new Map<String, QueueableJobSetting__mdt>{
            setting.QueueableJobName__c => setting
        };
        return chain;
    }

    private static QueueableChain chainRunning(QueueableJob job) {
        QueueableChain chain = new QueueableChain();
        chain.addJob(job);
        QueueableManager.get().setChain(chain);
        return chain;
    }

    private static QueueableChain chainWithEnqueuedJob(QueueableJob job) {
        QueueableChain chain = chainRunning(job);
        job.chain = chain;
        return chain;
    }

    private static AsyncMock.MockFinalizerContext rolledBack() {
        return new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.UNHANDLED_EXCEPTION);
    }

    private static AsyncMock.MockFinalizerContext committed() {
        return new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS);
    }

    private static QueueableChain chainOfMarkerJobs(Integer size) {
        QueueableChain chain = new QueueableChain();
        for (Integer i = 1; i <= size; i++) {
            chain.addJob(markerJob('JOB-' + i, false));
        }
        QueueableManager.get().setChain(chain);
        return chain;
    }

    private static QueueableChain chainThatCannotStart() {
        MarkerJob broken = markerJob('BROKEN', false);
        broken.delay = 11;
        QueueableChain chain = new QueueableChain();
        chain.addJob(broken);
        return chain;
    }

    private static void settleRuns(QueueableChain chain, Integer runs, FinalizerContext outcome) {
        for (Integer i = 0; i < runs; i++) {
            chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
            chain.enqueueNextJobIfAnyFromFinalizer(outcome);
        }
    }

    private static void failFirstJobWithAFinalizerInItsOwnTransaction(QueueableChain chain) {
        chain.enqueueNextJobIfAny();
        chain.executeCurrentJob(new AsyncMock.MockQueueableContext());
        QueueableManager.get().setChain(new QueueableChain());
        chain.enqueueNextJobIfAnyFromFinalizer(rolledBack());
    }

    private static Integer scheduledChainStarts() {
        return [
            SELECT COUNT()
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'QueueableChainSchedulable%'
        ];
    }

    @SuppressWarnings('PMD.OperationWithLimitsInLoop')
    private static void useUpAllQueueableJobs() {
        while (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new IdleQueueable());
        }
    }

    private static String processedCountSeenBy(String tag) {
        return [SELECT Site FROM Account WHERE Name = :tag LIMIT 1].Site;
    }

    private static Id fakeAsyncApexJobId() {
        return AsyncApexJob.SObjectType.getDescribe().getKeyPrefix() + '0'.repeat(11) + '1AAA';
    }

    private static List<Account> createAccounts(Integer count) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            accounts.add(new Account(Name = 'Chunk ' + i));
        }
        insert accounts;
        return accounts;
    }

    private static List<Account> accountsWithOneFailingRecord() {
        List<Account> accounts = new List<Account>{
            new Account(Name = 'ok first'),
            new Account(Name = 'ok second'),
            new Account(Name = 'FAIL third'),
            new Account(Name = 'ok fourth'),
            new Account(Name = 'ok fifth'),
            new Account(Name = 'ok sixth')
        };
        insert accounts;
        return accounts;
    }

    private static void markProcessed(List<SObject> chunk, String marker) {
        List<Account> toUpdate = new List<Account>();
        for (SObject record : chunk) {
            toUpdate.add(new Account(Id = record.Id, Site = marker));
        }
        update toUpdate;
    }

    private static Map<String, QueueableJobSetting__mdt> payloadStorageOn() {
        return new Map<String, QueueableJobSetting__mdt>{
            QueueableManager.QUEUEABLE_JOB_SETTING_ALL => new QueueableJobSetting__mdt(
                QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                StoreJobPayload__c = 'Yes'
            )
        };
    }

    private static QueueableChain chainStoringPayloads() {
        QueueableChain chain = new QueueableChain();
        QueueableJobSettings.jobSettingByName = payloadStorageOn();
        return chain;
    }

    private static AsyncResult__c orphanResultFor(String missingClassName) {
        return new AsyncResult__c(
            ClassName__c = missingClassName,
            Status__c = QueueableManager.STATUS_FAILED,
            JobPayload__c = '{}',
            PayloadSize__c = 2,
            RequeueStatus__c = AsyncRequeue.STATUS_STORED
        );
    }

    private static AsyncResult__c storedResultFor(QueueableJob capturedJob) {
        AsyncResult__c stored = new AsyncResult__c(
            ClassName__c = capturedJob.className,
            CustomJobId__c = capturedJob.customJobId,
            Status__c = QueueableManager.STATUS_FAILED,
            JobPayload__c = capturedJob.requeuePayload,
            PayloadSize__c = capturedJob.requeuePayloadSize,
            RequeueStatus__c = AsyncRequeue.STATUS_STORED
        );
        insert stored;
        return stored;
    }

    private class DeepCloneFailJob extends QueueableJob {
        public override void work() {
        }
        public override QueueableJob cloneForDeepCopy() {
            throw new JSONException('forced deep clone failure');
        }
    }

    public class SelfReferencingJob extends QueueableJob {
        public SelfReferencingJob self;
        public override void work() {
        }
    }

    public class AbstractFieldHoldingJob extends QueueableJob {
        public Comparable held;
        public override void work() {
        }
    }

    public class AsyncLibTypeHoldingJob extends QueueableJob {
        public Async.Result heldResult;
        public Backoff heldBackoff;
        public Async.Dependency heldDependency;
        public override void work() {
        }
    }

    public class DeepCloneRetryJob extends QueueableJob implements Async.Retryable {
        public List<String> attempts = new List<String>();
        public override void work() {
            attempts.add('attempt' + retryAttempt);
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public void resetBeforeRetry(Integer attempt) {
        }
    }

    public class DeepCloneFailRetryJob extends QueueableJob implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
        public override QueueableJob cloneForDeepCopy() {
            throw new JSONException('forced deep clone failure');
        }
    }

    public class RecordingLogger implements Async.OnJobEnqueued, Async.OnJobSucceeded, Async.OnJobFailed, Async.OnRetryEnqueued {
        public void onJobEnqueued(Async.JobContext ctx) {
            AsyncTest.loggedEvents.add('enqueued:' + ctx.className + ':' + ctx.info.get('team'));
        }
        public void onJobSucceeded(Async.JobContext ctx) {
            AsyncTest.loggedEvents.add('succeeded:' + ctx.className);
        }
        public void onJobFailed(Async.FailureContext ctx) {
            AsyncTest.loggedEvents.add('failed:' + ctx.className + ':' + ctx.retryAttempt);
        }
        public void onRetryEnqueued(Async.FailureContext ctx) {
            AsyncTest.loggedEvents.add(
                'retry:' + ctx.retryAttempt + ':delay=' + ctx.nextAttemptDelayMinutes
            );
        }
    }

    public class UnconstructableLogger implements Async.OnJobFailed {
        public UnconstructableLogger() {
            throw new CustomException(LOGGER_CONSTRUCTOR_FAILURE);
        }

        public void onJobFailed(Async.FailureContext ctx) {
        }
    }

    public class FailureOnlyLogger implements Async.OnJobFailed {
        public void onJobFailed(Async.FailureContext ctx) {
            AsyncTest.loggedEvents.add('failed-only:' + ctx.className);
        }
    }

    public class BatchFailureLogger implements Async.OnJobFailed {
        public void onJobFailed(Async.FailureContext ctx) {
            AsyncTest.loggedBatchFailure = ctx;
        }
    }

    public class DmlBatchFailureLogger implements Async.OnJobFailed {
        public void onJobFailed(Async.FailureContext ctx) {
            insert new Account(Name = 'Logged failure');
        }
    }

    public class ThrowingBatchFailureLogger implements Async.OnJobFailed {
        public void onJobFailed(Async.FailureContext ctx) {
            throw new CustomException('logger exploded');
        }
    }

    public class FirstAccountOnlyLoader implements Async.BatchRecordLoader {
        public List<SObject> load(Set<Id> failedRecordIds) {
            return [
                SELECT Id, Name
                FROM Account
                WHERE Id IN :failedRecordIds
                ORDER BY Name
                LIMIT 1
            ];
        }
    }

    private class EmptyBuilderEnqueuingJob extends QueueableJob {
        public override void work() {
            AsyncTest.jobsReportedByEmptyEnqueueInsideJob = Async.queueable()
                .enqueue()
                .queueableChainState.jobs.size();
        }
    }

    public class ThrowingLogger implements Async.OnJobSucceeded {
        public void onJobSucceeded(Async.JobContext ctx) {
            throw new CustomException('logger exploded');
        }
    }

    private class SelfLoggingJob extends QueueableJob implements Async.OnJobSucceeded {
        public override void work() {
        }
        public void onJobSucceeded(Async.JobContext ctx) {
            AsyncTest.loggedEvents.add('self:' + ctx.className);
        }
    }

    private class SuccessfulQueueableTest extends QueueableJob {
        public override void work() {
            insert new Account(Name = Async.getQueueableJobContext()?.currentJob?.uniqueName);
        }
    }

    private class FailureQueueableTest extends QueueableJob.AllowsCallouts implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public override void work() {
            insert new Account(Name = Async.getQueueableJobContext()?.currentJob?.uniqueName);
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class SelfConfiguringRetryJob extends QueueableJob implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        private SelfConfiguringRetryJob() {
            this.maxRetries = 2;
            this.backoff = Async.Backoff.fixed(4);
            this.continueOnJobExecuteFail = true;
        }

        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class ChainStoppingJob extends QueueableJob {
        public override void work() {
            Async.queueable(new StopChainFinalizer()).attachFinalizer();
        }
    }

    private class MarkerJob extends QueueableJob implements Async.Retryable {
        public String tag;
        public Boolean shouldFail = false;
        public override void work() {
            insert new Account(Name = tag);
            if (shouldFail) {
                throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
            }
        }

        public void resetBeforeRetry(Integer attempt) {
        }
    }

    private class PlainChainingJob extends QueueableJob {
        public override void work() {
            Async.queueable(orderMarker('Y')).chain();
        }
    }

    private class OrderMarkerJob extends QueueableJob {
        public String tag;
        public override void work() {
            AsyncTest.runOrder.add(tag);
            AsyncTest.insertNextInChainFor(tag);
            if (tag == AsyncTest.sequenceSnapshotTag) {
                for (AsyncResult__c row : [
                    SELECT JobName__c, ChainSequence__c
                    FROM AsyncResult__c
                    WHERE Status__c = :QueueableManager.STATUS_ENQUEUED
                ]) {
                    AsyncTest.placeholderSequenceSeen.put(
                        row.JobName__c,
                        row.ChainSequence__c.intValue()
                    );
                }
            }
        }
    }

    private class OrderMarkerChunkJob extends ChunkJob implements Async.ChunkResettable {
        public override void work(List<SObject> page) {
            String tag = 'page' + getRun().currentPageNumber();
            AsyncTest.runOrder.add(tag);
            AsyncTest.insertNextInChainFor(tag);
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class ChunkInsertingJob extends QueueableJob {
        public override void work() {
            AsyncTest.runOrder.add('A');
            Async.chunk(new OrderMarkerChunkJob(), ChunkSource.of(AsyncTest.chunkSourceRecords))
                .chunkSize(2)
                .nextInChain()
                .enqueue();
        }
    }

    private class FinalizerAttachingJob extends QueueableJob {
        public override void work() {
            Async.queueable(new TaggingFinalizer()).attachFinalizer();
        }
    }

    private class TaggingFinalizer extends QueueableJob.Finalizer {
        public override void work() {
            AsyncTest.runOrder.add('finalizer');
        }
    }

    private class EveryLinkFormJob extends QueueableJob {
        public override void work() {
            Async.linkRecord(new Account(Id = fakeAccountId(1)));
            Async.linkRecords(new List<SObject>{ new Account(Id = fakeAccountId(2)) });
            Async.linkRecords(new List<Id>{ fakeAccountId(3) });
            Async.linkRecords(new Set<Id>{ fakeAccountId(4) });
            Async.linkExternalRecord('NetSuite', 'Customer', '4711');
            Async.linkExternalRecords(
                new List<Async.RecordLink>{ new Async.RecordLink('SAP', 'Order', '42') }
            );
        }
    }

    private class RecordLinkingJob extends QueueableJob {
        public Id toLink;
        public override void work() {
            Async.linkRecord(toLink);
            AsyncTest.dmlStatementsAfterLink = Limits.getDmlStatements();
        }
    }

    private class ContextCapturingJob extends QueueableJob implements Async.OnJobEnqueued {
        public override void work() {
        }

        public void onJobEnqueued(Async.JobContext ctx) {
            AsyncTest.capturedJobContext = ctx;
        }
    }

    private class StopChainFinalizer extends QueueableJob.Finalizer {
        public override void work() {
            Async.stopChain();
        }
    }

    private class FinalizerAttachingRetryJob extends QueueableJob implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public override void work() {
            insert new Account(Name = 'RETRY-PARENT');
            Async.queueable(new MarkerFinalizer()).attachFinalizer();
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class MarkerFinalizer extends QueueableJob.Finalizer {
        public override void work() {
            insert new Account(Name = 'RETRY-FINALIZER');
        }
    }

    private abstract class HookRecordingJob extends QueueableJob implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            insert new Account(
                Name = 'HOOK',
                Description = failureCtx.retryOutcome.name() +
                    '|' +
                    (String.isBlank(failureCtx.failure?.stackTrace) ? 'NO-TRACE' : 'HAS-TRACE') +
                    '|' +
                    failureCtx.retryAttempt +
                    '/' +
                    failureCtx.maxRetries
            );
        }
    }

    private class FailureHookJob extends HookRecordingJob {
        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class SucceedingHookJob extends HookRecordingJob {
        public override void work() {
            insert new Account(Name = 'SUCCEEDED');
        }
    }

    private class LongMessageJob extends QueueableJob implements Async.Retryable {
        public String message;

        public override void work() {
            throw new CustomException(message);
        }

        public void resetBeforeRetry(Integer attempt) {
        }
    }

    private class UnsavableResultJob extends QueueableJob {
        public override void work() {
            Async.queueable(markerJob('URGENT', false)).priority(1).chain();
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            failure.type = tooLongFor(AsyncResult__c.ExceptionType__c);
        }
    }

    private class ExplodingHookJob extends QueueableJob {
        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            throw new CustomException('hook exploded');
        }
    }

    private class ChainStoppingHookJob extends QueueableJob {
        public override void work() {
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            Async.stopChain();
        }
    }

    private class JobSkippingHookJob extends QueueableJob {
        public String customJobIdToSkip;

        public override void work() {
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            Async.skipJob(customJobIdToSkip);
        }
    }

    private class RecordLinkingHookJob extends QueueableJob {
        public override void work() {
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            Async.linkRecord(fakeAccountId(1));
            Async.linkExternalRecord('NetSuite', 'Customer', '4711');
        }
    }

    private class JobStartingHookJob extends QueueableJob {
        public override void work() {
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            Async.queueable(markerJob('STARTED-BY-HOOK', false)).enqueue();
        }
    }

    private class JobPlacingHookJob extends QueueableJob {
        public override void work() {
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            Async.queueable(markerJob('PLACED-BY-HOOK', false)).nextInChain().enqueue();
        }
    }

    private class HistoryReadingResetJob extends QueueableJob implements Async.Retryable {
        public String historySeenByReset;

        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public void resetBeforeRetry(Integer attempt) {
            historySeenByReset = retryHistory;
        }
    }

    private class FailingRetryResetJob extends QueueableJob implements Async.Retryable {
        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public void resetBeforeRetry(Integer attempt) {
            throw new CustomException('reset failed');
        }
    }

    private class IdleQueueable implements Queueable {
        public void execute(QueueableContext ctx) {
        }
    }

    private class FailingChunkResetJob extends ChunkJob implements Async.ChunkResettable {
        public void resetBeforeNextChunk(Integer pageNumber) {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public override void work(List<SObject> chunk) {
            Assert.areEqual(1, chunk.size());
        }
    }

    private class FailingChunkHookJob extends ChunkJob implements Async.ChunkResettable {
        public void resetBeforeNextChunk(Integer pageNumber) {
        }

        public override void work(List<SObject> chunk) {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public override void onFinalFailure(Async.FailureContext failureCtx) {
            insert new Account(Name = 'HOOK', Description = failureCtx.retryOutcome.name());
        }
    }

    private class JobChainingRetryJob extends QueueableJob implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public override void work() {
            insert new Account(Name = 'CHAIN-PARENT');
            Async.queueable(markerJob('CHAIN-FOLLOWUP', false)).chain();
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class ChainingFailureJob extends QueueableJob {
        public override void work() {
            Async.queueable(markerJob('ROLLED-BACK-FOLLOWUP', false)).chain();
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class FinalizerAndJobChainingFailureJob extends QueueableJob {
        public override void work() {
            Async.queueable(new MarkerFinalizer()).attachFinalizer();
            Async.queueable(markerJob('ROLLED-BACK-FOLLOWUP', false)).chain();
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class ChainStoppingFailureJob extends QueueableJob implements Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public override void work() {
            Async.stopChain();
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class JobSkippingFailureJob extends QueueableJob {
        public String targetCustomJobId;
        public override void work() {
            Async.skipJob(targetCustomJobId);
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class NonRetryableJob extends QueueableJob {
        public override void work() {
        }
        public override Boolean isRetryable(Exception ex) {
            return false;
        }
    }

    private class MessageVetoJob extends QueueableJob {
        public override void work() {
        }
        public override Boolean isRetryable(Exception ex) {
            return !ex.getMessage().containsIgnoreCase('permanent');
        }
    }

    private class ThrowingClassifierJob extends QueueableJob {
        public override void work() {
        }
        public override Boolean isRetryable(Exception ex) {
            throw new CustomException('classifier blew up');
        }
    }

    private class ResettableRetryJob extends QueueableJob implements Async.Retryable {
        public Boolean wasReset = false;
        public Integer resetAttempt;
        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
        public void resetBeforeRetry(Integer attempt) {
            this.wasReset = true;
            this.resetAttempt = attempt;
        }
    }

    private class UngatedRetryJob extends QueueableJob {
        public override void work() {
        }
    }

    public class RetryingChunkJob extends ChunkJob implements Async.Retryable, Async.ChunkResettable {
        public List<String> touched = new List<String>();

        public override void work(List<SObject> chunk) {
            String firstOfPage = (String) chunk[0].get('Name');
            AsyncTest.chunkPagesRun.add(firstOfPage + ':' + touched.size());
            touched.add('page');
            if (firstOfPage == 'P3' && AsyncTest.chunkPageFailures == 0) {
                AsyncTest.chunkPageFailures++;
                throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
            }
        }

        public void resetBeforeRetry(Integer attempt) {
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class GateTrippingParentJob extends QueueableJob {
        public override void work() {
            insert new Account(Name = 'GATE-PARENT-RAN');
            Async.queueable(new UngatedRetryJob()).retry(2).chain();
        }
    }

    public class UngatedChunkJob extends ChunkJob {
        public override void work(List<SObject> chunk) {
        }
    }

    private class OkCalloutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            return response;
        }
    }

    public class MarkerCalloutChunkJob extends ChunkJob implements Database.AllowsCallouts, Async.ChunkResettable {
        public override void work(List<SObject> chunk) {
            HttpRequest request = new HttpRequest();
            request.setEndpoint('https://example.com');
            request.setMethod('GET');
            AsyncTest.chunkCalloutStatus = new Http().send(request).getStatusCode();
            AsyncTest.chunkCalloutPages++;
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    public class StateCarryingRetryJob extends QueueableJob implements Async.Retryable {
        public List<String> seen = new List<String>();

        public override void work() {
            insert new Account(Name = 'RETRY-SIZE-' + seen.size());
            seen.add('attempt');
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public void resetBeforeRetry(Integer attempt) {
        }
    }

    public class StateCarryingChunkJob extends ChunkJob implements Async.ChunkResettable {
        public List<String> seen = new List<String>();
        public List<Integer> pagesReset = new List<Integer>();

        public override void work(List<SObject> chunk) {
            insert new Account(Name = 'CHUNK-SIZE-' + seen.size());
            seen.add('page');
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
            pagesReset.add(pageNumber);
        }
    }

    private class LegacyResetForRetryJob extends QueueableJob implements Async.Retryable {
        public Boolean legacyHookRan = false;
        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
        public override void resetForRetry() {
            this.legacyHookRan = true;
        }
        public void resetBeforeRetry(Integer attempt) {
        }
    }

    private class QueueableTestFinalizer extends QueueableJob.Finalizer {
        public override void work() {
            FinalizerContext finalizerCtx = Async.getQueueableJobContext()?.finalizerCtx;
            insert new Account(
                Name = Async.getQueueableJobContext()?.currentJob?.uniqueName,
                Description = finalizerCtx?.getResult() == ParentJobResult.SUCCESS
                    ? 'Success'
                    : finalizerCtx?.getException()?.getMessage()
            );
        }
    }

    private class FinalizerErrorQueueableTest extends QueueableJob {
        public override void work() {
            Async.queueable(new SuccessfulQueueableTest()).attachFinalizer();
        }
    }

    private class ChainedQueueableJob extends QueueableJob {
        private Integer chainDepthLimit = 1;
        private Integer currentChainDepth = 0;

        public ChainedQueueableJob(Integer chainDepthLimit) {
            this.chainDepthLimit = chainDepthLimit;
        }

        public override void work() {
            currentChainDepth++;
            insert new Account(Name = Async.getQueueableJobContext()?.currentJob?.uniqueName);
            if (currentChainDepth < chainDepthLimit) {
                Async.queueable(this).enqueue();
            }
        }
    }

    public class QueueableJobTest1 extends QueueableJob implements Async.Retryable {
        public QueueableJobTest2 complexMember = new QueueableJobTest2();
        public override void work() {
        }

        public void resetBeforeRetry(Integer attempt) {
        }
    }

    private class QueueableJobTest2 extends QueueableJob {
        public String primitiveMember = PRIMITIVE_VALUE_INITIAL;
        public override void work() {
        }
    }

    private class QueueableJobTest3 extends QueueableJob {
        public override void work() {
        }
    }

    private class QueueableJobTest4 extends QueueableJob {
        public override void work() {
        }
    }

    private class QueueableJobTest5 extends QueueableJob {
        public override void work() {
        }
    }

    private class QueueableJobTest6 extends QueueableJob {
        public override void work() {
        }
    }

    private class QueueableJobTest7 extends QueueableJob {
        public override void work() {
        }
    }

    private class QueueableJobTest8 extends QueueableJob {
        public override void work() {
        }
    }

    private class SchedulableTest implements Schedulable {
        public void execute(SchedulableContext ctx) {
        }
    }

    private class CustomException extends Exception {
    }

    public class ParentJobWithFinalizer extends QueueableJob {
        private String mockId;

        public ParentJobWithFinalizer(String mockId) {
            this.mockId = mockId;
        }

        public override void work() {
            Async.queueable(new ErrorHandlerFinalizer()).mockId(mockId).attachFinalizer();
        }
    }

    public class ErrorHandlerFinalizer extends QueueableJob.Finalizer {
        public override void work() {
            FinalizerContext ctx = this.finalizerCtx;
            if (ctx?.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
                insert new Account(
                    Name = 'Error Log',
                    Description = ctx.getException()?.getMessage()
                );
            }
        }
    }

    public class AccountCreatorJob extends QueueableJob {
        private String accountName;

        public AccountCreatorJob(String accountName) {
            this.accountName = accountName;
        }

        public override void work() {
            Id jobId = this.queueableCtx?.getJobId();
            insert new Account(Name = accountName, Description = 'Job: ' + jobId);
        }
    }

    private class MarkingChunkJob extends ChunkJob implements Async.ChunkResettable, Async.Retryable {
        public void resetBeforeRetry(Integer attempt) {
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }

        public override void work(List<SObject> chunk) {
            markProcessed(chunk, CHUNK_PROCESSED);
        }
    }

    private class LabelingChunkJob extends ChunkJob implements Async.ChunkResettable {
        private String label;

        public LabelingChunkJob(String label) {
            this.label = label;
        }

        public override void work(List<SObject> chunk) {
            markProcessed(chunk, label);
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class FailMarkedChunkJob extends ChunkJob implements Async.ChunkResettable {
        public void resetBeforeNextChunk(Integer pageNumber) {
        }

        public override void work(List<SObject> chunk) {
            for (SObject record : chunk) {
                Account account = (Account) record;
                if (account.Name != null && account.Name.contains('FAIL')) {
                    throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
                }
            }
            markProcessed(chunk, CHUNK_PROCESSED);
        }
    }

    private class TotallingChunkJob extends ChunkJob implements Async.ChunkResettable {
        public Integer processedSoFar = 0;

        public override void work(List<SObject> chunk) {
            processedSoFar += chunk.size();
            markProcessed(chunk, CHUNK_PROCESSED);
            insert new Account(Name = 'RUNNING_TOTAL', Site = String.valueOf(processedSoFar));
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class CountingChunkJob extends ChunkJob implements Async.ChunkResettable {
        public Integer seenSoFar = 0;

        public override void work(List<SObject> chunk) {
            seenSoFar += chunk.size();
            insert new Account(Name = 'SYNTHETIC_TOTAL', Site = String.valueOf(seenSoFar));
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class FinalizerAttachingChunkJob extends ChunkJob implements Async.ChunkResettable {
        private String finalizerMockId;

        public FinalizerAttachingChunkJob(String finalizerMockId) {
            this.finalizerMockId = finalizerMockId;
        }

        public override void work(List<SObject> chunk) {
            Async.queueable(new ErrorHandlerFinalizer()).mockId(finalizerMockId).attachFinalizer();
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class ContextReadingChunkJob extends ChunkJob implements Async.ChunkResettable {
        public void resetBeforeNextChunk(Integer pageNumber) {
        }

        public override void work(List<SObject> chunk) {
            insert new Account(
                Name = 'MOCKED_CONTEXT',
                Site = String.valueOf(this.queueableCtx?.getJobId())
            );
        }
    }

    private class ExplodingChunkSource extends ChunkSource {
        public override Integer getNumRecords() {
            return 4;
        }

        public override List<SObject> fetch(Integer position, Integer count) {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }
    }

    private class SyntheticChunkSource extends ChunkSource {
        private Integer total;

        public SyntheticChunkSource(Integer total) {
            this.total = total;
        }

        public override Integer getNumRecords() {
            return total;
        }

        public override List<SObject> fetch(Integer position, Integer count) {
            List<Account> page = new List<Account>();
            for (Integer i = position; i < Math.min(position + count, total); i++) {
                page.add(new Account(Name = 'Synthetic ' + i));
            }
            return page;
        }
    }

    private class ChainStoppingChunkJob extends ChunkJob implements Async.ChunkResettable {
        public void resetBeforeNextChunk(Integer pageNumber) {
        }

        public override void work(List<SObject> chunk) {
            markProcessed(chunk, CHUNK_PROCESSED);
            Async.stopChain();
        }
    }

    private class PreemptingChunkJob extends ChunkJob implements Async.ChunkResettable {
        public Integer preemptPriority;

        public override void work(List<SObject> chunk) {
            markProcessed(chunk, CHUNK_PROCESSED);
            if (getRun().position == 0) {
                Async.queueable(new ProcessedCountMarkerJob('PREEMPT'))
                    .priority(preemptPriority)
                    .chain();
            }
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
        }
    }

    private class ProcessedCountMarkerJob extends QueueableJob {
        private String tag;

        public ProcessedCountMarkerJob(String tag) {
            this.tag = tag;
        }

        public override void work() {
            insert new Account(
                Name = tag,
                Site = String.valueOf([SELECT COUNT() FROM Account WHERE Site = :CHUNK_PROCESSED])
            );
        }
    }

    // Type.forName cannot reach a private inner class, and requeue rebuilds jobs by name.
    public class RequeueableJob extends QueueableJob {
        public String tag;

        public RequeueableJob() {
        }

        public RequeueableJob(String tag) {
            this.tag = tag;
        }

        public override void work() {
            insert new Account(Name = tag);
        }
    }

    public class FailingRequeueableJob extends QueueableJob implements Async.Retryable {
        public override void work() {
            throw new CustomException(AsyncTest.CUSTOM_ERROR_MESSAGE);
        }

        public void resetBeforeRetry(Integer attempt) {
        }
    }

    public class BulkyRequeueableJob extends QueueableJob {
        public List<String> payloadParts = new List<String>();

        public override void work() {
        }
    }

    public class NullReturningJobSerializer implements Async.JobSerializer {
        public String serialize(QueueableJob job) {
            return null;
        }

        public QueueableJob deserialize(String className, String payload) {
            return null;
        }
    }

    public class RecordingJobSerializer implements Async.JobSerializer {
        public String serialize(QueueableJob job) {
            AsyncTest.loggedEvents.add('serialize:' + job.className);
            return JSON.serialize(job);
        }

        public QueueableJob deserialize(String className, String payload) {
            AsyncTest.loggedEvents.add('deserialize:' + className);
            return (QueueableJob) JSON.deserialize(payload, Type.forName(className));
        }
    }
}
