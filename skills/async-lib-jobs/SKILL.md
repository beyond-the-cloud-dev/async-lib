---
name: async-lib-jobs
description: Asynchronous Apex written with Async Lib (Async.cls), covering queueable jobs and chains, retries with backoff, dependencies between jobs, finalizers, chunk jobs that page over many records, batches and scheduled jobs. Use when writing, changing or reviewing a Queueable, @future method, Batchable or Schedulable, calling System.enqueueJob, Database.executeBatch or System.schedule, moving callouts or slow work out of a transaction, or retrying a failed job, in a project that uses Async Lib (Async.queueable), from source or as the btcdev package. Not for test classes (use async-lib-testing).
---

# Async Lib: Jobs

A job is a class that extends `QueueableJob` and puts its logic in `work()`. `Async.queueable(new MyJob()).enqueue()` starts it. Jobs run one after another in a chain, and the library takes care of the 50-enqueue limit, retries and finalizers.

## Rules

1. Extend `QueueableJob` and override `work()`. Don't implement `Queueable`, don't use `@future`, and don't call `System.enqueueJob`.
2. Pick the entry point with the table below. For new work over many records use `Async.chunk`, not a batch.
3. A job with `.retry(n)` must say what happens to its fields between attempts, and every `ChunkJob` must say it between pages. See [State between runs](#state-between-runs). Without an answer, `enqueue()` and `chain()` throw.
4. `chain()` only adds a job. Something has to call `enqueue()` before the transaction ends, or the chained jobs are lost without an error.
5. A failed job does not stop the chain. If a job needs the previous one to succeed, add `.dependsOn(Async.afterPrevious().succeeded())`.
6. Add `implements Database.AllowsCallouts` to every job that makes a callout.
7. Pass Ids or small values to the constructor and query fresh records in `work()`. Data passed in can be stale by the time the job runs.
8. If Async Lib is installed as the `btcdev` package (existing code calls `btcdev.Async`, or `sf package installed list` shows Async Lib), prefix every class with `btcdev.` and every object and field with `btcdev__`. Read [references/configuration.md](references/configuration.md) first, because a few features need extra classes there.

## Choose the entry point

| You need to | Use |
|---|---|
| Run one job, or start a chain | `Async.queueable(job)` |
| Process many records, page by page | `Async.chunk(job, source)` |
| Run something on a schedule | `Async.queueable(job).asSchedulable()` |
| Process many records on a schedule | `Async.chunk(job, source).asSchedulable()` |
| Start an existing `Database.Batchable` | `Async.batchable(batch).scopeSize(200).execute()` |
| Schedule an existing `Schedulable` | `Async.schedulable(job)` |
| React to the result of the current job | A finalizer with `.attachFinalizer()`, called inside `work()` |

Write a new batch only for managed sharing recalculation, for a scope that isn't a record query, or for more than 100 million cursor rows a day.

## A job with retry

```apex
public with sharing class AccountSyncJob extends QueueableJob implements Async.Retryable, Database.AllowsCallouts {
    private Set<Id> accountIds;

    public AccountSyncJob(Set<Id> accountIds) {
        this.accountIds = accountIds;
    }

    public override void work() {
        List<Account> accounts = [SELECT Id, Name FROM Account WHERE Id IN :this.accountIds];

        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:ERP/api/accounts');
        request.setMethod('POST');
        request.setBody(JSON.serialize(accounts));

        HttpResponse response = new Http().send(request);

        if (response.getStatusCode() >= 500) {
            throw new CalloutException('ERP returned ' + response.getStatusCode());
        }
    }

    public void resetBeforeRetry(Integer attempt) {
        // Nothing to reset: the job changes none of its fields.
    }
}
```

```apex
Async.queueable(new AccountSyncJob(accountIds))
    .retry(3)
    .backoff(Backoff.exponential(1))
    .retryOn(CalloutException.class)
    .enqueue();
```

- `retry(n)` is the number of attempts after the first one, from 0 to 10. Backoff is in minutes and stops at 10.
- `retryOn(...)` limits retries to the exception types you list. Override `Boolean isRetryable(Exception ex)` to decide per exception. Both must agree for a retry to happen.
- Retry only work that is safe to repeat. An earlier attempt may already have reached the other system.
- A governor limit error arrives as `System.AsyncException`, so `retryOn(LimitException.class)` never matches it.
- Inside a `QueueableJob` subclass write `Async.Backoff.exponential(1)`. There the short `Backoff.exponential(1)` doesn't compile, because the inherited `backoff` field hides the type.

## State between runs

The same job object runs again on a retry and on the next page, with whatever its fields hold. Give one answer per row:

| The job | In the class | Or on the builder |
|---|---|---|
| Uses `.retry(n)` | `implements Async.Retryable`, method `resetBeforeRetry(Integer attempt)` | `.restoreStateOnRetry()` |
| Is a `ChunkJob` | `implements Async.ChunkResettable`, method `resetBeforeNextChunk(Integer pageNumber)` | `.restoreStateOnNextChunk()` |

- Prefer the interface. An empty method body is a valid answer and means "keep the fields as they are".
- Clear lists and counters that `work()` fills, or a retry adds the same items again.
- A `ChunkJob` with `.retry(n)` needs both answers. A `QueueableJob` without retry needs none.

## Chains

```apex
Async.queueable(new ExtractOrdersJob())
    .chain(new LoadOrdersJob())
        .dependsOn(Async.afterPrevious().succeeded())
    .chain(new NotifyOwnersJob())
        .dependsOn(Async.afterPrevious().finished())
    .enqueue();
```

- Builder methods apply to the job added last, so `.retry(2)` after `.chain(new LoadOrdersJob())` sets the retry of `LoadOrdersJob`.
- The outcomes are `.succeeded()`, `.failed()` and `.finished()`. To depend on a job that isn't the previous one, keep its result: `Async.Result first = Async.queueable(job).chain();`, then `.dependsOn(Async.after(first).succeeded())`.
- Jobs run in the order they were chained. `priority(n)` changes that, and the lowest number runs first.
- When several services add work in one transaction, each calls `.chain()` and the entry point ends with `Async.queueable().enqueue()`. That call does nothing when no job is waiting.
- Two `enqueue()` calls in a normal transaction start two chains that run in parallel.
- A chain ends when its next job can't be enqueued, for example with a `delay()` over 10 minutes. Add `.continueOnJobEnqueueFail()` to go on without it. That job is recorded as `FAILED`, but it never ran: `onFinalFailure` isn't called for it, and every job that depends on it is skipped.

### Inside a running job

- `Async.queueable(next).chain()` or `.enqueue()` in `work()` adds the job to the running chain. Add `.nextInChain()` to run it right after the current job.
- If the attempt fails, the jobs it chained are discarded, and so are its `Async.stopChain()` and `Async.skipJob(...)` calls. To stop the chain because of a failure, call `Async.stopChain()` in `onFinalFailure` or in a finalizer.
- `.continueOnJobExecuteFail()` catches the exception and commits what the job saved so far. `.rollbackOnJobExecuteFail()` catches it and rolls the job's DML back. With neither, Salesforce rolls the job back and marks it as failed. The chain goes on in all three cases.

## Reacting to a failure

Override `onFinalFailure`. It runs once, after the last attempt:

```apex
public with sharing class InvoiceExportJob extends QueueableJob {
    private Id orderId;

    public InvoiceExportJob(Id orderId) {
        this.orderId = orderId;
    }

    public override void work() {
        Order orderRecord = [SELECT Id, Status FROM Order WHERE Id = :this.orderId];
        orderRecord.Description = 'Exported';
        update orderRecord;
    }

    public override void onFinalFailure(Async.FailureContext ctx) {
        insert new Task(
            Subject = 'Invoice export failed',
            Description = ctx.failure.message,
            WhatId = this.orderId
        );
    }
}
```

`ctx.retryOutcome` is `NOT_CONFIGURED`, `NOT_RETRYABLE` or `EXHAUSTED`. Keep the method short and don't let it throw: an exception in it is swallowed.

The method works on the chain of the job that failed. `Async.stopChain()` and `Async.skipJob(customJobId)` skip the jobs still waiting, and `Async.queueable(new CompensationJob()).enqueue()` adds a job to that chain. With `.nextInChain()` it runs right after the failed job. Don't call `System.enqueueJob` there.

For work that must run after both success and failure, attach a finalizer inside `work()`, before the code that can fail:

```apex
public with sharing class ImportCleanupFinalizer extends QueueableJob.Finalizer {
    public override void work() {
        if (this.finalizerCtx.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
            Async.stopChain();
        }
    }
}
```

```apex
Async.queueable(new ImportCleanupFinalizer()).attachFinalizer();
```

## Many records: chunk jobs

```apex
public with sharing class AccountRatingJob extends ChunkJob implements Async.ChunkResettable {
    public override void work(List<SObject> page) {
        List<Account> accounts = (List<Account>) page;

        for (Account accountRecord : accounts) {
            accountRecord.Rating = accountRecord.AnnualRevenue > 1000000 ? 'Hot' : 'Cold';
        }

        update accounts;
    }

    public void resetBeforeNextChunk(Integer pageNumber) {
        // Nothing to reset between pages.
    }
}
```

```apex
Async.chunk(new AccountRatingJob(), ChunkSource.query('SELECT Id, AnnualRevenue FROM Account WHERE Rating = NULL'))
    .chunkSize(200)
    .enqueue();
```

- Each page is its own transaction with its own limits. Pages run one after another, not in parallel.
- Sources: `ChunkSource.query(soql)`, with binds and an `AccessLevel` when needed, `ChunkSource.of(records)` and `ChunkSource.ofIds(ids)`. The query runs in system mode unless you pass `AccessLevel.USER_MODE`.
- A failed page does not end the run. Add `.stopRemainingChunksOnFailure()` when the next pages depend on it.
- Never join user input into the query text. Pass it as a bind: `ChunkSource.query(soql, new Map<String, Object>{ 'status' => status })`.
- Fields keep their value from page to page, so a running total is just a field on the job.

## Schedule

```apex
Async.queueable(new NightlyCleanupJob())
    .asSchedulable()
    .name('Nightly cleanup')
    .cronExpression(new CronBuilder().everyDay(2, 0))
    .skipWhenAlreadyScheduled()
    .schedule();
```

A schedule runs one job. `schedule()` throws for a builder with more than one job or with `dependsOn(...)`, so schedule a job that builds the chain in `work()`.

A chunk run is scheduled the same way:

```apex
Async.chunk(new AccountRatingJob(), ChunkSource.query('SELECT Id, AnnualRevenue FROM Account WHERE LastModifiedDate = YESTERDAY'))
    .chunkSize(200)
    .asSchedulable()
    .name('Nightly rating')
    .cronExpression(new CronBuilder().everyDay(3, 0))
    .schedule();
```

The query runs again on every run, but its bind values stay as they were when you scheduled it. Use a date literal such as `YESTERDAY`, not `Date.today()` in a bind. `ChunkSource.ofIds(ids)` runs the same Ids every time. `ChunkSource.of(records)` can't be scheduled.

`name(...)` is required. `CronBuilder` also has `everyHour(minute)`, `everyXHours(x, minute)`, `everyXDays(x, hour, minute)`, `everyMonth(day, hour, minute)` and `buildForEveryXMinutes(x)`, which returns a list and schedules one job per entry.

## More options

Read [references/configuration.md](references/configuration.md) for settings without code changes (`QueueableJobSetting__mdt`), result rows (`AsyncResult__c`), the list of scheduled jobs (`AsyncSchedule__c`), running failed jobs again, the record page timeline, recording failed batch scopes and the packaged install.

## Common mistakes

| Mistake | Fix |
|---|---|
| `System.enqueueJob(...)` inside `work()` | `Async.queueable(...).chain()`. A running job has only one enqueue, and the chain already uses it |
| `.retry(3)` on a job without `Async.Retryable` | Implement it, or call `.restoreStateOnRetry()` |
| `extends ChunkJob` without `Async.ChunkResettable` | Implement it, or call `.restoreStateOnNextChunk()` |
| `.chain()` as the last call | End the entry point with `.enqueue()` or `Async.queueable().enqueue()` |
| `.delay(...)` together with `.asyncOptions(...)` | Use one of them. `delay` takes 0 to 10 minutes |
| `Backoff.fixed(1)` inside a job class | `Async.Backoff.fixed(1)` |
| `.enqueue()` on a class that extends `QueueableJob.Finalizer` | `.attachFinalizer()` inside `work()` |
| Counting enqueues to stay under 50 | Remove it. The chain switches to a scheduled starter by itself |
| Restarting a chain by hand after many failed jobs | Remove it. At its sixth failed run the chain pauses for a minute or two, then goes on from a scheduled starter |
| Looking for an `AsyncResult__c` row that isn't there | Rows are off by default. Turn on `CreateResult__c` or `TrackJobProgress__c` |
