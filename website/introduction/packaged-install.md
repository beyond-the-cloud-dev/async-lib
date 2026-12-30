---
outline: deep
---

# Installing as a Package

## TL;DR

Everything a **packaged** install needs that a source deploy does not, on one page. If you
[deployed the source](/introduction/source-deploy) instead, skip this: there is no namespace
boundary and everything already works.

Most of the library needs nothing beyond the `btcdev.` prefix. A few features copy or store your
job, or create a class of yours by name. For those, deploy one class from
[`extras/`](https://github.com/beyond-the-cloud-dev/async-lib/tree/main/extras/classes) once: `ApexFluentlyNamespaceBoundaryBridge`. That is the
whole story, and the rest of this page is the details.

## The one rule behind all of it

Async Lib runs inside its own `btcdev` namespace, and two platform behaviours follow from that:

| Rule | Consequence |
| ---- | ----------- |
| `JSON.serialize` and `JSON.deserialize` refuse any object graph that crosses a namespace, in either direction | anything that copies or stores your job has to run in **your** code |
| `Type.forName` from package code only resolves a subscriber class declared `global` | anything Async Lib reaches **by name** has to be `global` |

Every item below is a consequence of one of those two. Neither depends on whether your job class
is `public` or `global`; `global` gets a class past `Type.forName` and buys nothing else.

## Checklist

### 1. Install

The current version and install link are on [Installation](/introduction/installation).

### 2. Use the prefix

Every class, object and field carries it.

| Source deploy | Packaged install |
| ------------- | ---------------- |
| `Async.queueable(...)` | `btcdev.Async.queueable(...)` |
| `extends QueueableJob` | `extends btcdev.QueueableJob` |
| `implements Async.Retryable` | `implements btcdev.Async.Retryable` |
| `AsyncResult__c` | `btcdev__AsyncResult__c` |
| `QueueableJobSetting__mdt.CreateResult__c` | `btcdev__QueueableJobSetting__mdt.btcdev__CreateResult__c` |

The framework's error messages use the right prefix for the org they run in, so whatever a message
tells you to write can be pasted as is.

### 3. Deploy the bridge once

Deploy
[`ApexFluentlyNamespaceBoundaryBridge`](https://github.com/beyond-the-cloud-dev/async-lib/tree/main/extras/classes)
to your org, as it is. It does in your namespace the three things package code cannot do: copy your
job, turn it into JSON and back, and create a class of yours by name. Async Lib looks for it by
name and uses it when it is there.

That one class covers `deepClone()`, `restoreStateOnRetry()`, `restoreStateOnNextChunk()` and
`Async.requeue()`, for every job, finalizer and chunk job, with no base class to extend.
`implements Database.AllowsCallouts` works as on any job. A job that overrides `cloneForDeepCopy()`
keeps its own copy logic.

::: warning Know what you deploy

The class is `global`, so any Apex in the org can call it, other installed packages included. Async
Lib uses its `deepCopy`, `serialize`, `deserialize` and `newInstance` actions. It also has a `query`
action that runs the SOQL it is given, in system mode and without sharing when the caller asks for
that. Async Lib never calls it. Apex Fluently and SOQL Lib share the same class, so deploy it once
for all three.

:::

### 4. Classes you register by name

Two fields on `QueueableJobSetting__mdt` name a class for Async Lib to construct.

| Field | Implements | With the bridge | Without it |
| ----- | ---------- | --------------- | ---------- |
| `LoggerClass__c` | one or more of `btcdev.Async.OnJobEnqueued`, `OnJobSucceeded`, `OnJobFailed`, `OnRetryEnqueued` | `public` is enough | the class must be `global` |
| `JobSerializerClass__c` | `btcdev.Async.JobSerializer` | not needed, leave it empty | `AsyncJobSerializer` from `extras`, `global` |

A serializer you do register still wins over the bridge. A name that does not resolve degrades
rather than throws: no logging, or `NotSerializable` on the result, plus a warning in
`RetryHistory__c` naming the field. It never stops a job. See
[Configuration Safety](/features/configuration-safety).

### Without the bridge

Everything above also works without it, the way it did before 3.3.0, with one class per feature
copied from [`extras/classes/`](https://github.com/beyond-the-cloud-dev/async-lib/tree/main/extras/classes):

| Copy | When you use | Then |
| ---- | ------------ | ---- |
| `BaseQueueableJob` | `deepClone()`, `restoreStateOnRetry()` | `extends BaseQueueableJob` instead of `btcdev.QueueableJob` |
| `BaseQueueableJob.Finalizer` | the same, on a finalizer | `extends BaseQueueableJob.Finalizer` |
| `BaseChunkJob` | `restoreStateOnNextChunk()` | `extends BaseChunkJob` instead of `btcdev.ChunkJob` |
| `AsyncJobSerializer` | `Async.requeue()` | name it in `JobSerializerClass__c`, keep it `global` |

Jobs that already extend those base classes keep working with the bridge deployed, so there is
nothing to migrate. Why the base classes exist is in
[Deep Clone in Packages](/explanations/deep-clone-in-packages), and the serializer in
[Requeue](/features/requeue).

### 5. Assign the permission set

`btcdev__AsyncResultAccess` grants read on `btcdev__AsyncResult__c` and every field on it, for
admins and reports, and the `Async Jobs` component. The framework writes those records in system
context and does not need it itself.

`btcdev__AsyncTimelineViewer` grants the `Async Jobs` component and nothing else: the user sees
the jobs of records they can read. Add `btcdev__AsyncTimelineErrorDetails` to also show why a job
failed.

`JobPayload__c` is part of that set. If you turn `StoreJobPayload__c` on, whoever holds the set can
read whatever data your jobs carried, so review it first. The set also covers
`btcdev__AsyncResultLink__c`, the links between results and the records a job worked on, in
Salesforce or elsewhere, and `btcdev__AsyncSchedule__c`, what each scheduled job runs.

`btcdev__AsyncRequeueAccess` grants the `AsyncRequeue` custom permission, which shows the requeue
actions on the `Async Jobs` record page component. Assign it to operators only.

### 6. Place the record page component

`Async Jobs` is in App Builder under custom components, for Lightning record pages. Drop it on any
record page; the viewer needs `btcdev__AsyncTimelineViewer`. See
[Job Timeline](/features/job-timeline#who-sees-what).

## Org-wide settings

The package ships no `QueueableJobSetting__mdt` records. Whatever should apply to every job goes on
a record you create:

1. In Setup, open Custom Metadata Types, `Queueable Job Setting`, Manage Records, New.
2. Set `QueueableJobName__c` to `All`. The label and the name are up to you.
3. Fill in what should apply to every job, for example `TrackSchedules__c` = `Yes`.

If you installed before 3.3.0 you already have an `All` record, from the time the package shipped
one. Keep using it: the upgrade leaves it in place with its values.

The record is yours, so a package upgrade leaves it alone. Keep it in source control and deploy it
to every sandbox with the rest of your metadata. A record named after a class overrides it for that
class, field by field.

## Feature by feature

What each feature needs on a packaged install, and nothing more.

| Feature | Needs |
| ------- | ----- |
| enqueue, chain, finalizers, `retry(n)`, `backoff`, `dependsOn` | the prefix |
| `Async.Retryable`, `Async.ChunkResettable` | the prefix |
| `deepClone()`, `restoreStateOnRetry()` | the bridge |
| `restoreStateOnNextChunk()` | the bridge |
| `LoggerClass__c` | your logger class; the bridge, or `global` on the class |
| `Async.requeue()` | the bridge |
| batch failure records, `Async.requeueBatchFailures()`, `Async.BatchRecordLoader` | the prefix |
| `name`, `chainName`, `linkRecord(s)`, `linkExternalRecord(s)`, `Async.linkRecord(s)`, `nextInChain()` | the prefix |
| `TrackSchedules__c`, `AsyncSchedule__c` | the prefix; the rows come through the package's own `btcdev__AsyncLibEvent__e` trigger, so call `Test.getEventBus().deliver()` in a test before reading them |
| `AsyncResultCleanupBatch`, scheduled or ad hoc | the prefix on the batch, `Async` and `CronBuilder`; see [AsyncResult Cleanup](/features/asyncresult-cleanup#on-a-packaged-install) |
| the `Async Jobs` record page component | `btcdev__AsyncTimelineViewer` for card users, `btcdev__AsyncTimelineErrorDetails` to show why a job failed, `btcdev__AsyncRequeueAccess` plus the bridge for requeue |

## Writing tests against the package

`btcdev.AsyncMock` is part of the package and callable from your tests, so none of the settings
above need real Custom Metadata:

```apex
btcdev.AsyncMock.jobSettings(
    new List<btcdev__QueueableJobSetting__mdt>{
        new btcdev__QueueableJobSetting__mdt(
            btcdev__QueueableJobName__c = 'All',
            btcdev__LoggerClass__c = 'MyAsyncLogger',
            btcdev__StoreJobPayload__c = 'Yes',
            btcdev__JobSerializerClass__c = 'AsyncJobSerializer'
        )
    }
);
```

The prefixed constructor also works in a source deploy, so a test written this way does not need
to change if you ever switch.

## Error messages that point back here

| Message | You skipped |
| ------- | ----------- |
| `deepClone() failed ... Type cannot be serialized` | step 3, the bridge |
| `LoggerClass__c names "X", which could not be resolved` | step 3, the bridge, or `global` on the logger |
| `StoreJobPayload__c is Yes for "X", but the job could not be serialized` | step 3, the bridge |
| `JobSerializerClass__c names "X", which is not a usable btcdev.Async.JobSerializer` | step 4, the interface, and the bridge or `global` |
