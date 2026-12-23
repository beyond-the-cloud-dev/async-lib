---
name: async-lib-testing
description: Apex unit tests for jobs written with Async Lib (QueueableJob, ChunkJob, QueueableJob.Finalizer), using Test.startTest/stopTest, direct work() calls and AsyncMock. Use when writing or fixing @IsTest classes for async jobs, chains, retries, finalizers, chunk jobs or scheduled jobs, when simulating a failed job or a finalizer result, or when Test.stopTest() throws the job's exception, in a project that uses Async Lib (Async.queueable), from source or as the btcdev package. Not for writing the jobs (use async-lib-jobs).
---

# Async Lib: Testing Jobs

Call `work()` directly to test what a job does. Enqueue it between `Test.startTest()` and `Test.stopTest()` to test how it runs: chains, retries, dependencies and finalizers. `AsyncMock` controls the parts you can't create yourself, which are the contexts Salesforce passes to a job and the result a finalizer sees.

## Rules

1. Test the logic with a direct `work()` call. It needs no `Test.startTest()` and gives the exception straight to the test.
2. Test retries, `dependsOn`, `onFinalFailure` and finalizers with a real `enqueue()` between `Test.startTest()` and `Test.stopTest()`. The whole chain runs at `Test.stopTest()`.
3. An exception that leaves `work()` is thrown again by `Test.stopTest()`. When the test is about a failure, add `.continueOnJobExecuteFail()` or wrap `Test.stopTest()` in `try` / `catch`.
4. Register `AsyncMock` before the job is enqueued, and put the same `mockId` on the job or finalizer that should use it.
5. Don't mock a `ChunkSource`. Pass `ChunkSource.of(records)` instead of the query.
6. If the project uses the `btcdev` package, write `btcdev.AsyncMock` and `btcdev.Async`.

## Which test to write

| You test | How |
|---|---|
| What the job does with its data | `new MyJob(...).work()` |
| One page of a chunk job | `new MyChunkJob().work(records)` |
| A whole chunk run | `Async.chunk(new MyChunkJob(), ChunkSource.of(records))`, enqueued |
| Retry and `onFinalFailure` | A job that fails for real, enqueued |
| A finalizer after a failure | `AsyncMock.whenFinalizer(mockId).thenThrow(exception)` |
| The second job runs only after success | A chain, enqueued, then assert what the second job saved |
| Code that only enqueues a job | Enqueue it and assert what the job saved |

## Job logic

```apex
@IsTest
private class InvoiceExportJobTest {
    @IsTest
    static void marksOrderAsExported() {
        Account customer = new Account(Name = 'Acme');
        insert customer;
        Order orderRecord = new Order(AccountId = customer.Id, EffectiveDate = Date.today(), Status = 'Draft');
        insert orderRecord;

        new InvoiceExportJob(orderRecord.Id).work();

        Assert.areEqual('Exported', [SELECT Description FROM Order].Description, 'The job should mark the order.');
    }

    @IsTest
    static void createsTaskWhenExportFails() {
        Account customer = new Account(Name = 'Acme');
        insert customer;
        Order orderRecord = new Order(AccountId = customer.Id, EffectiveDate = Date.today(), Status = 'Draft');
        insert orderRecord;
        AsyncMock.whenQueueable('export').thenThrow(new CalloutException('ERP is down'));

        Test.startTest();
        Async.queueable(new InvoiceExportJob(orderRecord.Id)).mockId('export').continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        Assert.areEqual('ERP is down', [SELECT Description FROM Task].Description, 'A failed export should create a task.');
    }
}
```

`AsyncMock.whenQueueable(mockId).thenThrow(ex)` makes the job fail with that exception instead of running `work()`, so production code needs no test flag.

When the job is enqueued by a service, the test can't add `mockId` from outside. Set it in the service (`.mockId('InvoiceService.export')`), or use `AsyncMock.whenQueueableDefault()`, which applies to every job without its own mock.

## Retries

```apex
@IsTest
private class RetryPolicyTest {
    private class FailingJob extends QueueableJob implements Async.Retryable {
        public override void work() {
            throw new CalloutException('Service down');
        }

        public void resetBeforeRetry(Integer attempt) {
            // The job has no fields.
        }

        public override void onFinalFailure(Async.FailureContext ctx) {
            insert new Task(Subject = ctx.retryOutcome.name(), Description = String.valueOf(ctx.retryAttempt));
        }
    }

    @IsTest
    static void reportsOnceAfterAllRetries() {
        Test.startTest();
        Async.queueable(new FailingJob()).retry(2).continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        List<Task> tasks = [SELECT Subject, Description FROM Task];
        Assert.areEqual(1, tasks.size(), 'onFinalFailure should run once, not once per attempt.');
        Assert.areEqual('EXHAUSTED', tasks[0].Subject, 'All retries should be used.');
        Assert.areEqual('2', tasks[0].Description, 'The job should be retried twice.');
    }

    @IsTest
    static void doesNotRetryOtherExceptions() {
        Test.startTest();
        Async.queueable(new FailingJob()).retry(2).retryOn(DmlException.class).continueOnJobExecuteFail().enqueue();
        Test.stopTest();

        Assert.areEqual('NOT_RETRYABLE', [SELECT Subject FROM Task].Subject, 'A CalloutException should not be retried.');
    }
}
```

An exception thrown by `onFinalFailure` itself is swallowed and doesn't fail the test. Always assert what the method saved.

## Finalizers

```apex
@IsTest
private class ErrorTaskFinalizerTest {
    private class ErrorTaskFinalizer extends QueueableJob.Finalizer {
        public override void work() {
            if (this.finalizerCtx.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
                insert new Task(Subject = this.finalizerCtx.getException().getMessage());
            }
        }
    }

    private class ImportJob extends QueueableJob {
        public override void work() {
            Async.queueable(new ErrorTaskFinalizer()).mockId('import-finalizer').attachFinalizer();
        }
    }

    @IsTest
    static void createsTaskWhenJobFails() {
        AsyncMock.whenFinalizer('import-finalizer').thenThrow(new DmlException('Import failed'));

        Test.startTest();
        Async.queueable(new ImportJob()).enqueue();
        Test.stopTest();

        Assert.areEqual('Import failed', [SELECT Subject FROM Task].Subject, 'The finalizer should log the error.');
    }

    @IsTest
    static void doesNothingWhenJobSucceeds() {
        ErrorTaskFinalizer finalizer = new ErrorTaskFinalizer();
        finalizer.finalizerCtx = new AsyncMock.MockFinalizerContext().setResult(ParentJobResult.SUCCESS);

        finalizer.work();

        Assert.areEqual(0, [SELECT COUNT() FROM Task], 'No task should be created after success.');
    }
}
```

The `mockId` of a finalizer mock goes on the finalizer, not on the job that attaches it.

## Chunk jobs

```apex
@IsTest
private class AccountRatingJobTest {
    @IsTest
    static void ratesEveryPage() {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 5; i++) {
            accounts.add(new Account(Name = 'Account ' + i, AnnualRevenue = 2000000));
        }
        insert accounts;

        Test.startTest();
        Async.chunk(new AccountRatingJob(), ChunkSource.of(accounts)).chunkSize(2).enqueue();
        Test.stopTest();

        Assert.areEqual(5, [SELECT COUNT() FROM Account WHERE Rating = 'Hot'], 'All three pages should be processed.');
    }
}
```

- `ChunkSource.of(records)` doesn't run the production query. Add one test that uses the real `ChunkSource.query(...)`, so a wrong field or filter can't slip through.
- Let the caller pass the `ChunkSource` to the service method, so tests can replace it.
- Each page takes one entry from the mock queue. `.thenReturn(new AsyncMock.MockQueueableContext()).thenThrow(ex)` lets page one succeed and page two fail.

## Settings and result rows

Inject custom metadata instead of deploying test records:

```apex
AsyncMock.jobSettings(
    new List<QueueableJobSetting__mdt>{
        new QueueableJobSetting__mdt(QueueableJobName__c = 'All', CreateResult__c = true)
    }
);
```

Then query the result after `Test.stopTest()`:

```apex
Assert.areEqual('COMPLETED', [SELECT Status__c FROM AsyncResult__c WITH SYSTEM_MODE].Status__c, 'The job should finish.');
```

Keep `WITH SYSTEM_MODE`. In classes on API version 67.0 and later queries run in user mode, and a test user without the `AsyncResultAccess` permission set gets `No such column 'Status__c'`.

To prove that nothing was chained and forgotten, assert `Async.getCurrentQueueableChainState().jobs.isEmpty()` before `Test.stopTest()`.

## Common mistakes

| Symptom | Cause | Fix |
|---|---|---|
| `Test.stopTest()` throws the job's exception | The job failed and nothing caught it | `.continueOnJobExecuteFail()`, or `try` / `catch` around `Test.stopTest()` |
| A mock has no effect | It was registered after `enqueue()`, or the `mockId` doesn't match | Register it first, and use the same `mockId` |
| A finalizer mock has no effect | The `mockId` is on the parent job | Put it on the finalizer |
| No `AsyncResult__c` rows | Result rows are off by default | `AsyncMock.jobSettings(...)` with `CreateResult__c = true` |
| `No such column 'Status__c' on entity 'AsyncResult__c'` | The query runs in user mode, and the user has no access to the field | Add `WITH SYSTEM_MODE` |
| The chained job never runs in the test | The code calls only `.chain()` | Call `.enqueue()` in the entry point |
| No `AsyncSchedule__c` row after `schedule()` | `TrackSchedules__c` is off, or the row isn't written yet | `AsyncMock.jobSettings(...)` with `TrackSchedules__c = 'Yes'`, then `Test.getEventBus().deliver()` before the query |
| `Test.stopTest()` throws an error that names a job which never ran | The next job of the chain couldn't be enqueued, for example a `delay()` over 10 minutes | Fix the job's options, or add `.continueOnJobEnqueueFail()` and assert its row reads `FAILED` |
| `Invalid conversion from runtime type ... to Datetime` in the debug log | Expected. The library reads the class name this way | Ignore it |
