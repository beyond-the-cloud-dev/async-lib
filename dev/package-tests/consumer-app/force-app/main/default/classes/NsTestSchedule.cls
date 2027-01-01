/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
@IsTest
public class NsTestSchedule {
    public class NightlyJob extends btcdev.QueueableJob {
        public override void work() {
            System.assertNotEquals(null, customJobId);
        }
    }

    public class NightlyPages extends btcdev.ChunkJob implements btcdev.Async.ChunkResettable {
        public override void work(List<SObject> chunk) {
            System.assertEquals(false, chunk.isEmpty());
        }

        public void resetBeforeNextChunk(Integer pageNumber) {
            System.assertNotEquals(null, pageNumber);
        }
    }

    public class NightlySchedulable implements Schedulable {
        public void execute(SchedulableContext ctx) {
            System.assertNotEquals(null, ctx);
        }
    }

    @IsTest
    static void shouldRegisterWhatEachScheduleRunsAndAllowSetupDmlAfterIt() {
        btcdev.AsyncMock.jobSettings(
            new List<btcdev__QueueableJobSetting__mdt>{
                new btcdev__QueueableJobSetting__mdt(
                    btcdev__QueueableJobName__c = 'All',
                    btcdev__TrackSchedules__c = 'Yes'
                )
            }
        );
        btcdev.Async.queueable(new NightlyJob())
            .asSchedulable()
            .name('ns-queueable')
            .cronExpression(new btcdev.CronBuilder().everyDay(3, 0))
            .schedule();
        btcdev.Async.chunk(new NightlyPages(), btcdev.ChunkSource.query('SELECT Id FROM Account'))
            .chunkSize(100)
            .asSchedulable()
            .name('ns-chunk')
            .cronExpression(new btcdev.CronBuilder().everyDay(3, 0))
            .schedule();
        btcdev.Async.batchable(new btcdev.AsyncResultCleanupBatch().failedOlderThanDays(30))
            .scopeSize(50)
            .asSchedulable()
            .name('ns-batch')
            .cronExpression(new btcdev.CronBuilder().everyDay(3, 0))
            .schedule();
        btcdev.Async.schedulable(new NightlySchedulable())
            .name('ns-schedulable')
            .cronExpression(new btcdev.CronBuilder().everyDay(3, 0))
            .schedule();
        Group setupRecord = new Group(Name = 'ns-schedule');
        insert setupRecord;
        insert new GroupMember(GroupId = setupRecord.Id, UserOrGroupId = UserInfo.getUserId());
        Test.getEventBus().deliver();

        Map<String, String> classNameByType = new Map<String, String>();
        Map<String, Decimal> scopeSizeByType = new Map<String, Decimal>();
        for (btcdev__AsyncSchedule__c row : [
            SELECT
                btcdev__JobType__c,
                btcdev__ClassName__c,
                btcdev__ScopeSize__c,
                btcdev__LastRunId__c
            FROM btcdev__AsyncSchedule__c
        ]) {
            classNameByType.put(row.btcdev__JobType__c, row.btcdev__ClassName__c);
            scopeSizeByType.put(row.btcdev__JobType__c, row.btcdev__ScopeSize__c);
            System.assertEquals(null, row.btcdev__LastRunId__c);
        }
        System.assertEquals(
            new Map<String, String>{
                'QUEUEABLE' => NightlyJob.class.getName(),
                'CHUNK' => NightlyPages.class.getName(),
                'BATCHABLE' => 'btcdev.AsyncResultCleanupBatch',
                'SCHEDULABLE' => NightlySchedulable.class.getName()
            },
            classNameByType
        );
        System.assertEquals(
            new Map<String, Decimal>{
                'QUEUEABLE' => null,
                'CHUNK' => 100,
                'BATCHABLE' => 50,
                'SCHEDULABLE' => null
            },
            scopeSizeByType
        );
    }

    @IsTest
    static void shouldPreviewACleanup() {
        btcdev.AsyncResultCleanupBatch.Preview preview = new btcdev.AsyncResultCleanupBatch()
            .failedOlderThanDays(30)
            .preview();

        System.assertEquals(0, preview.failed);
        System.assertEquals(0, preview.others);
        System.assertEquals(0, preview.orphanSchedules);
    }
}
