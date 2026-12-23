# Queueable API

Apex classes `QueueableBuilder.cls`, `QueueableManager.cls`, and
`QueueableJob.cls`.

New to async jobs? See
[Standard Apex vs Async Lib](/introduction/standard-apex-vs-async-lib#queueable)
for how this maps to a plain `Queueable`. For testing patterns and best
practices, see [Testing Async Jobs](/features/testing-async-jobs).

**Common QueueableJob class example:**

Extend `QueueableJob` and put your logic in `work()` instead of implementing
`Queueable.execute()`.

```apex
public class AccountProcessorJob extends QueueableJob {
  private List<Id> accountIds;

  public AccountProcessorJob(List<Id> accountIds) {
    this.accountIds = accountIds;
  }

  public override void work() {
    List<Account> accounts = [SELECT Id, Name FROM Account WHERE Id IN :accountIds];
    for (Account acc : accounts) {
      acc.Description = 'Processed';
    }
    update accounts;
  }
}
```

**Common Queueable example:**

```apex
Async.Result result = Async.queueable(new AccountProcessorJob(accountIds))
	.priority(5)
	.delay(2)
	.continueOnJobExecuteFail()
	.enqueue();
```

Returns `result.customJobId` containing AccountProcessorJob's unique Custom Job
Id.

**Common Finalizer class example:**

A finalizer runs after the job completes, whether it succeeded or threw. Extend
`QueueableJob.Finalizer` and read the outcome from the `FinalizerContext`.

```apex
public class ProcessorFinalizer extends QueueableJob.Finalizer {
  public override void work() {
    FinalizerContext finalizerCtx = Async.getQueueableJobContext().finalizerCtx;
    if (finalizerCtx.getResult() == ParentJobResult.SUCCESS) {
      System.debug('Job succeeded');
    } else {
      System.debug('Job failed: ' + finalizerCtx.getException().getMessage());
    }
  }
}
```

::: info Expected exception in debug logs

Seeing `Invalid conversion from runtime type ... to Datetime` in your logs?
That exception is thrown and caught on purpose by the framework and is
harmless. See
[Expected Exceptions in Debug Logs](/explanations/expected-exceptions-in-debug-logs).

:::

## Callouts

Add `implements Database.AllowsCallouts` to any job that calls out. This is the
standard Salesforce marker interface, the same one you put on any `Queueable`, not
an Async Lib invention.

It works on every job type, on `QueueableJob`, on `ChunkJob`, on a finalizer, and on
the base classes used for [packaged installs](/explanations/deep-clone-in-packages).

```apex
public class SyncJob extends QueueableJob implements Database.AllowsCallouts {
    public override void work() {
        HttpResponse response = new Http().send(request);
    }
}
```

Callout capability survives cloning, so a retried job and every chunk page can
still call out. The copy is always the same concrete class.

::: tip QueueableJob.AllowsCallouts

`extends QueueableJob.AllowsCallouts` is the pre-3.0 form and still works. It is
an empty class that does nothing but implement `Database.AllowsCallouts` for you.

Prefer the marker on new code. A job can only extend one class, so the marker
composes with whatever base your job already needs, while the base class does not.
`QueueableJob.Finalizer` is different and stays a base class, because the framework
tests for that type rather than for a capability.

:::

## Methods

The following are methods for using Async with Queueable jobs:

[**INIT**](#init)

- [`queueable(QueueableJob job)`](#queueable)
- [`queueable()`](#queueable-no-args)

[**Build**](#build)

- [`asyncOptions(AsyncOptions asyncOptions)`](#asyncoptions)
- [`delay(Integer delay)`](#delay)
- [`priority(Integer priority)`](#priority)
- [`continueOnJobEnqueueFail()`](#continueonjobenqueuefail)
- [`continueOnJobExecuteFail()`](#continueonjobexecutefail)
- [`rollbackOnJobExecuteFail()`](#rollbackonjobexecutefail)
- [`retry(Integer maxRetries)`](#retry)
- [`backoff(Backoff backoff)`](#backoff)
- [`retryOn(Type exceptionType)`](#retryon)
- [`dependsOn(Async.Dependency dependency)`](#dependson)
- [`deepClone()`](#deepclone)
- [`restoreStateOnRetry()`](#restorestateonretry)
- [`info(String key, String value)`](#info)
- [`chain()`](#chain)
- [`chain(QueueableJob job)`](#chain-next-job)
- [`asSchedulable()`](#asschedulable)
- [`mockId(String mockId)`](#mockid)

[**Execute**](#execute)

- [`enqueue()`](#enqueue)
- [`attachFinalizer()`](#attachfinalizer)

[**Context**](#context)

- [`getQueueableJobContext()`](#getqueueablejobcontext)
- [`getQueueableChainSchedulableId()`](#getqueueablechainschedulableid)
- [`getCurrentQueueableChainState()`](#getcurrentqueueablechainstate)

[**Chain control**](#chain-control)

- [`Async.stopChain()`](#stopchain)
- [`Async.skipJob(String customJobId)`](#skipjob)

[**Override hooks**](#override-hooks) — methods you override on your
`QueueableJob` subclass (not fluent builder calls)

- [`isRetryable(Exception ex)`](#isretryable)
- [`resetBeforeRetry(Integer attempt)`](#resetbeforeretry) — `Async.Retryable`
- [`resetBeforeNextChunk(Integer pageNumber)`](#resetbeforenextchunk) — `Async.ChunkResettable`
- [`onFinalFailure(Async.FailureContext failureCtx)`](#onfinalfailure)
- [`onJobEnqueued` / `onJobSucceeded` / `onJobFailed` / `onRetryEnqueued`](#lifecycle-events)
- ~~[`resetForRetry()`](#resetforretry)~~ <Badge type="danger" text="DEPRECATED - never called" />

### INIT

#### queueable

Constructs a new QueueableBuilder instance with the specified queueable job.

**Signature**

```apex
Async queueable(QueueableJob job);
```

**Example**

```apex
Async.queueable(new MyQueueableJob());
```

#### queueable (no args) {#queueable-no-args}

Constructs an empty QueueableBuilder so jobs can be added incrementally via
`chain(QueueableJob)`. Useful when the number of jobs to enqueue depends on
runtime conditions.

`enqueue()` on an empty builder starts whatever was chained earlier in the
transaction, by this builder or by any other code. If nothing is waiting it does
nothing. That makes `Async.queueable().enqueue()` a safe last line for an entry
point whose services each call `chain()`. See
[Chaining Across Services](/explanations/chaining-across-services).

**Signature**

```apex
QueueableBuilder queueable();
```

**Example**

```apex
QueueableBuilder builder = Async.queueable();
if (needsJob1) {
	builder.chain(new Job1());
}
if (needsJob2) {
	builder.chain(new Job2());
}
if (needsJob3) {
	builder.chain(new Job3());
}
// Starts everything chained in this transaction; does nothing if there is nothing.
builder.enqueue();
```

### Build

#### asyncOptions

Sets AsyncOptions for the queueable job. Cannot be used with delay().

**Signature**

```apex
QueueableBuilder asyncOptions(AsyncOptions asyncOptions);
```

**Example**

```apex
AsyncOptions options = new AsyncOptions();
Async.queueable(new MyQueueableJob())
	.asyncOptions(options);
```

#### delay

Sets a delay in minutes before the job executes. Cannot be used with
asyncOptions().

The delay starts when the job is enqueued. For a job later in a chain, that is
when the job before it finishes, not when the chain was enqueued. The
[Job Timeline](/features/job-timeline#delayed-jobs) shows the delay, and the
clock time once it is known.

**Signature**

```apex
QueueableBuilder delay(Integer delay);
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.delay(5);  // Execute 5 minutes after it is enqueued
```

#### priority

Sets the priority for the queueable job. Lower numbers = higher priority.

**Signature**

```apex
QueueableBuilder priority(Integer priority);
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.priority(1);  // High priority
```

#### continueOnJobEnqueueFail

Allows the job chain to continue even if this job fails to enqueue.

The job that could not be enqueued is recorded as `FAILED`, with the reason in
`ExceptionMessage__c`. It never ran, so `onFinalFailure` and `onJobFailed` are
not called for it, and every job that depends on it is skipped as
`SKIPPED_DEPENDENCY`, whatever outcome it asked for. Without this flag the chain
ends there. See
[When Async Lib itself fails](/explanations/failures-and-the-chain#when-async-lib-itself-fails).

**Signature**

```apex
QueueableBuilder continueOnJobEnqueueFail();
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.continueOnJobEnqueueFail();
```

#### continueOnJobExecuteFail

Controls what happens to **this job's own work** when `work()` throws. It does
**not** control the chain. Jobs that were already in the chain still run, because
chain progression is driven by the finalizer, which always fires. To stop or
branch the chain on failure, use [`dependsOn(...)`](#dependson).

- **Without it (default):** the exception propagates, so the platform rolls back
  this job's DML and the `AsyncApexJob` is marked **Failed**.
- **With it:** the exception is caught, so the partial DML this job did before
  the failure is **committed** and the `AsyncApexJob` is marked **Completed**.

This flag also decides the fate of anything the job chained inside `work()`.
Without it the transaction rolls back and those jobs are discarded; with it the
transaction commits and they run. See
[What a Failed Job Does to the Chain](/explanations/failures-and-the-chain).

In both cases the job is still recorded as failed for
[`dependsOn(...)`](#dependson) outcome checks, and any [`retry(...)`](#retry)
still applies.

**Signature**

```apex
QueueableBuilder continueOnJobExecuteFail();
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.continueOnJobExecuteFail();
```

#### rollbackOnJobExecuteFail

If `work()` throws, rolls this job's DML back to a savepoint taken before it
ran. Like [`continueOnJobExecuteFail()`](#continueonjobexecutefail) it handles
the failure (the exception is not re-thrown), so the chain keeps going. The
difference is that the partial DML is **discarded** instead of committed. You do
not need to also set `continueOnJobExecuteFail()`.

Because the job's work is discarded, so is anything it chained inside `work()`.
Note that the `AsyncApexJob` reads **Completed** here while those jobs are gone;
the `AsyncResult__c` row is the one that says `FAILED`. See
[What a Failed Job Does to the Chain](/explanations/failures-and-the-chain).

**Signature**

```apex
QueueableBuilder rollbackOnJobExecuteFail();
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.rollbackOnJobExecuteFail();
```

#### retry

Opts the job into automatic retry on execution failure. `maxRetries` is the
number of retries **after** the first run (so `retry(3)` runs the job up to 4
times total). Retry is **off by default**, so without this call a failed job is
never retried. `maxRetries` must not exceed the framework safety limit of `10`.
Passing a higher value to `retry(...)` throws. Configuring one on
`QueueableJobSetting__mdt` clamps to the limit and records why, because a
Custom Metadata mistake must never stop an org's jobs from running. See
[Configuration Safety](/features/configuration-safety).

On each failed attempt the framework re-enqueues a fresh clone of the job with
an incremented attempt counter. Jobs the failed attempt chained, and any
`stopChain()` or `skipJob(...)` it called, do not reach the next attempt (see
[What a Failed Job Does to the Chain](/explanations/failures-and-the-chain)).
By default **every** exception is retried.
Narrow retries to the failures worth re-running with the coarse type filter
[`retryOn(...)`](#retryon) and/or the fine-grained
[`isRetryable(Exception)`](#isretryable) override — when both are present,
**both must pass** (see [`retryOn`](#retryon)). Retry composes with
`continueOnJobExecuteFail`: once retries are exhausted the chain behaves exactly
as it would for a non-retry job.

Retry is built on the finalizer, so it also covers **uncatchable** failures
(e.g. governor `LimitException`) that no `try/catch` can see: the finalizer runs
in a fresh transaction, classifies the failure from
`FinalizerContext.getException()`, and re-enqueues if eligible. Note that an
uncatchable failure rolls back the whole transaction automatically — your
`rollbackOnJobExecuteFail` / `continueOnJobExecuteFail` flags do not run in that
case because there is no catch.

When the job exhausts its retries, the per-attempt history (attempt number,
exception, computed delay) is aggregated into `AsyncResult__c.RetryHistory__c`
(when result creation is enabled via
`QueueableJobSetting__mdt.CreateResult__c`).

::: tip Idempotency

A retried job re-runs `work()`, so make retried jobs idempotent. State the
previous attempt accumulated is carried into the next one, and
[`deepClone()`](#deepclone) does **not** clear it, because the clone is taken
after `work()` already mutated the job.

Async Lib will not let you leave this undecided. `retry(n)` requires either
[`resetBeforeRetry(Integer)`](#resetbeforeretry) via `Async.Retryable`, or
[`restoreStateOnRetry()`](#restorestateonretry) to replay the job from the state
it had at enqueue. See
[Job State Between Runs](/explanations/job-state-between-runs).

:::

**Signature**

```apex
QueueableBuilder retry(Integer maxRetries);
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.retry(3)
	.enqueue();
```

This enqueues only if `MyQueueableJob` implements `Async.Retryable`, or the call
adds `.restoreStateOnRetry()`. With neither, `enqueue()` throws. The same holds
for every `retry(...)` example on this page.

#### backoff

Sets the delay strategy between retries. Salesforce caps delayed enqueue at **10
integer minutes**, so every strategy is expressed in minutes and clamped to
`[0, 10]`. Without a backoff, retries are re-enqueued immediately.

| Strategy                           | Delay for attempt _n_ (base `b`)          |
| ---------------------------------- | ----------------------------------------- |
| `Backoff.fixed(b)`                 | `b`                                       |
| `Backoff.exponential(b)`           | `b * 2^(n-1)` (e.g. `1` → 1, 2, 4, 8, 10) |
| `Backoff.exponentialWithJitter(b)` | exponential plus random `0..b` jitter     |

**Signature**

```apex
QueueableBuilder backoff(Backoff backoff);
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.retry(3)
	.backoff(Backoff.exponential(1)) // 1m, 2m, 4m
	.enqueue();
```

##### Configuring backoff inside the job class

Retry settings often belong next to the job rather than on every enqueue call
site. Inside a `QueueableJob` subclass, use `Async.Backoff` instead of the bare
`Backoff` factories:

```apex
public without sharing class MyQueueableJob extends QueueableJob {
	public MyQueueableJob() {
		this.maxRetries = 5;
		this.backoff = Async.Backoff.exponentialWithJitter(1);
	}

	public override void work() { /* ... */ }
}
```

`Async.Backoff` exposes the same three strategies and returns the same `Backoff`
object, so it is interchangeable with `.backoff(...)` on the builder.

`Backoff.exponentialWithJitter(1)` **does not compile** in that position. Apex
name resolution is case-insensitive, so inside the subclass the inherited
`backoff` field hides the `Backoff` type and the compiler reads the call as an
instance method on the field:

```
Static method cannot be referenced from a non static context:
Backoff Backoff.exponentialWithJitter(Integer)
```

Qualifying through `Async` avoids the clash, and works the same whether the
library is installed as a package or deployed as source.

#### retryOn

Restricts retry to the listed exception types (matched by full name or short
name, so `CalloutException` matches `System.CalloutException`). Call multiple
times to add more. When omitted, retry applies to any exception type.

`retryOn(...)` and [`isRetryable(Exception)`](#isretryable) are **two
independent gates that are AND-ed**: the type filter is coarse, the override is
fine-grained, and a retry happens only when **both** pass. This means the
override can only **narrow** the type filter, never broaden it — if `retryOn`
excludes a type, no override can make it retryable. For pure-OR logic, omit
`retryOn` and do all matching inside `isRetryable`.

**Signature**

```apex
QueueableBuilder retryOn(Type exceptionType);
QueueableBuilder retryOn(List<Type> exceptionTypes);
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.retry(3)
	.retryOn(DmlException.class)
	.retryOn(CalloutException.class)
	.enqueue();
```

#### dependsOn

Makes the job conditional on another job's outcome. When the chain reaches a
dependent job whose dependency outcome does not match, that job is **skipped**,
along with anything that transitively depends on it. The rest of the chain still
runs. This is how you stop or branch a chain on failure; the
`...OnJobExecuteFail` flags do not affect chain progression.

The dependency target is identified by its auto-generated, always-unique
`customJobId`, so it is collision-proof even when the same code builds the chain
in a loop. Build the dependency with one of:

| Builder                       | Target                                             |
| ----------------------------- | -------------------------------------------------- |
| `Async.afterPrevious()`       | the immediately-preceding chained job              |
| `Async.after(Async.Result r)` | the job whose `Result` you captured when adding it |
| `Async.after(String id)`      | an explicit `customJobId`                          |

...combined with a required outcome:

| Outcome        | Runs the dependent when the target… |
| -------------- | ----------------------------------- |
| `.succeeded()` | completed without throwing          |
| `.failed()`    | threw during `work()`               |
| `.finished()`  | ran either way (success or failure) |

A job counts as _failed_ for these checks whenever its `work()` throws, no
matter how `continueOnJobExecuteFail` or `rollbackOnJobExecuteFail` are set.
Dependency targets must appear **earlier** in the chain than the jobs that
depend on them.

**Signature**

```apex
QueueableBuilder dependsOn(Async.Dependency dependency);
```

**Example**

```apex
// Linear gating reads cleanest with afterPrevious()
Async.queueable(new ExtractJob())
	.chain(new TransformJob())
		.dependsOn(Async.afterPrevious().succeeded())
	.enqueue();

// Fan-in / non-adjacent: capture the dependency's Result and reference it
Async.Result extract = Async.queueable(new ExtractJob()).chain();
Async.queueable(new TransformJob())
	.dependsOn(Async.after(extract).succeeded())
	.chain();
Async.queueable(new AlertOpsJob())
	.dependsOn(Async.after(extract).failed())
	.enqueue();
```

#### name / chainName

Display names for the record page timeline and `AsyncResult__c`. `name` is this job's;
`chainName` applies to the whole chain, the last one set wins. Both travel with the
payload, so a requeued run keeps them. Without a name the class name is shown.
See [Job Timeline](/features/job-timeline).

**Signature**

```apex
QueueableBuilder name(String jobName);
QueueableBuilder chainName(String chainName);
```

#### linkRecord / linkRecords

Links the job to the Salesforce record(s) it works on. One `AsyncResultLink__c` row per
result and record, with `Source__c` `Salesforce` and `ObjectName__c` from the Id, and a
result row for the job whatever `CreateResult__c` says. Duplicates collapse, order is
kept, a replay reads the links back from the rows. Capped by
`QueueableJobSetting__mdt.MaxRecordLinks__c` (5000 by default and at most), with a
warning in `RetryHistory__c` for anything dropped. See
[Job Timeline](/features/job-timeline).

**Signature**

```apex
QueueableBuilder linkRecord(SObject record);
QueueableBuilder linkRecord(Id recordId);
QueueableBuilder linkRecords(List<SObject> records);
QueueableBuilder linkRecords(List<Id> recordIds);
QueueableBuilder linkRecords(Set<Id> recordIds);
```

**Example**

```apex
Async.queueable(new CommissionSplitJob(order))
	.name('Commission split')
	.linkRecord(order)
	.linkRecords(orderLineIds)
	.enqueue();
```

#### linkExternalRecord / linkExternalRecords

Links the job to a record in another system by its key. `source` and `objectName` are
stored as given, blank stays blank; only `key` is required (`IllegalArgumentException`
otherwise). The same key under two sources is two links. Counts against the same cap as
`linkRecords`.

**Signature**

```apex
QueueableBuilder linkExternalRecord(String source, String objectName, String key);
QueueableBuilder linkExternalRecords(List<Async.RecordLink> links);
```

**Example**

```apex
Async.queueable(new SyncCustomerJob(account))
	.name('Sync customer')
	.linkRecord(account)
	.linkExternalRecord('NetSuite', 'Customer', account.NetSuiteId__c)
	.enqueue();
```

#### deepClone

Clones provided QueueableJob by value for all the member variables. By default
only primitive member variables (String, Boolean, ...) are cloned by value.
Deeper explanation is [here](/explanations/job-cloning).

::: warning Package Usage

When using Async Lib as a package (`btcdev` namespace), deep clone requires
overriding `cloneForDeepCopy()` in your subclass. See
[Deep Clone in Packages](/explanations/deep-clone-in-packages).

:::

**Signature**

```apex
QueueableBuilder deepClone();
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.deepClone();
```

#### info

Attaches arbitrary key/value metadata to the job. It arrives on every lifecycle
context as `ctx.info`, and survives retries, chunk pages and serialization.

Use it to route alerts by team, package or owner. See
[Logging](/features/logging).

**Signature**

```apex
QueueableBuilder info(String key, String value);
QueueableBuilder info(Map<String, String> info);
```

**Example**

```apex
Async.queueable(new ImportJob())
	.info('team', 'platform')
	.enqueue();
```

#### restoreStateOnRetry

Replays every retry from the state the job had when it was enqueued, instead of
from whatever the failed attempt left behind. Async Lib takes a deep copy at
enqueue and restores your fields from it before each attempt.

Only fields **you** declared are restored. `retryAttempt`, the retry history and
the backoff delay carry forward, so the retry still knows which attempt it is.

This is the alternative to implementing
[`Async.Retryable`](#resetbeforeretry). A job with `retry(n)` needs one of the
two, or it throws at enqueue.

::: warning Package Usage

The restore takes a deep copy, so on a namespaced install the job needs a
`cloneForDeepCopy()` override. Write it per job, or extend a base class that does
it for you, whichever suits. See
[Deep Clone in Packages](/explanations/deep-clone-in-packages).
`resetBeforeRetry()` needs neither.

:::

**Signature**

```apex
QueueableBuilder restoreStateOnRetry();
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.retry(3)
	.restoreStateOnRetry()
	.enqueue();
```

#### chain

Adds the Queueable Job to the chain without enqueing it. All jobs in chain will
be enqueued once `enqueue()` method is invoked.

Jobs chained and not yet enqueued wait in one open chain shared by all code in
the transaction, so jobs chained from different services end up together. See
[Chaining Across Services](/explanations/chaining-across-services).

**Signature**

```apex
QueueableBuilder chain();
```

**Example**

```apex
Async.Result result = Async.queueable(new MyQueueableJob())
	.chain();
```

Returns `result.customJobId` containing MyQueueableJob's unique Custom Job Id.

#### chain next job

Adds the Queueable Job to the chain after previous job. All jobs in chain will
be enqueued once `enqueue()` method is invoked.

**Signature**

```apex
QueueableBuilder chain(QueueableJob job);
```

**Example**

```apex
Async.Result result = Async.queueable(new MyQueueableJob())
	.chain(new MyOtherQueueableJob());
```

Returns `result.customJobId` containing MyOtherQueueableJob's unique Custom Job
Id. To obtain MyQueueableJob's Id, use `chain()` method separately.

#### chunk next run

Adds a chunked run to the chain after the previous job. The run pages through its
source and every page finishes before the next chain member starts. See
[Chunk API](/api/chunk).

Only needed when the run follows a job you already chained. A run that starts the
chain uses `Async.chunk(...)` directly, with no `queueable()` in front of it.

**Signature**

```apex
ChunkBuilder chunk(ChunkJob job, ChunkSource source);
```

**Example**

```apex
// Standalone run: no queueable() needed
Async.chunk(new AccountRecalcJob(), ChunkSource.of(records))
	.chunkSize(200)
	.enqueue();

// After an earlier job in the same chain
Async.queueable(new MyQueueableJob())
	.chunk(new AccountRecalcJob(), ChunkSource.of(records))
	.chunkSize(200)
	.chain(new MyOtherQueueableJob())
	.enqueue();
```

#### nextInChain

Only from inside a running job or its `onFinalFailure`. Places this job right after the current one, before
everything already waiting, whatever priority the waiting jobs carry. Finalizers of the
current job still run first. Two calls from one job run in call order; a job inserted by
an inserted job runs before its siblings; inside a chunk page the job runs after that
page. Cannot be combined with `priority()`, and throws outside a running job.

**Signature**

```apex
QueueableBuilder nextInChain();
```

**Example**

```apex
public override void work() {
	Invoice__c invoice = createInvoice();
	Async.queueable(new CalculateTaxJob(invoice)).nextInChain().enqueue();
}
```

#### asSchedulable

Converts the queueable builder to a schedulable builder for cron-based
scheduling. See [Schedulable API](/api/schedulable) for scheduling options.

A schedule runs one job. To schedule a chain, schedule a queueable that builds the chain in `work()`,
see [One schedule, one job](/api/schedulable#one-schedule-one-job). For a `ChunkJob` use
[`Async.chunk(...).asSchedulable()`](/api/chunk#asschedulable).

**Signature**

```apex
SchedulableBuilder asSchedulable();
```

**Example**

```apex
Async.queueable(new MyQueueableJob())
	.asSchedulable();
```

#### mockId

Sets a mock identifier for testing with AsyncMock. When the job executes during
a test, the framework will inject the corresponding mock context. See
[AsyncMock API](/api/async-mock) for details.

**Signature**

```apex
QueueableBuilder mockId(String mockId);
```

**Example**

```apex
// For queueable context mocking
AsyncMock.whenQueueable('account-creator')
	.thenReturn(new AsyncMock.MockQueueableContext());

Async.queueable(new AccountCreatorJob())
	.mockId('account-creator')
	.enqueue();

// For finalizer mocking, use mockId when attaching finalizer inside work()
// See AsyncMock API for finalizer patterns
```

### Execute

#### enqueue

Enqueues the queueable job with the configured options. Returns an Async.Result.

**Signature**

```apex
Async.Result enqueue();
```

**Example**

```apex
Async.Result result = Async.queueable(new MyQueueableJob())
	.priority(5)
	.enqueue();
```

**Result properties:**

| Property              | Description                                                                                                                                                                                                                                        |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `salesforceJobId`     | Salesforce Job Id of the actually-enqueued first-chain Queueable Job or Initial Queueable Chain Schedulable. `null` when `enqueue()` is called on an empty `Async.queueable()` builder with no jobs added.                                         |
| `customJobId`         | Unique Custom Job Id                                                                                                                                                                                                                               |
| `asyncType`           | `Async.AsyncType.QUEUEABLE`                                                                                                                                                                                                                        |
| `job`                 | The `QueueableJob` instance that the builder was finalized with. Useful for inspecting post-enqueue state, especially the cloned instance when `.deepClone()` was used. `null` when `enqueue()` is called on an empty `Async.queueable()` builder. |
| `queueableChainState` | Chain state object (see below)                                                                                                                                                                                                                     |

**`queueableChainState` properties:**

| Property              | Description                                                                                         |
| --------------------- | --------------------------------------------------------------------------------------------------- |
| `jobs`                | All jobs in chain including finalizers and processed jobs                                           |
| `nextSalesforceJobId` | Salesforce Job Id that will run next from chain                                                     |
| `nextCustomJobId`     | Custom Job Id that will run next from chain                                                         |
| `enqueueType`         | How the chain was enqueued: `EXISTING_CHAIN`, `NEW_CHAIN`, or `INITIAL_QUEUEABLE_CHAIN_SCHEDULABLE` |

#### attachFinalizer

Attaches a finalizer job to run after the current job completes. Can only be
called within a QueueableChain context.

**Signature**

```apex
Async.Result attachFinalizer();
```

**Example**

```apex
// Inside a QueueableJob's work() method
Async.Result result = Async.queueable(new MyFinalizerJob())
	.attachFinalizer();
```

Returns `result.customJobId` containing the finalizer's unique Custom Job Id.

### Context

#### getQueueableJobContext

Gets the current queueable job context, providing access to job information and
Salesforce QueueableContext.

**Signature**

```apex
Async.QueueableJobContext getQueueableJobContext();
```

**Example**

```apex
Async.QueueableJobContext ctx = Async.getQueueableJobContext();
```

**Context properties:**

| Property           | Description                                             |
| ------------------ | ------------------------------------------------------- |
| `ctx.currentJob`   | Current `QueueableJob` instance                         |
| `ctx.queueableCtx` | Salesforce `QueueableContext`                           |
| `ctx.finalizerCtx` | Salesforce `FinalizerContext` (available in finalizers) |

#### getQueueableChainSchedulableId

Gets the ID of the initial Queueable Chain Schedulable if the current execution
is part of a scheduled-based chain.

**Signature**

```apex
Id getQueueableChainSchedulableId();
```

**Example**

```apex
Id schedulableId = Async.getQueueableChainSchedulableId();
```

Returns the Id of the Initial Queueable Chain Schedulable.

#### getCurrentQueueableChainState

Gets details about the current Queueable Chain.

**Signature**

```apex
QueueableChainState getCurrentQueueableChainState();
```

**Example**

```apex
QueueableChainState currentChain = Async.getCurrentQueueableChainState();
```

**Chain state properties:**

| Property              | Description                                                        |
| --------------------- | ------------------------------------------------------------------ |
| `jobs`                | All jobs in chain including processed ones and finalizers          |
| `nextSalesforceJobId` | Salesforce Job Id that will run next (empty if chain not enqueued) |
| `nextCustomJobId`     | Custom Job Id that will run next from chain                        |
| `enqueueType`         | Empty until set during `enqueue()` method                          |

### Chain control

[`dependsOn(...)`](#dependson) is the **declarative** way to skip jobs based on
another job's outcome. For **imperative** control, where you decide at runtime
(based on the specific exception) whether to stop or skip, call these from a
running job or, better, from a **finalizer**.

::: tip Reacting to unhandlable failures

When `work()` throws, your code in `work()` never finishes, and an uncatchable
governor-limit failure kills the transaction entirely. A
`QueueableJob.Finalizer` runs either way, with `FinalizerContext.getResult()`
reporting `UNHANDLED_EXCEPTION`, so it is the right place to stop or reshape
the chain after a failure. The framework reconciles the failure from the
`FinalizerContext`, so `dependsOn(...)` and your finalizer logic both see the
correct outcome even when our own `try/catch` could not run.

:::

```apex
public class GuardFinalizer extends QueueableJob.Finalizer {
  public override void work() {
    FinalizerContext fctx = Async.getQueueableJobContext().finalizerCtx;
    if (fctx.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
      Async.stopChain();
    }
  }
}
```

#### Async.stopChain {#stopchain}

Skips every remaining (unprocessed) job in the current chain. Nothing else runs.

Called from a `work()` whose transaction then dies, the stop is undone along with
everything else that attempt did to the chain. To stop on failure, catch the
exception yourself, or stop from a finalizer or from
[`onFinalFailure`](#onfinalfailure). See
[What a Failed Job Does to the Chain](/explanations/failures-and-the-chain).

**Signature**

```apex
void stopChain();
```

**Example**

```apex
Async.stopChain();
```

#### Async.skipJob {#skipjob}

Skips the job with the given `customJobId` and any finalizers attached to it.
Jobs that [`dependsOn`](#dependson) the skipped job are skipped in turn. Throws
if no job in the chain has that id.

Like [`stopChain()`](#stopchain), a skip is undone if the attempt that called it
did not commit. See
[What a Failed Job Does to the Chain](/explanations/failures-and-the-chain).

**Signature**

```apex
void skipJob(String customJobId);
```

**Example**

```apex
Async.skipJob(notificationsResult.customJobId);
```

#### Async.linkRecord / Async.linkRecords {#linkrecord--linkrecords-1}

Only from inside `work()`. Links the running job to Salesforce records it discovered, the
way `linkRecord(...)` does on the builder, without any DML: the links are written with the
result row when the job settles, so a callout after the call is fine. Throws outside a
running job.

**Signature**

```apex
void linkRecord(SObject record);
void linkRecord(Id recordId);
void linkRecords(List<SObject> records);
void linkRecords(List<Id> recordIds);
void linkRecords(Set<Id> recordIds);
```

**Example**

```apex
public override void work() {
	Account parent = [SELECT Id FROM Account WHERE Id = :order.AccountId];
	Async.linkRecord(parent);
}
```

#### linkExternalRecord / linkExternalRecords

Only from inside `work()`. Links the running job to a record in another system by its
key, the way `linkExternalRecord(...)` does on the builder: `source` and `objectName` are
stored as given, blank stays blank, only `key` is required. No DML until the job settles.
Throws outside a running job.

**Signature**

```apex
void linkExternalRecord(String source, String objectName, String key);
void linkExternalRecords(List<Async.RecordLink> links);
```

**Example**

```apex
public override void work() {
	String customerId = netSuite.upsertCustomer(account);
	Async.linkExternalRecord('NetSuite', 'Customer', customerId);
}
```

#### requeue

Rebuilds jobs from the payload stored on their `AsyncResult__c` records and runs
them again as one chain. Needs `QueueableJobSetting__mdt.StoreJobPayload__c = Yes`
before the original run, and a registered `Async.JobSerializer` on a packaged
install. See [Requeue](/features/requeue).

Every result that could not be replayed comes back with a reason. Throws when the
call asks for more than 2,000,000 characters of payload.

Replays run in the order the original chain had (`ChainSequence__c`), whatever order
the ids were passed in. A `dependsOn` stored on a row is rebuilt when its target is in
the same call, dropped and reported when the target already satisfied it, and otherwise
skips the dependent with a reason. See
[Job Timeline](/features/job-timeline#requeue-from-the-timeline).

::: warning Requeue replays data, not intent

The payload was written by the class as it was and is rebuilt by the class as it
is now. A renamed field arrives `null`; a field that changed meaning replays the
old data under the new meaning, silently. If the fix changed the job's own fields,
enqueue it fresh. See
[Requeue](/features/requeue#what-is-stored).

:::

**Signature**

```apex
RequeueSummary requeue(Id resultId);
RequeueSummary requeue(Set<Id> resultIds);
```

| `RequeueSummary` | Holds |
| ---------------- | ----- |
| `List<Id> requeued` | replayed |
| `Map<Id, String> skipReasonByResultId` | the rest, and why |
| `Map<Id, String> droppedDependencyByResultId` | replayed without a dependency its target had already satisfied, and which one |
| `Async.Result enqueueResult` | the chain they run in, `null` when nothing was replayed |

**Example**

```apex
Async.RequeueSummary summary = Async.requeue(failedResultIds);
for (Id skipped : summary.skipReasonByResultId.keySet()) {
  System.debug(skipped + ': ' + summary.skipReasonByResultId.get(skipped));
}
```

### Override hooks

These are `public virtual` methods you override on your own `QueueableJob`
subclass — they are not fluent builder calls.

#### isRetryable

Override to decide, per exception, whether a failed job should retry. The
default returns `true` (every exception is retryable, subject to
[`retryOn`](#retryon) and the [`retry`](#retry) cap). The framework evaluates it
where the live exception exists — at the catch site for handled exceptions, or
from the finalizer's `FinalizerContext.getException()` for uncatchable ones — so
you get the full exception object (`getMessage()`, `getCause()`, `instanceof`),
not just a type name. This is the place to distinguish transient failures that
share a type, e.g. retry an `"UNABLE_TO_LOCK_ROW"` `DmlException` but not a
validation-rule one.

Combined with [`retryOn`](#retryon), both must pass (AND). Keep the override
**side-effect free** (no DML/SOQL) — it runs inside the failure path, and if it
throws, the framework treats the job as not retryable and records the override
failure in `RetryHistory__c`.

**Signature**

```apex
public virtual Boolean isRetryable(Exception ex);
```

**Example**

```apex
public class SyncContactsJob extends QueueableJob {
  public override void work() {
    /* ... */
  }

  public override Boolean isRetryable(Exception ex) {
    // retryOn(DmlException.class) gates the type; veto the permanent ones here
    return !(ex instanceof DmlException &&
    ex.getMessage().containsIgnoreCase('FIELD_CUSTOM_VALIDATION'));
  }
}
```

#### resetBeforeRetry

Declared by `Async.Retryable`. Runs on the retry clone before the next attempt,
after the framework has reset its own bookkeeping. Clear or recreate your own
members here.

The framework re-enqueues a **clone** of the failed job, and a shallow clone
copies object members by reference, so anything that accumulated during the
failed run (most commonly a Unit of Work holding registered records) is carried
into the retry and can cause duplicate or stale DML.

Any job configuring `retry(n)` must either implement this or call
[`restoreStateOnRetry()`](#restorestateonretry), otherwise it throws at enqueue.
An empty body is a valid answer when the job holds nothing worth clearing.

If `resetBeforeRetry` itself throws, the job is not retried. It settles as
failed, `RetryHistory__c` says that the attempt could not be enqueued and why,
and the chain goes on. The job keeps its result row and its stored payload, so
it can still be requeued.

**Signature**

```apex
public interface Retryable {
  void resetBeforeRetry(Integer attempt);
}
```

**Example**

```apex
public class SyncContactsJob extends QueueableJob implements Async.Retryable {
  private MyUnitOfWork uow = new MyUnitOfWork();

  public override void work() {
    /* registers into uow, then commits */
  }

  public void resetBeforeRetry(Integer attempt) {
    this.uow = new MyUnitOfWork(); // fresh, empty, drop the failed run's registrations
  }
}
```

See [Job State Between Runs](/explanations/job-state-between-runs) for the full
picture, including the chunk equivalent.

#### resetBeforeNextChunk

Declared by `Async.ChunkResettable`. The chunk equivalent of
[`resetBeforeRetry`](#resetbeforeretry). Runs before the run advances to the
next page, receiving the page number it is preparing.

Every page re-runs the same job object, so per-page buffers carry over unless
you clear them. State you want to survive the whole run, such as a running
total, is exactly what you leave alone here.

Every `ChunkJob` must either implement this or call
[`restoreStateOnNextChunk()`](/api/chunk#restorestateonnextchunk), otherwise it
throws at enqueue. An empty body is a valid answer.

**Signature**

```apex
public interface ChunkResettable {
  void resetBeforeNextChunk(Integer pageNumber);
}
```

**Example**

```apex
public class ImportChunk extends ChunkJob implements Async.ChunkResettable {
  private List<Id> pending = new List<Id>();
  private Integer totalProcessed = 0;

  public override void work(List<SObject> page) { ... }

  public void resetBeforeNextChunk(Integer pageNumber) {
    pending.clear();   // totalProcessed deliberately survives the whole run
  }
}
```

#### Lifecycle events {#lifecycle-events}

Four capability interfaces, implement only the ones you need. They work on a job
directly, and on a class registered once in
`QueueableJobSetting__mdt.LoggerClass__c` to cover the whole org.

| Interface | Fires | Context |
| --------- | ----- | ------- |
| `Async.OnJobEnqueued` | a job is added to a chain | `Async.JobContext` |
| `Async.OnJobSucceeded` | a job finished without failing | `Async.JobContext` |
| `Async.OnJobFailed` | a job failed with no attempts left | `Async.FailureContext` |
| `Async.OnRetryEnqueued` | an attempt failed and another is queued | `Async.FailureContext` |

**Example**

```apex
public class ImportJob extends QueueableJob implements Async.OnJobFailed {
  public override void work() { ... }

  public void onJobFailed(Async.FailureContext ctx) {
    Logger.error(ctx.className + ' failed: ' + ctx.failure.message);
  }
}
```

A listener that throws never affects the job. Adding a fifth event later is a new
interface, so existing listeners keep compiling.

See [Logging](/features/logging) for org-wide registration, the `global`
requirement and a Nebula adapter.

#### ~~resetForRetry~~ <Badge type="danger" text="DEPRECATED" /> {#resetforretry}

::: danger This method is never called

As of **3.0.0** `resetForRetry()` does nothing. Overriding it has no effect and
your reset logic will silently not run.

**Move it:**

```apex
// Before, no longer runs
public override void resetForRetry() {
    inserted.clear();
}

// After
public class MyJob extends QueueableJob implements Async.Retryable {
    public void resetBeforeRetry(Integer attempt) {
        inserted.clear();
    }
}
```

You will not miss the migration by accident: any job that configures `retry(n)`
without declaring [`Async.Retryable`](#resetbeforeretry) or
[`restoreStateOnRetry()`](#restorestateonretry) throws at enqueue.

The method still exists only because it cannot be removed. Dropping a `global`
member makes the package install fail in every org that referenced it.

:::

```apex
public virtual void resetForRetry(); // deprecated, no-op
```

#### onFinalFailure

Override to react when a job has failed and will **not** run again. Custom
logging, alerting, a compensating record, anything you would otherwise have to
bolt on with a separate finalizer job. Default is a no-op.

It fires **once per job, not once per attempt**. A job with `retry(2)` that
fails three times calls it a single time, after the last attempt, so a logger
here does not multiply. Retry detail for the attempts you did not see is on the
context as `retryHistory`.

It does not fire for jobs that were skipped (`SKIPPED_DEPENDENCY`,
`SKIPPED_CHAIN_STOPPED`, `SKIPPED_CHUNK_STOPPED`). Those never ran, so they
never failed. Query `AsyncResult__c` if you need to see them.

`ChunkJob` extends `QueueableJob`, so a chunk run calls it once per failed page.

The override runs inside the framework's finalizer, before the next job is
enqueued. DML is fine and is the point. If it throws, the framework records the
failure in `RetryHistory__c` and carries on rather than killing the chain, the
same way a throwing [`isRetryable`](#isretryable) is handled.

`Async.stopChain()` and `Async.skipJob(...)` work in here, on the chain of the
job that failed. `Async.linkRecord(...)` and `Async.linkExternalRecord(...)`
link to the job that failed, for example the Case the override just created. To
start a job, use `Async.queueable(...)`: it joins that chain and runs after the
jobs already waiting there, or right after the failed job with
[`nextInChain()`](#nextinchain). A direct `System.enqueueJob` spends the finalizer's
single enqueue, so the next job of the chain has to start from a scheduled job
a minute or two later.

**Signature**

```apex
public virtual void onFinalFailure(Async.FailureContext failureCtx);
```

**`Async.FailureContext`**

| Property       | Type                      | Description                                                              |
| -------------- | ------------------------- | ------------------------------------------------------------------------ |
| `retryOutcome` | `Async.RetryOutcome`      | How the retry question was settled. See below.                           |
| `failure`      | `QueueableJob.FailureInfo` | `type`, `message` and `stackTrace` of the exception that ended the job.   |
| `customJobId`  | `String`                  | Correlates to `AsyncResult__c.CustomJobId__c`.                           |
| `className`    | `String`                  | The job class, namespace-qualified in a packaged install.                |
| `retryAttempt` | `Integer`                 | Attempts already made, `0` when the first run was the only one.          |
| `maxRetries`   | `Integer`                 | The configured cap, `0` when no retry policy applied.                    |
| `retryHistory` | `String`                  | One line per attempt with its exception type and message.                |
| `asyncType`    | `Async.AsyncType`         | `QUEUEABLE` here. `BATCHABLE` when a logger receives a batch failure.    |
| `salesforceJobId` | `Id`                   | The `AsyncApexJob` id of the job that failed.                            |
| `batchPhase`, `batchScope`, `batchScopeTruncated` | `String`, `String`, `Boolean` | Filled for a batch failure only. See [Batch Failures](/features/batch-failures#logging). |

**`Async.RetryOutcome`**

| Value                 | Meaning                                                                   |
| --------------------- | ------------------------------------------------------------------------- |
| `NOT_CONFIGURED`      | No `retry(n)` and no CMDT default, so the first failure was final.        |
| `NOT_RETRYABLE`       | [`retryOn`](#retryon) excluded the type, or [`isRetryable`](#isretryable) returned `false`. |
| `EXHAUSTED`           | Retried up to the cap and still failed.                                   |

There is deliberately no success value. A `FailureContext` only exists on a job
that failed for good, so a retry that eventually worked never produces one.

**Example**

```apex
public class SyncContactsJob extends QueueableJob {
  public override void work() {
    /* ... */
  }

  public override void onFinalFailure(Async.FailureContext failureCtx) {
    insert new IntegrationError__c(
      Job__c = failureCtx.className,
      CorrelationId__c = failureCtx.customJobId,
      RetryOutcome__c = failureCtx.retryOutcome.name(),
      ExceptionType__c = failureCtx.failure?.type,
      Message__c = failureCtx.failure?.message,
      StackTrace__c = failureCtx.failure?.stackTrace,
      Attempts__c = failureCtx.retryAttempt
    );
  }
}
```

**Using `retryOutcome` to tell "it broke" from "it stayed broken"**

Without it, every final failure looks the same and you cannot tell a transient
outage from a bug. Each value answers a different operational question:

| Value            | What actually happened                                                                             | Usual reaction                                                           |
| ---------------- | -------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| `NOT_CONFIGURED` | Ran once, failed, and no retry policy was ever set. Nobody decided this was unretryable.            | Record it. If it keeps happening, the job probably wants `retry(n)`.      |
| `NOT_RETRYABLE`  | Your own rules refused it: `retryOn` excluded the type, or `isRetryable` returned `false`.          | Retrying was never going to help. Bad data or a bug, so route it to a human. |
| `EXHAUSTED`      | It was retried up to the cap and failed every time. The dependency stayed down for the whole window. | Escalate. Nothing self-healed, and `retryHistory` shows each attempt.     |

```apex
public class SyncContactsJob extends QueueableJob {
  public override void work() {
    /* calls an external system */
  }

  public override Boolean isRetryable(Exception ex) {
    return !(ex instanceof CalloutException &&
    ex.getMessage().containsIgnoreCase('401'));
  }

  public override void onFinalFailure(Async.FailureContext failureCtx) {
    switch on failureCtx.retryOutcome {
      when EXHAUSTED {
        // Retried and still down, so this is an outage rather than a one-off.
        insert new Case(
          Subject = 'Contact sync down after ' + failureCtx.retryAttempt + ' attempts',
          Description = failureCtx.retryHistory,
          Priority = 'High',
          Origin = 'Async Lib'
        );
      }
      when NOT_RETRYABLE {
        // isRetryable() vetoed it: expired credentials will never fix themselves.
        insert new Case(
          Subject = 'Contact sync rejected: ' + failureCtx.failure?.type,
          Description = failureCtx.failure?.message,
          Priority = 'High',
          Origin = 'Async Lib'
        );
      }
      when else {
        insert new IntegrationLog__c(
          Job__c = failureCtx.className,
          CorrelationId__c = failureCtx.customJobId,
          Message__c = failureCtx.failure?.message
        );
      }
    }
  }
}
```

**`retryHistory` is the part you cannot reconstruct**

Only the final attempt is visible anywhere else. `retryHistory` carries one line
per attempt with that attempt's exception type and message, so a job that failed
three different ways still tells you the whole story:

```
Attempt 1: System.CalloutException - Read timed out (retry in 1m)
Attempt 2: System.CalloutException - Read timed out (retry in 2m)
Attempt 3: System.CalloutException - 503 Service Unavailable (no further retry)
```

Attach it to whatever you create; the individual attempts are not recorded
anywhere else, because only the last one produces an `AsyncResult__c` row.

**Note on the `AsyncResult__c` record**

The result row is written after the hook returns, so you cannot look it up by Id
from inside the override. Store `customJobId` on your own record and join on
`AsyncResult__c.CustomJobId__c` later. Result tracking is off unless
`CreateResult__c` is enabled on `QueueableJobSetting__mdt`, so do not depend on
a row existing at all.
