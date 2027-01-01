/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * Global in source too: a managed package cannot see a public class of a source deployment.
 **/
global inherited sharing class AsyncCallable implements Callable {
    private static final String ASYNC_LIB_VERSION = '3.2.0';

    private static final String CHAIN_START = 'CHAIN_START';
    @TestVisible
    private static String cleanupScheduleNameWhenNoneIsGiven = 'AsyncResult Cleanup';

    private static final Map<String, Action> ACTIONS = new Map<String, Action>{
        'cleanup' => new Cleanup(),
        'cleanupPreview' => new CleanupPreview(),
        'describe' => new Describe(),
        'requeue' => new Requeue(),
        'scheduleCleanup' => new ScheduleCleanup(),
        'settings' => new Settings()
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
            'AsyncSchedule__c' => String.valueOf(AsyncSchedule__c.SObjectType),
            'QueueableJobSetting__mdt' => String.valueOf(QueueableJobSetting__mdt.SObjectType)
        };
        public Map<String, String> schedulerClasses = new Map<String, String>{
            QueueableSchedulable.class.getName() => Async.AsyncType.QUEUEABLE.name(),
            ChunkSchedulable.class.getName() => AsyncScheduleRegistry.JOB_TYPE_CHUNK,
            BatchableSchedulable.class.getName() => Async.AsyncType.BATCHABLE.name(),
            QueueableChainSchedulable.class.getName() => CHAIN_START
        };
    }

    private class Settings implements Action {
        public Object run(Arguments args) {
            return new SettingsResponse();
        }
    }

    public class SettingsResponse {
        public Boolean trackSchedules = QueueableJobSettings.isSwitchedOn(
            null,
            QueueableJobSetting__mdt.TrackSchedules__c
        );
        public Boolean createResult = QueueableJobSettings.createResultEnabledFor((String) null);
        public Boolean trackJobProgress = QueueableJobSettings.isSwitchedOn(
            null,
            QueueableJobSetting__mdt.TrackJobProgress__c
        );
        public Boolean orgWideRecordExists = QueueableJobSettings.hasRecordForAllJobs();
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

    private class CleanupPreview implements Action {
        public Object run(Arguments args) {
            CleanupRequest request = (CleanupRequest) args.readAs(CleanupRequest.class);
            return new CleanupPreviewResponse(request.toBatch().preview());
        }
    }

    private class Cleanup implements Action {
        public Object run(Arguments args) {
            CleanupRequest request = (CleanupRequest) args.readAs(CleanupRequest.class);
            return new CleanupResponse(request.toBuilder().execute());
        }
    }

    private class ScheduleCleanup implements Action {
        public Object run(Arguments args) {
            ScheduleCleanupRequest request = (ScheduleCleanupRequest) args.readAs(
                ScheduleCleanupRequest.class
            );
            BatchableBuilder cleanup = request.toBuilder();
            if (String.isBlank(request.cronExpression)) {
                throw args.missing('cronExpression');
            }
            return new ScheduleCleanupResponse(
                cleanup
                    .asSchedulable()
                    .name(request.name ?? cleanupScheduleNameWhenNoneIsGiven)
                    .cronExpression(request.cronExpression)
                    .schedule()
            );
        }
    }

    public virtual class CleanupRequest {
        public Integer failedOlderThanDays;
        public Integer othersOlderThanDays;
        public Integer scopeSize;

        private BatchableBuilder toBuilder() {
            BatchableBuilder cleanup = Async.batchable(toBatch());
            return scopeSize == null ? cleanup : cleanup.scopeSize(scopeSize);
        }

        private AsyncResultCleanupBatch toBatch() {
            if (failedOlderThanDays == null && othersOlderThanDays == null) {
                throw new IllegalArgumentException(
                    AsyncResultCleanupBatch.ERROR_MESSAGE_NO_RETENTION_CONFIGURED
                );
            }
            AsyncResultCleanupBatch batch = new AsyncResultCleanupBatch();
            if (failedOlderThanDays != null) {
                batch.failedOlderThanDays(failedOlderThanDays);
            }
            if (othersOlderThanDays != null) {
                batch.othersOlderThanDays(othersOlderThanDays);
            }
            return batch;
        }
    }

    public class ScheduleCleanupRequest extends CleanupRequest {
        public String cronExpression;
        public String name;
    }

    public class CleanupPreviewResponse {
        public Integer failed;
        public Integer others;
        public Integer orphanSchedules;

        private CleanupPreviewResponse(AsyncResultCleanupBatch.Preview preview) {
            failed = preview.failed;
            others = preview.others;
            orphanSchedules = preview.orphanSchedules;
        }
    }

    public class CleanupResponse {
        public Id batchJobId;

        private CleanupResponse(Async.Result started) {
            batchJobId = started.salesforceJobId;
        }
    }

    public class ScheduleCleanupResponse {
        public Id cronTriggerId;

        private ScheduleCleanupResponse(List<Async.Result> scheduled) {
            cronTriggerId = scheduled[0].salesforceJobId;
        }
    }
}
