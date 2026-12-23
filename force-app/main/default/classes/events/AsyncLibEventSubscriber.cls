/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public without sharing class AsyncLibEventSubscriber {
    @TestVisible
    private static Integer maxEventsPerRun = 100;

    @TestVisible
    private static final Map<String, AsyncLibEventHandler> HANDLER_BY_EVENT_TYPE = new Map<String, AsyncLibEventHandler>{
        AsyncScheduleRegistry.EVENT_SCHEDULE_REGISTERED => new AsyncScheduleRegistry.RegisteredSchedules(),
        AsyncScheduleRegistry.EVENT_SCHEDULE_RAN => new AsyncScheduleRegistry.ScheduleRuns(),
        AsyncResultWriter.EVENT_FRAMEWORK_FAILED => new AsyncResultWriter.FrameworkFailures()
    };

    public static void handle(String eventType, List<Object> items) {
        HANDLER_BY_EVENT_TYPE.get(eventType).handle(items);
    }

    public static void handle(List<AsyncLibEvent__e> events) {
        Map<String, List<Object>> itemsByEventType = new Map<String, List<Object>>();
        for (AsyncLibEvent__e event : eventsOfThisRun(events)) {
            List<Object> items = itemsOf(event);
            if (items == null) {
                continue;
            }
            if (!itemsByEventType.containsKey(event.Type__c)) {
                itemsByEventType.put(event.Type__c, new List<Object>());
            }
            itemsByEventType.get(event.Type__c).addAll(items);
        }
        for (String eventType : itemsByEventType.keySet()) {
            handleWithoutLosingOtherEvents(eventType, itemsByEventType.get(eventType));
        }
    }

    private static List<AsyncLibEvent__e> eventsOfThisRun(List<AsyncLibEvent__e> events) {
        if (events.size() <= maxEventsPerRun) {
            return events;
        }
        List<AsyncLibEvent__e> thisRun = new List<AsyncLibEvent__e>();
        for (Integer i = 0; i < maxEventsPerRun; i++) {
            thisRun.add(events[i]);
        }
        EventBus.TriggerContext.currentContext()
            .setResumeCheckpoint(thisRun[maxEventsPerRun - 1].ReplayId);
        return thisRun;
    }

    private static List<Object> itemsOf(AsyncLibEvent__e event) {
        AsyncLibEventHandler handler = HANDLER_BY_EVENT_TYPE.get(event.Type__c);
        if (handler == null) {
            recordFailure(
                String.format(
                    QueueableManager.ERROR_MESSAGE_UNKNOWN_EVENT_TYPE,
                    new List<String>{ event.Type__c }
                )
            );
            return null;
        }
        try {
            return (List<Object>) JSON.deserialize(event.Payload__c, handler.payloadType());
        } catch (Exception unreadablePayload) {
            recordFailure(event.Type__c, unreadablePayload);
            return null;
        }
    }

    private static void handleWithoutLosingOtherEvents(String eventType, List<Object> items) {
        try {
            handle(eventType, items);
        } catch (Exception handlerFailure) {
            recordFailure(eventType, handlerFailure);
        }
    }

    private static void recordFailure(String eventType, Exception failure) {
        recordFailure(eventType + ': ' + failure.getTypeName() + ': ' + failure.getMessage());
    }

    private static void recordFailure(String message) {
        AsyncResultWriter.recordEventFailure(
            AsyncLibEventSubscriber.class.getName(),
            'EventHandlingFailure',
            message
        );
    }
}
