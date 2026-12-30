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
private class AsyncLibEventTest {
    private static final String FAILING_EVENT_TYPE = 'TEST_FAILING_HANDLER';
    private static final String HANDLER_FAILURE = 'handler failed';
    private static final String CRON_TRIGGER_PREFIX = CronTrigger.SObjectType.getDescribe()
        .getKeyPrefix();

    static {
        ignoreTheSettingsOfThisOrg();
    }

    private static void ignoreTheSettingsOfThisOrg() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());
    }

    @IsTest
    private static void shouldNotPublishARowItCanSaveDirectly() {
        Boolean isSafe = AsyncLibEventPublisher.saveOrPublish(
            AsyncScheduleRegistry.EVENT_SCHEDULE_RAN,
            scheduleRow(1)
        );

        Assert.isTrue(isSafe);
        Assert.areEqual(0, Limits.getPublishImmediateDML());
        Assert.areEqual(1, scheduleRowCount());
    }

    @IsTest
    private static void shouldPublishARowItCannotSaveDirectly() {
        FailingHandler handler = new FailingHandler();
        AsyncLibEventSubscriber.HANDLER_BY_EVENT_TYPE.put(FAILING_EVENT_TYPE, handler);

        Boolean isSafe = AsyncLibEventPublisher.saveOrPublish(FAILING_EVENT_TYPE, new Account());

        Assert.isTrue(isSafe);
        Assert.areEqual(1, handler.attempts);
        Assert.areEqual(1, Limits.getPublishImmediateDML());
    }

    @IsTest
    private static void shouldSayWhenSalesforceRefusesAnEventAtOnce() {
        Boolean isAccepted = AsyncLibEventPublisher.publish(
            FAILING_EVENT_TYPE,
            new List<Object>{ 'x'.repeat(131073) }
        );

        Assert.isFalse(
            isAccepted,
            'A payload longer than its field is refused without a callback.'
        );
    }

    @IsTest
    private static void shouldSplitALargeWriteIntoEventsOfOnePublish() {
        AsyncLibEventSubscriber.maxEventsPerRun = 1;

        AsyncLibEventPublisher.publish(
            AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED,
            scheduleRows(AsyncLibEventPublisher.MAX_ITEMS_PER_EVENT + 1)
        );

        Assert.areEqual(1, Limits.getPublishImmediateDML());
        Test.getEventBus().deliver();
        Assert.areEqual(AsyncLibEventPublisher.MAX_ITEMS_PER_EVENT, scheduleRowCount());
        Test.getEventBus().deliver();
        Assert.areEqual(AsyncLibEventPublisher.MAX_ITEMS_PER_EVENT + 1, scheduleRowCount());
    }

    @IsTest
    private static void shouldLeaveTheRestOfALargeBatchForTheNextRun() {
        AsyncLibEventSubscriber.maxEventsPerRun = 2;
        for (Integer i = 0; i < 3; i++) {
            publishScheduleRows(new List<AsyncSchedule__c>{ scheduleRow(i) });
        }

        Test.getEventBus().deliver();
        Assert.areEqual(2, scheduleRowCount());
        Test.getEventBus().deliver();
        Assert.areEqual(3, scheduleRowCount());
    }

    @IsTest
    private static void shouldRecordAnEventTypeItCannotHandle() {
        EventBus.publish(new AsyncLibEvent__e(Type__c = 'NO_SUCH_TYPE', Payload__c = '[]'));

        Test.getEventBus().deliver();

        AsyncResult__c failure = onlyFrameworkFailure();
        Assert.areEqual(AsyncLibEventSubscriber.class.getName(), failure.ClassName__c);
        Assert.areEqual(
            String.format(
                QueueableManager.ERROR_MESSAGE_UNKNOWN_EVENT_TYPE,
                new List<String>{ 'NO_SUCH_TYPE' }
            ),
            failure.ExceptionMessage__c
        );
    }

    @IsTest
    private static void shouldRecordAFailingHandlerAndStillRunTheOthers() {
        AsyncLibEventSubscriber.HANDLER_BY_EVENT_TYPE.put(FAILING_EVENT_TYPE, new FailingHandler());
        AsyncLibEventPublisher.publish(FAILING_EVENT_TYPE, new List<Object>{ 'anything' });
        publishScheduleRows(new List<AsyncSchedule__c>{ scheduleRow(1) });

        Test.getEventBus().deliver();

        Assert.areEqual(1, scheduleRowCount());
        Assert.areEqual(
            FAILING_EVENT_TYPE + ': System.IllegalArgumentException: ' + HANDLER_FAILURE,
            onlyFrameworkFailure().ExceptionMessage__c
        );
    }

    @IsTest
    private static void shouldRecordAnUnreadablePayloadAndStillWriteTheOthers() {
        EventBus.publish(
            new List<AsyncLibEvent__e>{
                new AsyncLibEvent__e(
                    Type__c = AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED,
                    Payload__c = '{not json'
                ),
                new AsyncLibEvent__e(
                    Type__c = AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED,
                    Payload__c = JSON.serialize(new List<AsyncSchedule__c>{ scheduleRow(1) })
                )
            }
        );

        Test.getEventBus().deliver();

        Assert.areEqual(1, scheduleRowCount());
        Assert.isTrue(
            onlyFrameworkFailure()
                .ExceptionMessage__c.startsWith(AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED)
        );
    }

    @IsTest
    private static void shouldRecordRowsThatCouldNotBeWrittenAndStillWriteTheOthers() {
        AsyncSchedule__c tooLong = new AsyncSchedule__c(CronTriggerId__c = '0'.repeat(19));
        publishScheduleRows(new List<AsyncSchedule__c>{ tooLong, scheduleRow(1) });

        Test.getEventBus().deliver();

        Assert.areEqual(1, scheduleRowCount());
        AsyncResult__c failure = onlyFrameworkFailure();
        Assert.areEqual(AsyncLibEventSubscriber.class.getName(), failure.ClassName__c);
        Assert.isTrue(failure.ExceptionMessage__c.contains('1 AsyncSchedule__c row(s)'));
    }

    @IsTest
    private static void shouldOnlyWriteTheFieldsARegistrationOwns() {
        AsyncSchedule__c forged = scheduleRow(1);
        forged.LastRunId__c = 'forged';
        insert new AsyncSchedule__c(
            CronTriggerId__c = forged.CronTriggerId__c,
            LastRunId__c = 'the real last run'
        );

        publishScheduleRows(new List<AsyncSchedule__c>{ forged });
        Test.getEventBus().deliver();

        Assert.areEqual(
            'the real last run',
            [SELECT LastRunId__c FROM AsyncSchedule__c].LastRunId__c
        );
    }

    @IsTest
    private static void shouldNotLetAnEventCreateAJobSomebodyCouldRequeue() {
        AsyncResult__c forged = new AsyncResult__c(
            Status__c = QueueableManager.STATUS_FAILED,
            ClassName__c = 'AnyQueueableJob',
            JobPayload__c = '{"forged":true}',
            RequeueStatus__c = AsyncRequeue.STATUS_STORED
        );

        AsyncLibEventPublisher.publish(
            AsyncResultWriter.EVENT_FRAMEWORK_FAILED,
            new List<Object>{ forged }
        );
        Test.getEventBus().deliver();

        AsyncResult__c written = [
            SELECT Status__c, JobPayload__c, RequeueStatus__c
            FROM AsyncResult__c
        ];
        Assert.areEqual(QueueableManager.STATUS_FRAMEWORK_ERROR, written.Status__c);
        Assert.isNull(written.JobPayload__c);
        Assert.isNull(written.RequeueStatus__c);
    }

    @IsTest
    private static void shouldRecordAPublishThatSalesforceRefused() {
        publishScheduleRows(new List<AsyncSchedule__c>{ scheduleRow(1) });

        Test.getEventBus().fail();

        Assert.areEqual(0, scheduleRowCount());
        AsyncResult__c failure = onlyFrameworkFailure();
        Assert.areEqual(AsyncLibEventPublisher.class.getName(), failure.ClassName__c);
        Assert.areEqual(
            String.format(
                QueueableManager.ERROR_MESSAGE_EVENTS_NOT_PUBLISHED,
                new List<String>{ '1', AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED }
            ),
            failure.ExceptionMessage__c
        );
    }

    private class FailingHandler implements AsyncLibEventHandler {
        public Integer attempts = 0;

        public Type payloadType() {
            return List<String>.class;
        }

        public void handle(List<Object> items) {
            attempts++;
            throw new IllegalArgumentException(HANDLER_FAILURE);
        }
    }

    private static void publishScheduleRows(List<AsyncSchedule__c> rows) {
        AsyncLibEventPublisher.publish(AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED, rows);
    }

    private static List<AsyncSchedule__c> scheduleRows(Integer howMany) {
        List<AsyncSchedule__c> rows = new List<AsyncSchedule__c>();
        for (Integer i = 0; i < howMany; i++) {
            rows.add(scheduleRow(i));
        }
        return rows;
    }

    private static AsyncSchedule__c scheduleRow(Integer index) {
        return new AsyncSchedule__c(
            CronTriggerId__c = CRON_TRIGGER_PREFIX + String.valueOf(index + 1).leftPad(12, '0'),
            JobType__c = 'QUEUEABLE',
            ClassName__c = 'NightlyJob'
        );
    }

    private static Integer scheduleRowCount() {
        return [SELECT COUNT() FROM AsyncSchedule__c];
    }

    private static AsyncResult__c onlyFrameworkFailure() {
        return [
            SELECT ClassName__c, ExceptionType__c, ExceptionMessage__c
            FROM AsyncResult__c
            WHERE Status__c = :QueueableManager.STATUS_FRAMEWORK_ERROR
        ];
    }
}
