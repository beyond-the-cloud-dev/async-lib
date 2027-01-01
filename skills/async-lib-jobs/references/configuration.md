# Async Lib: Configuration, Results and Packaged Install

- [Settings in custom metadata](#settings-in-custom-metadata)
- [Result rows](#result-rows)
- [Scheduled jobs](#scheduled-jobs)
- [Running failed jobs again](#running-failed-jobs-again)
- [Record page timeline](#record-page-timeline)
- [Failed batch scopes](#failed-batch-scopes)
- [Org-wide logger](#org-wide-logger)
- [Packaged install](#packaged-install)

## Settings in custom metadata

`QueueableJobSetting__mdt` changes how jobs behave without a code change. The record whose `QueueableJobName__c` is `All` applies to every job. A record named after a class applies to that class. The library ships neither: the org creates `All` itself, so an upgrade never resets it.

| Field | Effect |
|---|---|
| `IsDisabled__c` | The job is skipped |
| `CreateResult__c` | Writes an `AsyncResult__c` row for every job |
| `TrackJobProgress__c` (`Yes` / `No`) | Writes the row at enqueue and updates it when the job ends |
| `MaxRetries__c` | Default number of retries, 0 to 10. Applies only to jobs that say how their state resets |
| `BackoffStrategy__c` | `FIXED`, `EXPONENTIAL` or `EXPONENTIAL_JITTER` |
| `BackoffBaseMinutes__c` | Base delay for the strategy |
| `RetryableExceptions__c` | Exception type names, separated by commas |
| `LoggerClass__c` | Class that receives job events for the whole org |
| `StoreJobPayload__c` (`Yes` / `No`) | Stores the job so that it can be run again |
| `JobSerializerClass__c` | Packaged install only, see below |
| `MaxRecordLinks__c` | Links stored per job, at most 5000 |
| `TrackSchedules__c` (`Yes` / `No`) | Writes an `AsyncSchedule__c` row for every scheduled job. Off by default |

## Result rows

`AsyncResult__c` holds one row per job, written after its last attempt. No row is written unless `CreateResult__c` or `TrackJobProgress__c` is on, a payload is stored, or the job is linked to a record.

- `Status__c`: `ENQUEUED`, `COMPLETED`, `FAILED`, `SKIPPED_DEPENDENCY`, `SKIPPED_CHAIN_STOPPED`, `SKIPPED_CHUNK_STOPPED`, `SKIPPED_EXPLICIT`, `SKIPPED_DISABLED`, `FRAMEWORK_ERROR`.
- `ExceptionType__c`, `ExceptionMessage__c` and `RetryHistory__c` say what went wrong. `RetryHistory__c` also lists configuration warnings.
- Readers need the `AsyncResultAccess` permission set. It shows every result in the org.
- Rows are never deleted on their own. Schedule `AsyncResultCleanupBatch` with `failedOlderThanDays(n)`, `othersOlderThanDays(n)` or both. `preview()` on the same object deletes nothing and returns the counts: `failed`, `others` and `orphanSchedules`.
- `CronTriggerId__c` is the schedule whose run wrote the row.

## Scheduled jobs

`CronTrigger` doesn't say what a scheduled job runs. With `TrackSchedules__c` set to `Yes`, every job scheduled through Async Lib gets one `AsyncSchedule__c` row: `CronTriggerId__c`, `JobType__c` (`QUEUEABLE`, `CHUNK`, `BATCHABLE` or `SCHEDULABLE`), `ClassName__c`, `ScopeSize__c` and `LastRunId__c`, the latest run.

- The row is written a moment after `schedule()`, in another transaction. In a test, call `Test.getEventBus().deliver()` before reading it.
- A row doesn't prove the job is still scheduled. Start from `CronTrigger` and join on `CronTriggerId__c`.
- Readers need the `AsyncResultAccess` permission set.

## Running failed jobs again

With `StoreJobPayload__c` set to `Yes`, `Async.requeue(resultId)` or `Async.requeue(resultIds)` runs the jobs again in their chain order. It returns `Async.RequeueSummary` with `requeued` and `skipReasonByResultId`.

The payload is the job as it was when it was enqueued, rebuilt by the class as it is now. If the fix renamed a field of the job or changed what it means, enqueue a new job instead. The payload can hold business data, so check who has the `AsyncResultAccess` permission set first.

## Record page timeline

```apex
Async.queueable(new ReserveStockJob(orderId))
    .name('Reserve stock')
    .chainName('Order fulfilment')
    .linkRecord(orderId)
    .enqueue();
```

`linkRecord` and `linkRecords` connect the job with records, and the **Async Jobs** component on the record page lists them. For records found while the job runs, call `Async.linkRecord(...)` inside `work()`. For a record in another system use `linkExternalRecord(source, objectName, key)`.

## Failed batch scopes

A batch that implements `Database.RaisesPlatformEvents` gets one `AsyncResult__c` row per failed scope when `CreateResult__c` is on. After the fix, run only the failed records again:

```apex
Id jobId = Async.batchable(new AccountSyncBatch()).scopeSize(200).execute().salesforceJobId;

// later
Async.requeueBatchFailures(new AccountSyncBatch(), jobId, new List<SObjectField>{ Account.Name });
```

The third argument is required and lists the fields that `execute()` reads, because a failure stores only Ids. It does not call `finish()`. Batches have no retry, finalizer or chain. Use a `ChunkJob` when you need them.

## Org-wide logger

```apex
global class AsyncJobLogger implements Async.OnJobFailed {
    public void onJobFailed(Async.FailureContext ctx) {
        System.debug(LoggingLevel.ERROR, ctx.className + ' failed: ' + ctx.failure.message);
    }
}
```

Set `LoggerClass__c` to `AsyncJobLogger` on the `All` record. The other interfaces are `Async.OnJobEnqueued`, `Async.OnJobSucceeded` and `Async.OnRetryEnqueued`. Only log there. Don't enqueue work.

## Packaged install

The `btcdev` package can't serialize your classes or find a `public` one by name, so some features need a class in your own code. Deploy `ApexFluentlyNamespaceBoundaryBridge` from [`extras/classes`](https://github.com/beyond-the-cloud-dev/async-lib/tree/main/extras/classes) once, unchanged. It is `global` and has a `query` action that can run SOQL in system mode, so tell the user what it is. An org that still has `BaseQueueableJob`, `BaseChunkJob` or `AsyncJobSerializer` from before 3.3.0 can keep them. Do not write new ones.

| Feature | What it needs |
|---|---|
| Enqueue, chains, finalizers, retry, backoff, `dependsOn`, `Async.Retryable`, `Async.ChunkResettable` | Only the `btcdev.` prefix |
| `deepClone()`, `restoreStateOnRetry()` | The bridge |
| `restoreStateOnNextChunk()` | The bridge |
| `Async.requeue(...)` | The bridge, `JobSerializerClass__c` empty |
| `LoggerClass__c` | The bridge, then the logger can be `public`; without it the class is `global` |
| `TrackSchedules__c`, `AsyncSchedule__c` | Only the prefix |
