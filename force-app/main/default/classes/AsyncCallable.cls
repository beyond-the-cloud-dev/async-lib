/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * The entry point for code that cannot compile against Async Lib: Apex Fluently, other packages,
 * tooling. Code in the org calls Async directly. Global in source too, because a managed package
 * cannot see a public class of a source deployment. Rules for adding an action:
 * dev/docs/api-evolution.md#asynccallable
 **/
global inherited sharing class AsyncCallable implements Callable {
    private static final String ASYNC_LIB_VERSION = '3.2.0';

    private static final Map<String, Action> ACTIONS = new Map<String, Action>{
        'describe' => new Describe(),
        'requeue' => new Requeue()
    };

    global Object call(String action, Map<String, Object> args) {
        Action handler = ACTIONS.get(action);
        if (handler == null) {
            throw new IllegalArgumentException(
                String.format(
                    QueueableManager.ERROR_MESSAGE_CALLABLE_UNKNOWN_ACTION,
                    new List<String>{ action, String.join(actionNames(), ', ') }
                )
            );
        }
        return JSON.serialize(handler.run(new Arguments(action, args)));
    }

    private static List<String> actionNames() {
        List<String> names = new List<String>(ACTIONS.keySet());
        names.sort();
        return names;
    }

    private interface Action {
        Object run(Arguments args);
    }

    private class Arguments {
        private final String action;
        private final Map<String, Object> values;

        private Arguments(String action, Map<String, Object> values) {
            this.action = action;
            this.values = values ?? new Map<String, Object>();
        }

        private Object readAs(Type requestType) {
            try {
                return JSON.deserialize(JSON.serialize(values), requestType);
            } catch (Exception unreadable) {
                throw new IllegalArgumentException(
                    String.format(
                        QueueableManager.ERROR_MESSAGE_CALLABLE_UNREADABLE_ARGUMENTS,
                        new List<String>{ action, unreadable.getMessage() }
                    ),
                    unreadable
                );
            }
        }

        private IllegalArgumentException missing(String key) {
            return new IllegalArgumentException(
                String.format(
                    QueueableManager.ERROR_MESSAGE_CALLABLE_MISSING_ARGUMENT,
                    new List<String>{ action, key }
                )
            );
        }
    }

    private class Describe implements Action {
        public Object run(Arguments args) {
            return new Description();
        }
    }

    public class Description {
        public String version = ASYNC_LIB_VERSION;
        public List<String> actions = actionNames();
        public String namespace = AsyncCallable.class
            .getName()
            .substringBefore('AsyncCallable')
            .removeEnd('.');
        public Map<String, String> objects = new Map<String, String>{
            'AsyncResult__c' => String.valueOf(AsyncResult__c.SObjectType),
            'AsyncResultLink__c' => String.valueOf(AsyncResultLink__c.SObjectType),
            'QueueableJobSetting__mdt' => String.valueOf(QueueableJobSetting__mdt.SObjectType)
        };
    }

    private class Requeue implements Action {
        public Object run(Arguments args) {
            RequeueRequest request = (RequeueRequest) args.readAs(RequeueRequest.class);
            if (request.resultIds == null || request.resultIds.isEmpty()) {
                throw args.missing('resultIds');
            }
            return new RequeueResponse(Async.requeue(new Set<Id>(request.resultIds)));
        }
    }

    public class RequeueRequest {
        public List<Id> resultIds;
    }

    public class RequeueResponse {
        public List<Id> requeued;
        public Map<Id, String> skipReasonByResultId;
        public Map<Id, String> droppedDependencyByResultId;
        public String chainId;

        private RequeueResponse(Async.RequeueSummary summary) {
            requeued = summary.requeued;
            skipReasonByResultId = summary.skipReasonByResultId;
            droppedDependencyByResultId = summary.droppedDependencyByResultId;
            List<QueueableJob> replayed = summary.enqueueResult?.queueableChainState?.jobs;
            chainId = replayed == null || replayed.isEmpty() ? null : replayed[0].chainId;
        }
    }
}
