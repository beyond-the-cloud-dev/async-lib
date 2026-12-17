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
    @IsTest
    private static void shouldDescribeTheVersionActionsAndObjectNames() {
        Map<String, Object> description = (Map<String, Object>) JSON.deserializeUntyped(
            (String) callable().call('describe', null)
        );

        Assert.isTrue(Pattern.matches('\\d+\\.\\d+\\.\\d+', (String) description.get('version')));
        Assert.areEqual(new List<Object>{ 'describe', 'requeue' }, description.get('actions'));
        String prefix = AsyncResult__c.SObjectType.getDescribe()
            .getName()
            .removeEnd('AsyncResult__c');
        Assert.areEqual(prefix.removeEnd('__'), description.get('namespace'));
        Map<String, Object> objects = (Map<String, Object>) description.get('objects');
        Assert.areEqual(prefix + 'AsyncResult__c', objects.get('AsyncResult__c'));
        Assert.areEqual(prefix + 'AsyncResultLink__c', objects.get('AsyncResultLink__c'));
        Assert.areEqual(
            prefix + 'QueueableJobSetting__mdt',
            objects.get('QueueableJobSetting__mdt')
        );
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
                new List<String>{ 'abortEverything', 'describe, requeue' }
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

    private static Callable callable() {
        return (Callable) Type.forName('AsyncCallable').newInstance();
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
