/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - CyclomaticComplexity / CognitiveComplexity: one guard clause per documented error message,
 *   and the most complex member scores 7
 * - ExcessivePublicCount: most of the count is error and warning message constants, kept here so
 *   every message the framework can raise is visible and assertable in one place
 **/
@SuppressWarnings('PMD.CyclomaticComplexity,PMD.CognitiveComplexity,PMD.ExcessivePublicCount')
public inherited sharing class QueueableManager {
    public static final String QUEUEABLE_JOB_SETTING_ALL = 'All';
    public static final String STATUS_COMPLETED = 'COMPLETED';
    public static final String STATUS_FAILED = 'FAILED';
    public static final String STATUS_SKIPPED_DEPENDENCY = 'SKIPPED_DEPENDENCY';
    public static final String STATUS_SKIPPED_CHAIN_STOPPED = 'SKIPPED_CHAIN_STOPPED';
    public static final String STATUS_SKIPPED_CHUNK_STOPPED = 'SKIPPED_CHUNK_STOPPED';
    public static final String STATUS_SKIPPED_EXPLICIT = 'SKIPPED_EXPLICIT';
    public static final String STATUS_SKIPPED_DISABLED = 'SKIPPED_DISABLED';
    public static final String STATUS_FRAMEWORK_ERROR = 'FRAMEWORK_ERROR';
    public static final String STATUS_ENQUEUED = 'ENQUEUED';
    public static final String DOCS_URL = 'https://async.beyondthecloud.dev';
    public static final String ISSUES_URL = 'https://github.com/beyond-the-cloud-dev/async-lib/issues';
    public static final Integer MAX_RETRY_CAP = 10;
    public static final String SOURCE_SALESFORCE = 'Salesforce';
    public static final Integer MAX_RECORD_LINKS_CAP = 5000;
    public static final Integer DEFAULT_MAX_RECORD_LINKS = 5000;
    public static final String ERROR_MESSAGE_INVALID_MAX_RETRIES = 'Max retries must be a non-negative integer';
    public static final String ERROR_MESSAGE_MAX_RETRIES_EXCEEDS_CAP =
        'Max retries cannot exceed the framework cap of ' + MAX_RETRY_CAP;
    public static final String ERROR_MESSAGE_UNKNOWN_BACKOFF_STRATEGY = 'QueueableJobSetting__mdt.BackoffStrategy__c is "{0}" for "{1}", which is not a known strategy. Use one of: {2}.';
    public static final String DOCS_URL_JOB_STATE =
        DOCS_URL + '/explanations/job-state-between-runs';
    // A packaged consumer has to write btcdev.Async.Retryable, an unpackaged one Async.Retryable.
    // An error message that names the wrong one sends them somewhere that will not compile.
    public static final String API_PREFIX = resolveApiPrefix();
    public static final String ERROR_MESSAGE_RETRY_WITHOUT_RESET =
        'The job "{0}" configures retry but does not say what happens to its state between attempts. A retry re-runs the same object, so anything the failed attempt left behind carries into the next one and can duplicate work.\nPick one:\n- implement ' +
        API_PREFIX +
        'Async.Retryable and clear your own state in resetBeforeRetry(Integer attempt)\n- call restoreStateOnRetry() to have Async Lib replay the job from the state it had when it was enqueued\nAn empty resetBeforeRetry() body is a valid answer, and keeps whatever the failed attempt left behind, exactly as 2.x did.\nIf you used to override resetForRetry(), that hook is no longer called. Move its body into resetBeforeRetry(Integer attempt).\nSee ' +
        DOCS_URL_JOB_STATE;
    public static final String ERROR_MESSAGE_CHUNK_WITHOUT_RESET =
        'The chunk job "{0}" does not say what happens to its state between pages. Every page re-runs the same object, so anything the previous page left behind carries into the next one and can duplicate work.\nPick one:\n- implement ' +
        API_PREFIX +
        'Async.ChunkResettable and clear your own state in resetBeforeNextChunk(Integer pageNumber)\n- call restoreStateOnNextChunk() to have Async Lib replay every page from the state the job had when it was enqueued\nAn empty resetBeforeNextChunk() body is a valid answer, and keeps whatever the previous page left behind, exactly as 2.x did.\nSee ' +
        DOCS_URL_JOB_STATE;
    public static final String WARNING_CMDT_RETRY_WITHOUT_RESET =
        'QueueableJobSetting__mdt turns retry on for "{0}", but that job does not say what happens to its state between attempts, so retry was NOT applied and the job ran once. A retry re-runs the same object and would carry the failed attempt state forward. To enable retry for this job, implement {1}Async.Retryable or call restoreStateOnRetry(). See ' +
        DOCS_URL_JOB_STATE;
    public static final String WARNING_UNKNOWN_BACKOFF_STRATEGY = 'QueueableJobSetting__mdt.BackoffStrategy__c is "{0}" for "{1}", which is not a known strategy, so no backoff was applied and retries run without delay. Use one of: {2}.';
    public static final String WARNING_MAX_RETRIES_EXCEEDS_CAP = 'QueueableJobSetting__mdt.MaxRetries__c is {0} for "{1}", above the framework cap of {2}, so it was clamped to {2}.';
    public static final String DOCS_URL_LOGGING = DOCS_URL + '/features/logging';
    public static final String WARNING_LOGGER_NOT_FOUND =
        'QueueableJobSetting__mdt.LoggerClass__c names "{0}", which could not be resolved, so no events were logged. Async Lib can only reach a class declared global. Change it to "global class {0}" and make sure the name is spelled exactly as the class. See ' +
        DOCS_URL_LOGGING;
    public static final String WARNING_LOGGER_NOT_USABLE =
        'QueueableJobSetting__mdt.LoggerClass__c names "{0}", which could not be constructed, so no events were logged: {1}. The class needs a public no-argument constructor. See ' +
        DOCS_URL_LOGGING;
    public static final String WARNING_LOGGER_THREW = 'An Async Lib event listener threw {0}: {1}. The job was not affected. {2}';
    public static final String DOCS_URL_REQUEUE = DOCS_URL + '/features/requeue';
    public static final String WARNING_PAYLOAD_NOT_CAPTURED =
        'QueueableJobSetting__mdt.StoreJobPayload__c is Yes for "{0}", but the job could not be serialized, so it cannot be requeued: {1}. On a packaged install this is usually a missing JobSerializerClass__c, because JSON cannot cross a namespace boundary. Otherwise the job holds a field JSON cannot write, such as an interface or an abstract type. See ' +
        DOCS_URL_REQUEUE;
    public static final String ERROR_MESSAGE_SERIALIZER_NOT_USABLE =
        'QueueableJobSetting__mdt.JobSerializerClass__c names "{0}", which is not a usable {1}Async.JobSerializer. Async Lib can only reach a class declared global, and it has to implement that interface. See ' +
        DOCS_URL_REQUEUE;
    public static final String ERROR_MESSAGE_REQUEUE_BUDGET_EXCEEDED = 'Requeuing these {2} results needs {0} characters of payload, above the limit of {1}. Split the ids into smaller batches. Order by PayloadSize__c to see which results are the heavy ones.';
    public static final String REQUEUE_SKIPPED_NO_RECORD = 'No AsyncResult__c record with this id is visible to you. The id may be wrong, the record may have been deleted by AsyncResultCleanupBatch, or you may not have access to AsyncResult__c records.';
    public static final String REQUEUE_SKIPPED_NO_PAYLOAD =
        'No payload was stored for this job, so there is nothing to replay. Set QueueableJobSetting__mdt.StoreJobPayload__c to Yes before the job runs. See ' +
        DOCS_URL_REQUEUE;
    public static final String REQUEUE_SKIPPED_ALREADY_REQUEUED = 'Already requeued. Requeue the result of the replay instead, so the trail stays readable.';
    public static final String REQUEUE_SKIPPED_BY_STATUS = 'The payload was not stored: {0}.';
    public static final String CAUSE_SERIALIZER_RETURNED_NULL = 'the registered JobSerializer returned null';
    public static final String REQUEUE_SKIPPED_CLASS_NOT_FOUND =
        'The class "{0}" could not be resolved, so the job cannot be rebuilt. It may have been renamed or deleted. On a packaged install, register a {1}Async.JobSerializer in QueueableJobSetting__mdt.JobSerializerClass__c. See ' +
        DOCS_URL_REQUEUE;
    public static final String DOCS_URL_BATCH_FAILURES = DOCS_URL + '/features/batch-failures';
    public static final String REQUEUE_SKIPPED_BATCH_FAILURE =
        'This is a batch failure, which has no stored payload. Requeue it with {0}Async.requeueBatchFailures(batch, batchJobId, fieldsToReload). See ' +
        DOCS_URL_BATCH_FAILURES;
    public static final String REQUEUE_SKIPPED_BATCH_PHASE = 'Only a failed execute() scope can be requeued. This failure happened in {0}, which has no records to run again.';
    public static final String REQUEUE_SKIPPED_BATCH_SCOPE_TRUNCATED = 'Salesforce cut the list of failed record ids short for this scope, so it cannot be requeued without skipping records.';
    public static final String ERROR_MESSAGE_NOT_A_BATCH =
        'requeueBatchFailures needs an instance of the batch class whose scopes failed. Pass something that implements Database.Batchable<SObject>. See ' +
        DOCS_URL_BATCH_FAILURES;
    public static final String ERROR_MESSAGE_CALLABLE_UNKNOWN_ACTION = 'AsyncCallable has no action "{0}". Use one of: {1}.';
    public static final String ERROR_MESSAGE_CALLABLE_MISSING_ARGUMENT = 'AsyncCallable action "{0}" needs "{1}".';
    public static final String ERROR_MESSAGE_CALLABLE_UNREADABLE_ARGUMENTS = 'AsyncCallable action "{0}" could not read its arguments: {1}';
    public static final String ERROR_MESSAGE_BATCH_JOB_ID_REQUIRED = 'requeueBatchFailures needs the id of the batch job whose scopes failed, the one Database.executeBatch returned.';
    public static final String ERROR_MESSAGE_BATCH_JOB_NOT_FOUND = 'No batch job with id {0} is visible to you. The id may be wrong, or it may belong to something other than a batch.';
    public static final String ERROR_MESSAGE_BATCH_FAILURES_NOT_VISIBLE =
        'Batch job {0} reports {1} failed scope(s), but no AsyncResult__c failure record for it is visible to you. Either the failures were not recorded, which needs Database.RaisesPlatformEvents on the batch and CreateResult__c in QueueableJobSetting__mdt, or you do not have access to AsyncResult__c records. A failure is recorded about a second after its scope fails, so a job that only just finished may need a moment. See ' +
        DOCS_URL_BATCH_FAILURES;
    public static final String ERROR_MESSAGE_BATCH_RELOAD_REQUIRED =
        'requeueBatchFailures needs to know how to reload the failed records, because a batch failure stores record ids only. Pass the fields execute() reads, or an {0}Async.BatchRecordLoader. An empty field list is a valid answer for a batch that reads nothing but Id. See ' +
        DOCS_URL_BATCH_FAILURES;
    public static final String ERROR_MESSAGE_LOADER_NOT_A_SAVED_CLASS =
        'The BatchRecordLoader "{0}" is not an Apex class saved in this org, so the requeue batch could not rebuild it and would wait in the queue forever. A class declared inside anonymous Apex stops existing when the script ends. Save the loader as an Apex class, or pass a field list instead. See ' +
        DOCS_URL_BATCH_FAILURES;
    public static final String ERROR_MESSAGE_BATCH_CLASS_MISMATCH = 'Batch job {0} ran "{1}", but the batch passed to requeueBatchFailures is "{2}". Pass an instance of the class that failed.';
    public static final String ERROR_MESSAGE_INVALID_RELOAD_FIELD = '"{0}" is not a field path. Use a field name such as Name, or a parent path such as Owner.Email. For anything else pass an {1}Async.BatchRecordLoader.';
    public static final String ERROR_MESSAGE_RELOAD_QUERY_INVALID = 'The failed records cannot be reloaded with "{0}": {1}';
    public static final String ERROR_MESSAGE_RELOAD_MIXED_TYPES = 'The failed scope holds records of more than one object, so a field list cannot reload it. Pass an {0}Async.BatchRecordLoader instead.';
    public static final String ERROR_MESSAGE_INVALID_DEPENDENCY = 'A dependency requires a target and an outcome (e.g. Async.after(result).succeeded())';
    public static final String ERROR_MESSAGE_DEPENDS_ON_PREVIOUS_WITHOUT_JOB = 'dependsOn(Async.afterPrevious()) requires a previously chained job';
    public static final String ERROR_MESSAGE_NOTHING_TO_SCHEDULE = 'There is no job to schedule. Pass one to Async.queueable(job).';
    public static final String ERROR_MESSAGE_SCHEDULE_RUNS_ONE_JOB = 'A schedule runs one job. To schedule a chain, schedule a queueable that builds the chain in work().';
    public static final String ERROR_MESSAGE_CHUNK_JOB_SCHEDULED_AS_QUEUEABLE = 'Schedule a ChunkJob with Async.chunk(job, source).asSchedulable().';
    public static final String ERROR_MESSAGE_EVENTS_NOT_PUBLISHED = 'Salesforce accepted {0} AsyncLibEvent__e event(s) of type {1} but then failed to publish them, so the records they carried were not written. A scheduled queueable, chunk run or batch writes its AsyncSchedule__c row again on its next run.';
    public static final String ERROR_MESSAGE_UNKNOWN_EVENT_TYPE = 'This version of Async Lib has no handler for AsyncLibEvent__e of type "{0}". The event was ignored.';
    public static final String ERROR_MESSAGE_SCHEDULE_ROWS_NOT_WRITTEN = '{0} AsyncSchedule__c row(s) could not be written. First error: {1}';
    public static final String ERROR_MESSAGE_SCHEDULE_WITH_RECORDS = 'ChunkSource.of(...) keeps the records and field values of today, so every scheduled run would process them as they are now. For a fixed set of records use ChunkSource.ofIds(...), for the records that match a query at run time use ChunkSource.query(...).';
    public static final String ERROR_MESSAGE_SCHEDULE_WITH_CURSOR = 'A Database.Cursor cannot be opened again and expires 2 days after it was opened. Pass its SOQL to ChunkSource.query(...) instead, so every scheduled run opens a new cursor.';
    public static final String ERROR_MESSAGE_UNKNOWN_JOB = 'No job in this chain has custom job id "{0}".';
    public static final String DOCS_URL_JOB_TIMELINE = DOCS_URL + '/features/job-timeline';
    public static final String ERROR_MESSAGE_NEXT_IN_CHAIN_OUTSIDE_CHAIN =
        'nextInChain() places a job right after the one that is running, so it can only be used from inside a QueueableJob. Outside a job, chain() and enqueue() already run jobs in the order they were added. See ' +
        DOCS_URL_JOB_TIMELINE;
    public static final String ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN = 'nextInChain() and priority() cannot be combined: a job placed next in the chain runs before any priority.';
    public static final String ERROR_MESSAGE_LINK_KEY_REQUIRED = 'linkExternalRecord(...) needs a key: the identifier of the record in the other system.';
    public static final String ERROR_MESSAGE_LINK_RECORD_OUTSIDE_JOB =
        'Async.linkRecord() adds records to the job that is running, so it can only be called from inside work(). Before the job runs, use forRecord() on the builder. See ' +
        DOCS_URL_JOB_TIMELINE;
    public static final String WARNING_MAX_RECORD_LINKS_EXCEEDS_CAP = 'QueueableJobSetting__mdt.MaxRecordLinks__c is {0} for "{1}", above the framework cap of {2}, so it was clamped to {2}.';
    public static final String WARNING_RECORD_LINKS_TRUNCATED = 'The job "{1}" was linked to {2} records, above the limit of {0} from QueueableJobSetting__mdt.MaxRecordLinks__c, so only the first {0} were stored.';
    public static final String WARNING_PROGRESS_ROW_NOT_WRITTEN = 'The Enqueued row for "{0}" could not be written: {1}. The job runs anyway and its result row is written when it settles.';
    public static final String WARNING_PROGRESS_ROW_REPLACED = 'The Enqueued row for "{0}" could not be updated: {1}. A new result row was written instead.';
    public static final String WARNING_RECORD_LINKS_NOT_WRITTEN = 'Record links for "{0}" could not be written: {1}.';
    public static final String WARNING_RECORD_LINKS_DML_BUDGET = 'Only {0} of {1} record links were stored for "{2}": the transaction had no DML rows left for the rest.';
    public static final String REQUEUE_SKIPPED_DEPENDENCY_UNMET = 'Depends on "{0}", which required {1} but was {2}, and that job is not being requeued. Requeue both in the same call, or enqueue this job fresh.';
    public static final String REQUEUE_SKIPPED_DEPENDENCY_UNKNOWN = 'Depends on job "{0}", whose result is no longer there, so the dependency cannot be checked. Enqueue this job fresh.';
    public static final String REQUEUE_DEPENDENCY_DROPPED = 'Depended on "{0}", which was {1}, so the replay runs without that dependency.';
    public static final String ERROR_MESSAGE_REQUEUE_PERMISSION = 'Requeue needs the Async Requeue custom permission. Ask an admin for the Async Requeue Access permission set.';
    public static final String ERROR_MESSAGE_ASYNC_OPTIONS_AFTER_DELAY = 'Cannot set asyncOptions after delay has been set';
    public static final String ERROR_MESSAGE_DELAY_AFTER_ASYNC_OPTIONS = 'Cannot set delay after asyncOptions has been set';
    private static final String ERROR_MESSAGE_CHAIN_NULL = 'QueueableChain cannot be null';
    private static final String ERROR_MESSAGE_NO_JOB_SET = 'No Queueable job has been set to enqueue';
    private static final String ERROR_MESSAGE_FINALIZER_JOB_NOT_SET = 'No Finalizer job has been set to attach finalizer';
    @TestVisible
    private static final String ERROR_MESSAGE_CANNOT_ATTACH_FINALIZER = 'Cannot attach finalizer when not in a QueueableChain context';
    @TestVisible
    private static final String ERROR_MESSAGE_CANNOT_ENQUEUE_FINALIZER_DIRECTLY = 'Cannot enqueue a QueueableJob.Finalizer directly. Use attachFinalizer() instead.';
    @TestVisible
    private static final String ERROR_MESSAGE_FINALIZER_JOB_MUST_EXTEND_FINALIZER = 'Finalizer job must extend QueueableJob.Finalizer';

    private static QueueableManager instance;

    private QueueableChain chain = new QueueableChain();

    private static String resolveApiPrefix() {
        String managerName = QueueableManager.class.getName();
        return managerName.contains('.') ? managerName.substringBefore('.') + '.' : '';
    }

    // Should only be used by QueueableChain to set the chain in the context
    public void setChain(QueueableChain chain) {
        if (chain == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_CHAIN_NULL);
        }
        this.chain = chain;
    }

    public QueueableChain getChain() {
        return chain;
    }

    public void stopChain() {
        chain.stop();
    }

    public void skipJob(String customJobId) {
        chain.skipJobByCustomJobId(customJobId);
    }

    public void linkRecords(List<Id> recordIds) {
        QueueableJob runningJob = chain.getCurrentJob();
        if (runningJob == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_LINK_RECORD_OUTSIDE_JOB);
        }
        runningJob.linkRecords(recordIds);
    }

    public void linkExternalRecords(List<Async.RecordLink> links) {
        QueueableJob runningJob = chain.getCurrentJob();
        if (runningJob == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_LINK_RECORD_OUTSIDE_JOB);
        }
        runningJob.linkExternalRecords(links);
    }

    public static String linkIdentityOf(Async.RecordLink link) {
        return separatorEscaped(link.source ?? '') + '|' + link.key;
    }

    private static String separatorEscaped(String source) {
        return source.replace('\\', '\\\\').replace('|', '\\|');
    }

    public static Async.Outcome outcomeOf(String status) {
        if (status == STATUS_COMPLETED) {
            return Async.Outcome.SUCCESS;
        }
        if (status == STATUS_FAILED) {
            return Async.Outcome.FAILURE;
        }
        return null;
    }

    public static Boolean outcomeMatches(Async.Outcome actual, Async.Outcome required) {
        return actual != null && (required == Async.Outcome.COMPLETED || actual == required);
    }

    public static Schema.SObjectType sobjectTypeOrNull(Id recordId) {
        try {
            return recordId.getSObjectType();
        } catch (SObjectException unknownPrefix) {
            return null;
        }
    }

    public static List<Id> idsOf(List<SObject> records) {
        List<Id> ids = new List<Id>();
        for (SObject record : records ?? new List<SObject>()) {
            ids.add(record?.Id);
        }
        return ids;
    }

    public Async.QueueableJobContext getQueueableJobContext() {
        Async.QueueableJobContext ctx = new Async.QueueableJobContext();
        ctx.currentJob = chain.getCurrentJob();
        return ctx;
    }

    public Id getQueueableChainSchedulableId() {
        return chain.getQueueableChainSchedulableId();
    }

    public Async.Result attachFinalizer(QueueableJob job) {
        if (job == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_FINALIZER_JOB_NOT_SET);
        }

        if (!chain.isChainedContext()) {
            throw new IllegalArgumentException(ERROR_MESSAGE_CANNOT_ATTACH_FINALIZER);
        }

        QueueableJob currentJobInChainContact = chain.getCurrentJob();
        job.parentCustomJobId = currentJobInChainContact.customJobId;

        return chain(job);
    }

    public Async.Result chainAndEnqueue(QueueableJob job) {
        Async.Result result = chain(job);
        return enqueue(result.job);
    }

    public Async.Result chain(QueueableJob job) {
        if (job == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_NO_JOB_SET);
        }
        if (!job.isFinalizer && job instanceof QueueableJob.Finalizer) {
            throw new IllegalArgumentException(ERROR_MESSAGE_CANNOT_ENQUEUE_FINALIZER_DIRECTLY);
        }
        if (job.isFinalizer && !(job instanceof QueueableJob.Finalizer)) {
            throw new IllegalArgumentException(ERROR_MESSAGE_FINALIZER_JOB_MUST_EXTEND_FINALIZER);
        }

        QueueableJob clonedJob = job.cloneJob();
        clonedJob.addedByCustomJobId = job.isFinalizer ? null : chain.getCurrentJob()?.customJobId;
        clonedJob.cronTriggerId = chain.getCurrentJob() == null ? job.cronTriggerId : null;
        chain.addJob(clonedJob);
        return new Async.Result(clonedJob).setCurrentQueueableChainState();
    }

    public Async.Result enqueueJobsChainedEarlier() {
        if (chain.isChainedContext() || chain.getJobs().isEmpty()) {
            return new Async.Result((Id) null)
                .setQueueableChainState(
                    new Async.QueueableChainState().setJobs(new List<QueueableJob>())
                );
        }
        return enqueue(null);
    }

    public Async.Result enqueue(QueueableJob job) {
        Async.QueueableChainState queueableChainState = new Async.QueueableChainState()
            .setJobs(chain.getJobs())
            .setNextCustomJobIdFromFirstJob();

        Id enqueuedJobId;

        if (shouldExecuteOrReplaceInitialQueueableChainSchedulable()) {
            chain.executeOrReplaceInitialQueueableChainSchedulableJob();
            enqueuedJobId = chain.getQueueableChainSchedulableId();
            queueableChainState
                .setNextSalesforceJobId(enqueuedJobId)
                .setEnqueueType(EnqueueType.INITIAL_QUEUEABLE_CHAIN_SCHEDULABLE);
        } else if (!chain.isChainedContext()) {
            chain.enqueueNextJobIfAny();
            queueableChainState
                .setNextSalesforceJobIdFromFirstJob()
                .setEnqueueType(EnqueueType.NEW_CHAIN);
            List<QueueableJob> jobsAfterEnqueue = chain.getJobs();
            if (jobsAfterEnqueue != null && !jobsAfterEnqueue.isEmpty()) {
                enqueuedJobId = jobsAfterEnqueue.get(0).salesforceJobId;
            }
            chain = new QueueableChain();
        } else {
            queueableChainState.setEnqueueType(EnqueueType.EXISTING_CHAIN);
            enqueuedJobId = job.salesforceJobId;
        }

        Async.Result result = (job == null
                ? new Async.Result((Id) null).setAsyncType(Async.AsyncType.QUEUEABLE)
                : new Async.Result(job))
            .setQueueableChainState(queueableChainState);
        if (enqueuedJobId != null) {
            result.salesforceJobId = enqueuedJobId;
        }
        return result;
    }

    private Boolean shouldExecuteOrReplaceInitialQueueableChainSchedulable() {
        return !chain.isChainedContext() &&
            (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs() || System.isQueueable());
    }

    public static String frameworkFailureMessage(Exception frameworkFailure) {
        return 'Async Lib could not advance the chain: ' +
            frameworkFailure.getTypeName() +
            ': ' +
            frameworkFailure.getMessage() +
            '\n\nCheck your job and QueueableJobSetting__mdt configuration against ' +
            DOCS_URL +
            ' first. If this looks like a library bug, report it at ' +
            ISSUES_URL +
            '\n\n' +
            frameworkFailure.getStackTraceString();
    }

    public static void applyBackoffDefault(QueueableJob job, QueueableJobSetting__mdt setting) {
        if (job.backoff != null || String.isBlank(setting.BackoffStrategy__c)) {
            return;
        }
        Integer baseMinutes = setting.BackoffBaseMinutes__c?.intValue() ?? 1;
        job.backoff = Backoff.fromName(setting.BackoffStrategy__c, baseMinutes);
        if (job.backoff == null) {
            job.recordConfigurationWarning(
                String.format(
                    WARNING_UNKNOWN_BACKOFF_STRATEGY,
                    new List<String>{
                        setting.BackoffStrategy__c,
                        setting.QueueableJobName__c,
                        Backoff.KNOWN_STRATEGIES
                    }
                )
            );
        }
    }

    public static String loggerClassFor(QueueableJob job) {
        return settingFor(job.className, QueueableJobSetting__mdt.LoggerClass__c);
    }

    public static Boolean trackProgressEnabledFor(QueueableJob job) {
        return settingFor(job.className, QueueableJobSetting__mdt.TrackJobProgress__c) == 'Yes';
    }

    public static Integer maxRecordLinksFor(QueueableJob job) {
        Decimal configured = numericSettingFor(
            job.className,
            QueueableJobSetting__mdt.MaxRecordLinks__c
        );
        if (configured == null) {
            return DEFAULT_MAX_RECORD_LINKS;
        }
        if (configured <= MAX_RECORD_LINKS_CAP) {
            return configured.intValue();
        }
        job.recordConfigurationWarning(
            String.format(
                WARNING_MAX_RECORD_LINKS_EXCEEDS_CAP,
                new List<String>{
                    String.valueOf(configured.intValue()),
                    job.className,
                    String.valueOf(MAX_RECORD_LINKS_CAP)
                }
            )
        );
        return MAX_RECORD_LINKS_CAP;
    }

    private static Decimal numericSettingFor(String jobClassName, SObjectField field) {
        Map<String, QueueableJobSetting__mdt> settings = QueueableJobSettings.jobSettingByName;
        Decimal jobSpecific = (Decimal) settings.get(jobClassName)?.get(field);
        return jobSpecific ?? (Decimal) settings.get(QUEUEABLE_JOB_SETTING_ALL)?.get(field);
    }

    public static String settingFor(String jobClassName, SObjectField field) {
        Map<String, QueueableJobSetting__mdt> settings = QueueableJobSettings.jobSettingByName;
        String jobSpecific = (String) settings.get(jobClassName)?.get(field);
        return String.isNotBlank(jobSpecific)
            ? jobSpecific
            : (String) settings.get(QUEUEABLE_JOB_SETTING_ALL)?.get(field);
    }

    public static Async.Dependency firstUnsatisfiedDependency(
        QueueableJob job,
        Map<String, Async.Outcome> outcomeByCustomJobId
    ) {
        if (job.dependencies == null) {
            return null;
        }
        for (Async.Dependency dependency : job.dependencies) {
            Async.Outcome actual = outcomeByCustomJobId.get(dependency.resolvedTargetCustomJobId);
            if (!outcomeMatches(actual, dependency.requiredOutcome)) {
                return dependency;
            }
        }
        return null;
    }

    public static Boolean declaresRetryStateHandling(QueueableJob job) {
        return job.restoreStateOnRetry || job instanceof Async.Retryable;
    }

    public static Integer cappedRetries(QueueableJob job, Integer requested) {
        if (requested <= MAX_RETRY_CAP) {
            return requested;
        }
        job.recordConfigurationWarning(
            String.format(
                WARNING_MAX_RETRIES_EXCEEDS_CAP,
                new List<String>{
                    String.valueOf(requested),
                    job.className,
                    String.valueOf(MAX_RETRY_CAP)
                }
            )
        );
        return MAX_RETRY_CAP;
    }

    public static void assertStateHandlingDeclared(QueueableJob job) {
        if (job.maxRetries > 0 && !declaresRetryStateHandling(job)) {
            throw new IllegalArgumentException(
                String.format(ERROR_MESSAGE_RETRY_WITHOUT_RESET, new List<String>{ job.className })
            );
        }
        if (
            job instanceof ChunkJob &&
            !job.restoreStateOnNextChunk &&
            !(job instanceof Async.ChunkResettable)
        ) {
            throw new IllegalArgumentException(
                String.format(ERROR_MESSAGE_CHUNK_WITHOUT_RESET, new List<String>{ job.className })
            );
        }
    }

    public static void assertRunsOnASchedule(QueueableJob job, Async.Result previousJob) {
        Boolean waitsForAnotherJob = job.dependencies != null && !job.dependencies.isEmpty();
        if (previousJob != null || waitsForAnotherJob) {
            throw new IllegalArgumentException(ERROR_MESSAGE_SCHEDULE_RUNS_ONE_JOB);
        }
        assertStateHandlingDeclared(job);
    }

    public static String runtimeClassNameOf(Object instance) {
        String runtimeClassName;
        try {
            // A failed cast is the only way to read the runtime type with its namespace.
            String.valueOf((Datetime) instance);
        } catch (TypeException expectedTypeException) {
            runtimeClassName = expectedTypeException.getMessage()
                .substringAfter('Invalid conversion from runtime type ')
                .substringBefore(' to Datetime');
        }
        return runtimeClassName;
    }

    public static QueueableJob retryJobFrom(QueueableJob previousJob) {
        return previousJob.restoreStateOnRetry && previousJob.canRestoreEnqueuedState()
            ? previousJob.restoreEnqueuedState()
            : previousJob.cloneJob();
    }

    // Restoring the enqueue-time copy already puts the job back to a clean state, so running the
    // consumer's reset on top of it would undo what the restore just promised.
    public static void runRetryReset(QueueableJob retryJob, Integer attempt) {
        if (!retryJob.restoreStateOnRetry && retryJob instanceof Async.Retryable) {
            ((Async.Retryable) retryJob).resetBeforeRetry(attempt);
        }
    }

    public static void assertValidMaxRetries(Integer maxRetries) {
        if (maxRetries == null || maxRetries < 0) {
            throw new IllegalArgumentException(ERROR_MESSAGE_INVALID_MAX_RETRIES);
        }
        if (maxRetries > MAX_RETRY_CAP) {
            throw new IllegalArgumentException(ERROR_MESSAGE_MAX_RETRIES_EXCEEDS_CAP);
        }
    }

    public static void addRetryOnTypes(QueueableJob job, List<Type> exceptionTypes) {
        if (job.retryOnExceptionTypes == null) {
            job.retryOnExceptionTypes = new Set<String>();
        }
        for (Type exceptionType : exceptionTypes) {
            if (exceptionType != null) {
                job.retryOnExceptionTypes.add(exceptionType.getName());
            }
        }
    }

    public static QueueableManager get() {
        if (instance == null) {
            instance = new QueueableManager();
        }
        return instance;
    }

    public enum EnqueueType {
        INITIAL_QUEUEABLE_CHAIN_SCHEDULABLE,
        NEW_CHAIN,
        EXISTING_CHAIN
    }
}
