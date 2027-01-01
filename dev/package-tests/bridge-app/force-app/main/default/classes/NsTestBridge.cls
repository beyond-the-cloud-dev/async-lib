/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
@IsTest
public class NsTestBridge {
    private static Integer pagesCalledOut = 0;

    private class OkCalloutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            return response;
        }
    }

    public class InnerJob extends btcdev.QueueableJob {
        public List<String> items = new List<String>();

        public override void work() {
            insert new Account(Name = 'NS-BRIDGE-INNER');
        }
    }

    public class InnerFinalizer extends btcdev.QueueableJob.Finalizer {
        public String label = 'default';

        public override void work() {
            insert new Account(Name = 'NS-BRIDGE-FINALIZER');
        }
    }

    public class RestoringChunkJob extends btcdev.ChunkJob {
        public List<String> seen = new List<String>();

        public override void work(List<SObject> page) {
            insert new Account(Name = 'NS-BRIDGE-CHUNK-' + seen.size());
            seen.add('page');
        }
    }

    public class CalloutChunkJob extends btcdev.ChunkJob implements Database.AllowsCallouts {
        public override void work(List<SObject> page) {
            HttpRequest request = new HttpRequest();
            request.setEndpoint('https://example.com');
            request.setMethod('GET');
            new Http().send(request);
            NsTestBridge.pagesCalledOut++;
        }
    }

    public class ReplayableJob extends btcdev.QueueableJob {
        public String tag;

        public override void work() {
            insert new Account(Name = 'NS-BRIDGE-REPLAY', Description = tag);
            throw new IllegalArgumentException('ns bridge requeue failure');
        }
    }

    public class LoggedJob extends btcdev.QueueableJob {
        public override void work() {
            insert new Account(Name = 'NS-BRIDGE-LOGGED-WORK');
        }
    }

    public class SelfCopyingJob extends btcdev.QueueableJob {
        public Boolean madeByItsOwnCopyLogic = false;

        public override void work() {
            insert new Account(Name = 'NS-BRIDGE-SELF-COPY');
        }

        public override btcdev.QueueableJob cloneForDeepCopy() {
            SelfCopyingJob copy = new SelfCopyingJob();
            copy.madeByItsOwnCopyLogic = true;
            return copy;
        }
    }

    private static Integer countOf(String name) {
        return [SELECT COUNT() FROM Account WHERE Name = :name];
    }

    private static List<Account> inMemoryRecords(Integer howMany) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < howMany; i++) {
            accounts.add(new Account(Name = 'NS-BRIDGE-SOURCE-' + i));
        }
        return accounts;
    }

    @IsTest
    static void shouldDeepCloneAPublicJobWithNoBaseClass() {
        NsBridgeTopLevelJob job = new NsBridgeTopLevelJob();
        job.deepClone = true;
        job.seen.add('before');

        NsBridgeTopLevelJob copy = (NsBridgeTopLevelJob) job.cloneJob();
        job.seen.add('after');

        System.assertEquals(new List<String>{ 'before' }, copy.seen);
    }

    @IsTest
    static void shouldRestoreTheEnqueuedStateOnRetryForAPublicJobWithNoBaseClass() {
        Test.startTest();
        btcdev.Async.queueable(new NsBridgeTopLevelJob())
            .restoreStateOnRetry()
            .continueOnJobExecuteFail()
            .retry(2)
            .enqueue();
        Test.stopTest();

        System.assertEquals(
            3,
            countOf('NS-BRIDGE-TOP-LEVEL-0'),
            'Every attempt must replay from the copy taken when the job was enqueued'
        );
    }

    @IsTest
    static void shouldDeepCloneAJobThatIsAnInnerClass() {
        InnerJob job = new InnerJob();
        job.deepClone = true;
        job.items.add('before');

        InnerJob copy = (InnerJob) job.cloneJob();
        job.items.add('after');

        System.assertEquals(new List<String>{ 'before' }, copy.items);
    }

    @IsTest
    static void shouldDeepCloneAFinalizerWithNoBaseClass() {
        InnerFinalizer finalizer = new InnerFinalizer();
        finalizer.deepClone = true;
        finalizer.label = 'CHANGED';

        btcdev.QueueableJob copy = finalizer.cloneJob();

        System.assert(
            copy instanceof btcdev.QueueableJob.Finalizer,
            'A copied finalizer must stay recognisable to the framework'
        );
        System.assertEquals('CHANGED', ((InnerFinalizer) copy).label);
    }

    @IsTest
    static void shouldRestoreTheEnqueuedStateOnEveryChunkPageWithNoBaseClass() {
        Test.startTest();
        btcdev.Async.chunk(new RestoringChunkJob(), btcdev.ChunkSource.of(inMemoryRecords(6)))
            .chunkSize(2)
            .restoreStateOnNextChunk()
            .enqueue();
        Test.stopTest();

        System.assertEquals(
            3,
            countOf('NS-BRIDGE-CHUNK-0'),
            'Every page must start from the enqueued state'
        );
    }

    @IsTest
    static void shouldStillCallOutAfterTheCopy() {
        Test.setMock(HttpCalloutMock.class, new OkCalloutMock());

        Test.startTest();
        btcdev.Async.chunk(new CalloutChunkJob(), btcdev.ChunkSource.of(inMemoryRecords(4)))
            .chunkSize(2)
            .restoreStateOnNextChunk()
            .enqueue();
        Test.stopTest();

        System.assertEquals(
            2,
            pagesCalledOut,
            'The copy taken for the next page must still be allowed to call out'
        );
    }

    @IsTest
    static void shouldRequeueAJobWithNoSerializerRegistered() {
        btcdev.AsyncMock.jobSettings(
            new List<btcdev__QueueableJobSetting__mdt>{
                new btcdev__QueueableJobSetting__mdt(
                    btcdev__QueueableJobName__c = 'All',
                    btcdev__StoreJobPayload__c = 'Yes'
                )
            }
        );
        ReplayableJob job = new ReplayableJob();
        job.tag = 'NS-BRIDGE-FIRST-RUN';
        Test.startTest();
        btcdev.Async.queueable(job).continueOnJobExecuteFail().enqueue();
        Test.stopTest();
        btcdev__AsyncResult__c stored = [
            SELECT Id, btcdev__RequeueStatus__c, btcdev__JobPayload__c
            FROM btcdev__AsyncResult__c
            LIMIT 1
        ];
        System.assertEquals('Stored', stored.btcdev__RequeueStatus__c);
        System.assert(
            stored.btcdev__JobPayload__c.contains('NS-BRIDGE-FIRST-RUN'),
            stored.btcdev__JobPayload__c
        );

        btcdev.Async.RequeueSummary summary = btcdev.Async.requeue(stored.Id);

        System.assertEquals(new List<Id>{ stored.Id }, summary.requeued);
        System.assert(summary.skipReasonByResultId.isEmpty(), '' + summary.skipReasonByResultId);
    }

    @IsTest
    static void shouldNameAStoredClassThatNoLongerExists() {
        String deletedClassName = 'NsBridgeJobThatWasDeleted';
        btcdev__AsyncResult__c orphan = new btcdev__AsyncResult__c(
            btcdev__ClassName__c = deletedClassName,
            btcdev__Status__c = 'FAILED',
            btcdev__JobPayload__c = '{}',
            btcdev__PayloadSize__c = 2,
            btcdev__RequeueStatus__c = 'Stored'
        );
        insert orphan;

        btcdev.Async.RequeueSummary summary = btcdev.Async.requeue(orphan.Id);

        String skipReason = summary.skipReasonByResultId.get(orphan.Id);
        System.assert(skipReason.contains(deletedClassName), skipReason);
    }

    @IsTest
    static void shouldReachAPublicLoggerNamedInSettings() {
        btcdev.AsyncMock.jobSettings(
            new List<btcdev__QueueableJobSetting__mdt>{
                new btcdev__QueueableJobSetting__mdt(
                    btcdev__QueueableJobName__c = 'All',
                    btcdev__LoggerClass__c = 'NsBridgePublicLogger'
                )
            }
        );

        Test.startTest();
        btcdev.Async.queueable(new LoggedJob()).enqueue();
        Test.stopTest();

        System.assertEquals(1, countOf('NS-BRIDGE-LOG-ENQUEUED'));
        System.assertEquals(1, countOf('NS-BRIDGE-LOG-SUCCEEDED'));
    }

    @IsTest
    static void shouldSayThatALoggerNameWithATypoCouldNotBeResolved() {
        btcdev.AsyncMock.jobSettings(
            new List<btcdev__QueueableJobSetting__mdt>{
                new btcdev__QueueableJobSetting__mdt(
                    btcdev__QueueableJobName__c = 'All',
                    btcdev__CreateResult__c = true,
                    btcdev__LoggerClass__c = 'NsBridgePublicLoger'
                )
            }
        );

        Test.startTest();
        btcdev.Async.queueable(new LoggedJob()).enqueue();
        Test.stopTest();

        System.assertEquals(1, countOf('NS-BRIDGE-LOGGED-WORK'), 'The job must still run');
        String warning = [SELECT btcdev__RetryHistory__c FROM btcdev__AsyncResult__c LIMIT 1]
        .btcdev__RetryHistory__c;
        System.assert(warning.contains('could not be resolved'), warning);
    }

    @IsTest
    static void shouldKeepTheCopyLogicOfAJobThatOverridesIt() {
        SelfCopyingJob job = new SelfCopyingJob();
        job.deepClone = true;

        SelfCopyingJob copy = (SelfCopyingJob) job.cloneJob();

        System.assert(copy.madeByItsOwnCopyLogic);
    }
}
