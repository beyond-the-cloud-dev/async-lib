/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - CyclomaticComplexity / CognitiveComplexity: every fluent method validates its own argument,
 *   and the most complex member scores 8
 * - ExcessivePublicCount: one fluent method per chunk option
 **/
@SuppressWarnings('PMD.CyclomaticComplexity,PMD.CognitiveComplexity,PMD.ExcessivePublicCount')
public inherited sharing class ChunkBuilder {
    @TestVisible
    private static final String ERROR_MESSAGE_INVALID_CHUNK_SIZE = 'chunkSize must be a positive integer';
    @TestVisible
    private static final String ERROR_MESSAGE_CHUNK_SIZE_ABOVE_SOURCE_MAX = 'chunkSize must be between 1 and {0} for this source';
    @TestVisible
    private static final String ERROR_MESSAGE_NULL_JOB = 'ChunkJob cannot be null';
    @TestVisible
    private static final String ERROR_MESSAGE_NULL_SOURCE = 'ChunkSource cannot be null';
    @TestVisible
    private static final String ERROR_MESSAGE_DEEP_CLONE_UNSUPPORTED = 'deepClone is not supported for a ChunkJob: a Database.Cursor source cannot be JSON-serialized.';
    private static final Integer DEFAULT_CHUNK_SIZE = 200;

    private ChunkJob job;
    private ChunkSource source;
    private Async.Result previousJob;
    private Integer chunkSize = DEFAULT_CHUNK_SIZE;
    private Boolean stopRemainingChunksOnFailure = false;
    private Integer delayBetweenChunks;
    private Boolean keepPages = false;

    public ChunkBuilder(ChunkJob job, ChunkSource source) {
        this(job, source, null);
    }

    public ChunkBuilder(ChunkJob job, ChunkSource source, Async.Result previousJob) {
        if (job == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_NULL_JOB);
        }
        if (source == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_NULL_SOURCE);
        }
        if (job.deepClone) {
            throw new IllegalArgumentException(ERROR_MESSAGE_DEEP_CLONE_UNSUPPORTED);
        }
        this.job = (ChunkJob) job.clone();
        this.source = source;
        this.previousJob = previousJob;
    }

    public ChunkBuilder chunkSize(Integer chunkSize) {
        if (chunkSize == null || chunkSize <= 0) {
            throw new IllegalArgumentException(ERROR_MESSAGE_INVALID_CHUNK_SIZE);
        }
        Integer sourceMax = source.maxChunkSize();
        if (sourceMax != null && chunkSize > sourceMax) {
            throw new IllegalArgumentException(
                String.format(
                    ERROR_MESSAGE_CHUNK_SIZE_ABOVE_SOURCE_MAX,
                    new List<String>{ String.valueOf(sourceMax) }
                )
            );
        }
        this.chunkSize = chunkSize;
        return this;
    }

    public ChunkBuilder stopRemainingChunksOnFailure() {
        this.stopRemainingChunksOnFailure = true;
        return this;
    }

    public ChunkBuilder dependsOn(Async.Dependency dependency) {
        if (dependency == null || dependency.requiredOutcome == null) {
            throw new IllegalArgumentException(QueueableManager.ERROR_MESSAGE_INVALID_DEPENDENCY);
        }
        if (dependency.previous) {
            if (previousJob?.customJobId == null) {
                throw new IllegalArgumentException(
                    QueueableManager.ERROR_MESSAGE_DEPENDS_ON_PREVIOUS_WITHOUT_JOB
                );
            }
            dependency.resolvedTargetCustomJobId = previousJob.customJobId;
        }
        if (job.dependencies == null) {
            job.dependencies = new List<Async.Dependency>();
        }
        job.dependencies.add(dependency);
        return this;
    }

    public ChunkBuilder priority(Integer priority) {
        if (job.nextInChain) {
            throw new IllegalArgumentException(
                QueueableManager.ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN
            );
        }
        job.priority = priority;
        return this;
    }

    public ChunkBuilder name(String jobName) {
        job.jobName = jobName;
        return this;
    }

    public ChunkBuilder chainName(String chainName) {
        job.chainName = chainName;
        return this;
    }

    public ChunkBuilder linkRecord(SObject record) {
        return linkRecord(record?.Id);
    }

    public ChunkBuilder linkRecord(Id recordId) {
        job.linkRecords(new List<Id>{ recordId });
        return this;
    }

    public ChunkBuilder linkRecords(List<SObject> records) {
        job.linkRecords(QueueableManager.idsOf(records));
        return this;
    }

    public ChunkBuilder linkRecords(List<Id> recordIds) {
        job.linkRecords(recordIds);
        return this;
    }

    public ChunkBuilder linkRecords(Set<Id> recordIds) {
        job.linkRecords(recordIds == null ? null : new List<Id>(recordIds));
        return this;
    }

    public ChunkBuilder linkExternalRecord(String source, String objectName, String key) {
        job.linkExternalRecords(
            new List<Async.RecordLink>{ new Async.RecordLink(source, objectName, key) }
        );
        return this;
    }

    public ChunkBuilder linkExternalRecords(List<Async.RecordLink> links) {
        job.linkExternalRecords(links);
        return this;
    }

    public ChunkBuilder nextInChain() {
        if (job.priority != null) {
            throw new IllegalArgumentException(
                QueueableManager.ERROR_MESSAGE_PRIORITY_WITH_NEXT_IN_CHAIN
            );
        }
        job.nextInChain = true;
        return this;
    }

    public ChunkBuilder delay(Integer delay) {
        job.delay = delay;
        return this;
    }

    public ChunkBuilder delayBetweenChunks(Integer minutes) {
        this.delayBetweenChunks = minutes;
        return this;
    }

    public ChunkBuilder keepChunkPages() {
        this.keepPages = true;
        return this;
    }

    public ChunkBuilder retry(Integer maxRetries) {
        QueueableManager.assertValidMaxRetries(maxRetries);
        job.maxRetries = maxRetries;
        return this;
    }

    public ChunkBuilder restoreStateOnRetry() {
        job.restoreStateOnRetry = true;
        return this;
    }

    public ChunkBuilder restoreStateOnNextChunk() {
        job.restoreStateOnNextChunk = true;
        return this;
    }

    public ChunkBuilder backoff(Backoff backoff) {
        job.backoff = backoff;
        return this;
    }

    public ChunkBuilder retryOn(Type exceptionType) {
        return retryOn(new List<Type>{ exceptionType });
    }

    public ChunkBuilder retryOn(List<Type> exceptionTypes) {
        QueueableManager.addRetryOnTypes(job, exceptionTypes);
        return this;
    }

    public ChunkBuilder info(String key, String value) {
        job.info = job.info ?? new Map<String, String>();
        job.info.put(key, value);
        return this;
    }

    public ChunkBuilder info(Map<String, String> info) {
        job.info = job.info ?? new Map<String, String>();
        job.info.putAll(info);
        return this;
    }

    public ChunkBuilder mockId(String mockId) {
        job.mockId = mockId;
        return this;
    }

    public QueueableBuilder chain(QueueableJob nextJob) {
        return new QueueableBuilder(nextJob, chainRunOrKeepPreviousJob());
    }

    public ChunkBuilder chunk(ChunkJob nextChunkJob, ChunkSource nextSource) {
        return new ChunkBuilder(nextChunkJob, nextSource, chainRunOrKeepPreviousJob());
    }

    public SchedulableBuilder asSchedulable() {
        return new SchedulableBuilder(this);
    }

    public void prepareForSchedule() {
        QueueableManager.assertRunsOnASchedule(job, previousJob);
        source = source.sourceForSchedule();
    }

    public ChunkJob getJob() {
        return job;
    }

    public Integer getChunkSize() {
        return chunkSize;
    }

    public Async.Result chain() {
        Async.Result runResult = chainRun();
        return runResult ?? emptyRunResult();
    }

    public Async.Result enqueue() {
        Async.Result runResult = chainRun();
        if (runResult != null) {
            return QueueableManager.get().enqueue(runResult.job);
        }
        List<QueueableJob> alreadyChainedJobs = QueueableManager.get().getChain().getJobs();
        return alreadyChainedJobs.isEmpty()
            ? emptyRunResult()
            : QueueableManager.get().enqueue(alreadyChainedJobs[0]);
    }

    private Async.Result chainRunOrKeepPreviousJob() {
        return chainRun() ?? previousJob ?? emptyRunResult();
    }

    private Async.Result chainRun() {
        if (source.getNumRecords() == 0) {
            return null;
        }
        job.getRun()
            .configure(
                source.sourceForPages(),
                chunkSize,
                stopRemainingChunksOnFailure,
                delayBetweenChunks,
                keepPages
            );
        recordPageFailuresInsteadOfRethrowing();
        return QueueableManager.get().chain(job);
    }

    private void recordPageFailuresInsteadOfRethrowing() {
        job.continueOnJobExecuteFail = true;
    }

    private Async.Result emptyRunResult() {
        return new Async.Result((Id) null)
            .setQueueableChainState(
                new Async.QueueableChainState().setJobs(new List<QueueableJob>())
            );
    }
}
