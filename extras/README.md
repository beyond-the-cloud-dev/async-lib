# Extras

One class that is **not** part of the Async Lib package. It belongs in your own org, in your own
namespace, which is exactly why it cannot ship inside the package. A source deploy does not need
it.

## `ApexFluentlyNamespaceBoundaryBridge`

Package code cannot serialize, copy or create a `public` class of yours. This class does it in your
namespace. Async Lib finds it by name and uses it when it is there, so deploy it unchanged and keep
the name.

With it deployed, `deepClone()`, `restoreStateOnRetry()`, `restoreStateOnNextChunk()` and
`Async.requeue()` work for any job, finalizer and chunk job, and a class named in `LoggerClass__c`
can be `public`.

It is one generic class shared by Async Lib, SOQL Lib and Apex Fluently. Its source of truth is the
Apex Fluently repository, and this copy is identical.

Know what it is before you deploy it. The class is `global`, so any Apex in the org can call it,
other installed packages included. Besides copying, serializing and creating classes it has a
`query` action that runs the SOQL it is given, in system mode and without sharing when the caller
asks for that. Async Lib never calls `query`.

## Installed before 3.3.0?

This folder used to hold `BaseQueueableJob`, `BaseChunkJob` and `AsyncJobSerializer`. If you copied
them, they keep working, with or without the bridge, and there is nothing to migrate. New jobs do
not need them.

See [Installing as a Package](https://async.beyondthecloud.dev/introduction/packaged-install) for
the full checklist.
