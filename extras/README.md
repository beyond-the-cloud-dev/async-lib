# Extras

Classes that are **not** part of the Async Lib package. They belong in your own org, in your own
namespace, which is exactly why they cannot ship inside the package.

Copy what you need. Rename anything to suit your project, except the bridge.

| File | Needed for |
| ---- | ---------- |
| `ApexFluentlyNamespaceBoundaryBridge` | everything below, in one class. Deploy it unchanged, do not rename it |
| `BaseQueueableJob`, `BaseChunkJob` | `deepClone()`, `restoreStateOnRetry()`, `restoreStateOnNextChunk()`, only without the bridge |
| `AsyncJobSerializer` | `Async.requeue()`, only without the bridge |

All of them exist for one reason: JSON cannot cross a namespace boundary, so the conversion has to
run in your namespace. See
[Installing as a Package](https://async.beyondthecloud.dev/introduction/packaged-install) for the
full checklist.

## `ApexFluentlyNamespaceBoundaryBridge`

One generic class shared by Async Lib, SOQL Lib and Apex Fluently. Its source of truth is the Apex
Fluently repository, and this copy is identical. Async Lib finds it by name, so keep the name.

With it deployed, `deepClone()`, `restoreStateOnRetry()`, `restoreStateOnNextChunk()` and
`Async.requeue()` work for any job, and a class named in `LoggerClass__c` can be `public`. You do
not need the other classes in this folder.

Know what it is before you deploy it. The class is `global`, so any Apex in the org can call it,
other installed packages included. Besides copying, serializing and creating classes it has a
`query` action that runs the SOQL it is given, in system mode and without sharing when the caller
asks for that. Async Lib never calls `query`.

## `BaseQueueableJob`

Only needed when Async Lib is installed as a **namespaced package**. If you deployed the source
directly (Deploy button, `sf project deploy`), skip this, everything already works.

`deepClone()` has to serialize your job, and two Salesforce rules stop Async Lib doing that from
inside its own namespace:

- `JSON.serialize` refuses any object graph containing a type from another namespace
- `Type.forName` cannot resolve your classes when called from package code

Both rules are about **where the code runs**, not which class it belongs to. Running one method
in your namespace satisfies both, which is all this class does.

It mirrors the shape of `btcdev.QueueableJob`, so swap the prefix and carry on:

| Extend | instead of |
| ------ | ---------- |
| `BaseQueueableJob` | `btcdev.QueueableJob` |
| `BaseQueueableJob.Finalizer` | `btcdev.QueueableJob.Finalizer` |
| `BaseChunkJob` | `btcdev.ChunkJob` |

Callouts are a marker, not a base class. Add `implements Database.AllowsCallouts` to any of them.

```apex
public class ImportJob extends BaseQueueableJob {
    public List<Id> recordIds;

    public override void work() {
        // ...
    }
}
```

```apex
public class SyncJob extends BaseQueueableJob.AllowsCallouts {
    public override void work() {
        HttpResponse response = new Http().send(request);
    }
}
```

Every job that extends one of them is covered. There is no per-job override to write and nothing
to remember when you add a new job.

Callout capability survives the clone. The copy is the same concrete class, so it still
implements `Database.AllowsCallouts` and a retried job can still call out. The same holds for
finalizers, which stay recognisable to the framework as `btcdev.QueueableJob.Finalizer`.

### Overriding one job

`cloneForDeepCopy()` is left `virtual` on all three, so a job with unusual needs can still take
over:

```apex
public class OddJob extends BaseQueueableJob {
    public override btcdev.QueueableJob cloneForDeepCopy() {
        // your own copy logic
    }
}
```

See [Deep Clone in Packages](https://async.beyondthecloud.dev/explanations/deep-clone-in-packages)
for the full explanation and for the error messages that point back here.

## `AsyncJobSerializer`

Only needed when Async Lib is installed as a **namespaced package** and you use `Async.requeue()`.

Requeue stores a snapshot of a job on `AsyncResult__c` and rebuilds it later. Both the store and
the rebuild are JSON conversions, and JSON cannot cross a namespace boundary in either direction,
so both have to run in your code. This class is that code.

Register it once, on the `All` record of `QueueableJobSetting__mdt`:

```
JobSerializerClass__c = AsyncJobSerializer
```

It must stay `global`. Async Lib resolves it by name from inside its own namespace, and
`Type.forName` reaches nothing else across the boundary. The methods stay `public`.

See [Requeue](https://async.beyondthecloud.dev/features/requeue).
