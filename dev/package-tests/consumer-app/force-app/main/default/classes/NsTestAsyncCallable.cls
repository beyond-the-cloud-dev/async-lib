/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
@IsTest
public class NsTestAsyncCallable {
    public class NsCallableException extends Exception {
    }

    public class FailingJob extends btcdev.QueueableJob {
        public override void work() {
            throw new NsCallableException('ns callable failure');
        }
    }

    @IsTest
    static void shouldDescribeItselfWithTheNamespaceAndObjectNames() {
        Map<String, Object> description = (Map<String, Object>) JSON.deserializeUntyped(
            (String) asyncCallable().call('describe', null)
        );

        System.assertEquals('btcdev', description.get('namespace'));
        System.assert(((List<Object>) description.get('actions')).contains('requeue'));
        Map<String, Object> objects = (Map<String, Object>) description.get('objects');
        System.assertEquals('btcdev__AsyncResult__c', objects.get('AsyncResult__c'));
        System.assertEquals('btcdev__AsyncResultLink__c', objects.get('AsyncResultLink__c'));
        System.assertEquals('btcdev__AsyncSchedule__c', objects.get('AsyncSchedule__c'));
        System.assertEquals(
            new Map<String, Object>{
                'btcdev.QueueableSchedulable' => 'QUEUEABLE',
                'btcdev.ChunkSchedulable' => 'CHUNK',
                'btcdev.BatchableSchedulable' => 'BATCHABLE',
                'btcdev.QueueableChainSchedulable' => 'CHAIN_START'
            },
            (Map<String, Object>) description.get('schedulerClasses')
        );
    }

    @IsTest
    static void shouldPreviewAndRunACleanupWithoutACompileReference() {
        insertOldResult('FAILED');
        insertOldResult('COMPLETED');
        Map<String, Object> retention = new Map<String, Object>{
            'failedOlderThanDays' => 30,
            'othersOlderThanDays' => 30
        };

        Map<String, Object> preview = (Map<String, Object>) JSON.deserializeUntyped(
            (String) asyncCallable().call('cleanupPreview', retention)
        );
        Test.startTest();
        Map<String, Object> started = (Map<String, Object>) JSON.deserializeUntyped(
            (String) asyncCallable().call('cleanup', retention)
        );
        Test.stopTest();

        System.assertEquals(
            new Map<String, Object>{ 'failed' => 1, 'others' => 1, 'orphanSchedules' => 0 },
            preview
        );
        System.assertNotEquals(null, started.get('batchJobId'));
        System.assertEquals(0, [SELECT COUNT() FROM btcdev__AsyncResult__c]);
    }

    @IsTest
    static void shouldScheduleACleanupAndRefuseASecondOneUnderTheSameName() {
        Map<String, Object> nightly = new Map<String, Object>{
            'failedOlderThanDays' => 90,
            'othersOlderThanDays' => 30,
            'cronExpression' => '0 0 2 * * ?',
            'name' => 'NsTestAsyncCallable cleanup'
        };

        Map<String, Object> scheduled = (Map<String, Object>) JSON.deserializeUntyped(
            (String) asyncCallable().call('scheduleCleanup', nightly)
        );
        Boolean refused = false;
        try {
            asyncCallable().call('scheduleCleanup', nightly);
        } catch (AsyncException alreadyScheduled) {
            refused = alreadyScheduled.getMessage().contains('already scheduled');
        }

        System.assertEquals(
            'NsTestAsyncCallable cleanup',
            [
                SELECT CronJobDetail.Name
                FROM CronTrigger
                WHERE Id = :(Id) scheduled.get('cronTriggerId')
            ]
            .CronJobDetail.Name
        );
        System.assert(refused, 'The second schedule under the same name is refused.');
        System.assertEquals(
            1,
            [
                SELECT COUNT()
                FROM CronTrigger
                WHERE CronJobDetail.Name = 'NsTestAsyncCallable cleanup'
            ]
        );
    }

    @IsTest
    static void shouldRejectACleanupWithoutRetention() {
        for (String action : new List<String>{ 'cleanup', 'cleanupPreview' }) {
            Boolean thrown = false;
            try {
                asyncCallable().call(action, new Map<String, Object>());
            } catch (IllegalArgumentException ex) {
                thrown = ex.getMessage().contains('retention');
            }
            System.assert(thrown, action);
        }
    }

    @IsTest
    static void shouldReportTheOrgWideSwitches() {
        btcdev.AsyncMock.jobSettings(
            new List<btcdev__QueueableJobSetting__mdt>{
                new btcdev__QueueableJobSetting__mdt(
                    btcdev__QueueableJobName__c = 'All',
                    btcdev__TrackSchedules__c = 'Yes',
                    btcdev__CreateResult__c = true
                )
            }
        );

        Map<String, Object> settings = (Map<String, Object>) JSON.deserializeUntyped(
            (String) asyncCallable().call('settings', null)
        );

        System.assertEquals(true, settings.get('trackSchedules'));
        System.assertEquals(true, settings.get('createResult'));
        System.assertEquals(false, settings.get('trackJobProgress'));
        System.assertEquals(true, settings.get('orgWideRecordExists'));
    }

    @IsTest
    static void shouldRequeueWithoutACompileReferenceToTheNamespace() {
        btcdev.AsyncMock.jobSettings(
            new List<btcdev__QueueableJobSetting__mdt>{
                new btcdev__QueueableJobSetting__mdt(
                    btcdev__QueueableJobName__c = 'All',
                    btcdev__CreateResult__c = true,
                    btcdev__StoreJobPayload__c = 'Yes',
                    btcdev__JobSerializerClass__c = 'NsJobSerializer'
                )
            }
        );
        Test.startTest();
        btcdev.Async.queueable(new FailingJob()).continueOnJobExecuteFail().enqueue();
        Test.stopTest();
        Id stored = [
            SELECT Id
            FROM btcdev__AsyncResult__c
            WHERE btcdev__RequeueStatus__c = 'Stored'
        ]
        .Id;

        Map<String, Object> outcome = (Map<String, Object>) JSON.deserializeUntyped(
            (String) asyncCallable()
                .call(
                    'requeue',
                    new Map<String, Object>{ 'resultIds' => new List<String>{ stored } }
                )
        );

        System.assertEquals(new List<Object>{ String.valueOf(stored) }, outcome.get('requeued'));
        System.assertNotEquals(null, outcome.get('chainId'));
    }

    @IsTest
    static void shouldThrowForAnUnknownAction() {
        Boolean thrown = false;
        try {
            asyncCallable().call('notAnAction', null);
        } catch (IllegalArgumentException ex) {
            thrown = ex.getMessage()
                .contains('cleanup, cleanupPreview, describe, requeue, scheduleCleanup, settings');
        }
        System.assert(thrown, 'The message lists the supported actions.');
    }

    private static void insertOldResult(String status) {
        btcdev__AsyncResult__c result = new btcdev__AsyncResult__c(btcdev__Status__c = status);
        insert result;
        Test.setCreatedDate(result.Id, System.now().addDays(-31));
    }

    private static Callable asyncCallable() {
        return (Callable) Type.forName('btcdev', 'AsyncCallable').newInstance();
    }
}
