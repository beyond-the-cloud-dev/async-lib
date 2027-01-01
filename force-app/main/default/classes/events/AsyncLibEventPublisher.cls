/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public inherited sharing class AsyncLibEventPublisher {
    @TestVisible
    private static final Integer MAX_ITEMS_PER_EVENT = 50;

    public static Boolean saveOrPublish(String eventType, SObject row) {
        List<Object> items = new List<Object>{ row };
        return trySavingDirectly(eventType, items) || publish(eventType, items);
    }

    public static Boolean publish(String eventType, List<Object> items) {
        if (items.isEmpty() || !hasPublishLeft()) {
            return false;
        }
        List<AsyncLibEvent__e> events = new List<AsyncLibEvent__e>();
        for (List<Object> slice : slicesOf(items)) {
            events.add(
                new AsyncLibEvent__e(Type__c = eventType, Payload__c = JSON.serialize(slice))
            );
        }
        List<Database.SaveResult> outcomes = EventBus.publish(
            events,
            new PublishFailure(eventType)
        );
        for (Database.SaveResult outcome : outcomes) {
            if (!outcome.isSuccess()) {
                return false;
            }
        }
        return true;
    }

    private static Boolean trySavingDirectly(String eventType, List<Object> items) {
        if (!hasDmlLeft()) {
            return false;
        }
        try {
            AsyncLibEventSubscriber.handle(eventType, items);
            return true;
        } catch (Exception notSaved) {
            return false;
        }
    }

    private static Boolean hasDmlLeft() {
        return Limits.getDmlStatements() < Limits.getLimitDmlStatements() &&
            Limits.getDmlRows() < Limits.getLimitDmlRows();
    }

    private static Boolean hasPublishLeft() {
        return Limits.getPublishImmediateDML() < Limits.getLimitPublishImmediateDML();
    }

    private static List<List<Object>> slicesOf(List<Object> items) {
        List<List<Object>> slices = new List<List<Object>>();
        for (Integer start = 0; start < items.size(); start += MAX_ITEMS_PER_EVENT) {
            List<Object> slice = new List<Object>();
            Integer stop = Math.min(start + MAX_ITEMS_PER_EVENT, items.size());
            for (Integer i = start; i < stop; i++) {
                slice.add(items[i]);
            }
            slices.add(slice);
        }
        return slices;
    }

    public class PublishFailure implements EventBus.EventPublishFailureCallback {
        private String eventType;

        public PublishFailure(String eventType) {
            this.eventType = eventType;
        }

        public void onFailure(EventBus.FailureResult result) {
            AsyncResultWriter.recordEventFailure(
                AsyncLibEventPublisher.class.getName(),
                'EventPublishFailure',
                String.format(
                    QueueableManager.ERROR_MESSAGE_EVENTS_NOT_PUBLISHED,
                    new List<String>{ String.valueOf(result.getEventUuids().size()), eventType }
                )
            );
        }
    }
}
