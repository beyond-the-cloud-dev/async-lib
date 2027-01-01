# AsyncCallable

Apex class `AsyncCallable.cls`.

`AsyncCallable` is the way in for code that cannot compile against Async Lib: Apex Fluently,
other managed packages, tooling. It implements `System.Callable`, so the caller finds it by name at
runtime and never needs a package dependency.

Code in your own org does not need it. Call `Async` directly.

## Calling it

```apex
Callable async = (Callable) Type.forName('btcdev', 'AsyncCallable').newInstance();
String answer = (String) async.call('requeue', new Map<String, Object>{ 'resultIds' => resultIds });
RequeueOutcome outcome = (RequeueOutcome) JSON.deserialize(answer, RequeueOutcome.class);
```

- The namespace is `btcdev` on the package and empty on a source deploy:
  `Type.forName('', 'AsyncCallable')`. A source deploy into an org with its own namespace uses
  that namespace.
- Arguments go in as a plain map. Ids can be `List<Id>`, `Set<Id>` or `List<String>`.
- Every answer is a JSON string. Deserialize it into your own class. Keys you do not declare are
  ignored, so a newer Async Lib that adds a key does not break you.
- Errors are thrown, not returned. An unknown action, a missing argument or one that cannot be read
  throws `IllegalArgumentException` naming it. Anything `Async` itself throws comes through as is.
- `AsyncCallable` checks no permissions, same as `Async`. Whoever calls it decides who may.
- It runs with the caller's sharing (`inherited sharing`), same as `Async`.

Before calling an action, check that `describe` lists it. An org on an older Async Lib does not
have it, and an org on Async Lib before 3.3.0 has no `AsyncCallable` at all: `Type.forName`
returns `null`.

## Actions

### describe

What this install is and what it can do. No arguments.

```json
{
  "version": "3.3.0",
  "actions": ["cleanup", "cleanupPreview", "describe", "requeue", "scheduleCleanup", "settings"],
  "namespace": "btcdev",
  "objects": {
    "AsyncResult__c": "btcdev__AsyncResult__c",
    "AsyncResultLink__c": "btcdev__AsyncResultLink__c",
    "AsyncSchedule__c": "btcdev__AsyncSchedule__c",
    "QueueableJobSetting__mdt": "btcdev__QueueableJobSetting__mdt"
  },
  "schedulerClasses": {
    "btcdev.QueueableSchedulable": "QUEUEABLE",
    "btcdev.ChunkSchedulable": "CHUNK",
    "btcdev.BatchableSchedulable": "BATCHABLE",
    "btcdev.QueueableChainSchedulable": "CHAIN_START"
  }
}
```

| Key | Holds |
| --- | ----- |
| `version` | the Async Lib version |
| `actions` | every action this install accepts, sorted |
| `namespace` | `btcdev`, empty on a source deploy, or the org's own namespace |
| `objects` | the API name of each object in this install, to build dynamic SOQL with |
| `schedulerClasses` | the Async Lib classes a `CronTrigger` can run, and what each one starts: a queueable, a chunk run, a batch, or a chain past the 50-job limit. What is inside is in [`AsyncSchedule__c`](/api/schedulable#asyncschedule-c) |

### settings

The org-wide switches as Async Lib resolves them, so the caller does not have to copy the rules. No
arguments. The switches come from the `All` record of `QueueableJobSetting__mdt`, and all three are
`false` when the org has no such record. A record of one class can still say otherwise for that
class. `orgWideRecordExists` says whether the org has an `All` record at all, so a caller can tell
"switched off" from "not set up yet" without read access to the settings type.

```json
{
    "trackSchedules": true,
    "createResult": true,
    "trackJobProgress": false,
    "orgWideRecordExists": true
}
```

### requeue

`Async.requeue(Set<Id> resultIds)`: replays failed and skipped jobs from their `AsyncResult__c`
records. See [Requeue](/features/requeue).

| Argument | Type | |
| -------- | ---- | - |
| `resultIds` | ids of `AsyncResult__c` records | required, not empty |

```json
{
  "requeued": ["a0X000000000001AAA"],
  "skipReasonByResultId": { "a0X000000000002AAA": "No payload was stored for this job, so there is nothing to replay. ..." },
  "droppedDependencyByResultId": {},
  "chainId": "a5c1f0e2-..."
}
```

| Key | Holds |
| --- | ----- |
| `requeued` | the results that were replayed |
| `skipReasonByResultId` | why a result was not replayed |
| `droppedDependencyByResultId` | a `dependsOn` that could not be rebuilt, by result |
| `chainId` | the chain the replays run in, `null` when nothing was replayed |

### cleanupPreview

`AsyncResultCleanupBatch.preview()`: how many records a cleanup with this retention would delete.
Deletes nothing.

| Argument | Type | |
| -------- | ---- | - |
| `failedOlderThanDays` | Integer, above zero | at least one of the two |
| `othersOlderThanDays` | Integer, above zero | at least one of the two |

```json
{ "failed": 120, "others": 4310, "orphanSchedules": 2 }
```

| Key | Holds |
| --- | ----- |
| `failed` | failed results past `failedOlderThanDays`, 0 when it is not set |
| `others` | all other results past `othersOlderThanDays`, 0 when it is not set |
| `orphanSchedules` | `AsyncSchedule__c` rows whose scheduled job is gone |

### cleanup

Starts [AsyncResultCleanupBatch](/features/asyncresult-cleanup) once, now. To run it on a schedule,
use `scheduleCleanup`.

| Argument | Type | |
| -------- | ---- | - |
| `failedOlderThanDays` | Integer, above zero | at least one of the two |
| `othersOlderThanDays` | Integer, above zero | at least one of the two |
| `scopeSize` | Integer, above zero | optional, 200 by default |

```json
{ "batchJobId": "707000000000001AAA" }
```

### scheduleCleanup

Schedules [AsyncResultCleanupBatch](/features/asyncresult-cleanup), the same way
`Async.batchable(...).asSchedulable().name(...).cronExpression(...).schedule()` does.

| Argument | Type | |
| -------- | ---- | - |
| `failedOlderThanDays` | Integer, above zero | at least one of the two |
| `othersOlderThanDays` | Integer, above zero | at least one of the two |
| `cronExpression` | String, 6 or 7 parts | required, for example `0 0 3 * * ?` |
| `name` | String | optional, `AsyncResult Cleanup` by default |
| `scopeSize` | Integer, above zero | optional, 200 by default |

```json
{ "cronTriggerId": "08e000000000001AAA" }
```

A name that is already scheduled is refused with the platform's `AsyncException`, and nothing is
replaced. Delete the old scheduled job first. A cleanup scheduled under another name is not
noticed, so two can run side by side.

The job runs as the user who made the call.

## Compatibility

Action names and keys are only ever added. None is renamed, removed or given a new type or
meaning, and the same goes for the fields of `AsyncResult__c`, `AsyncResultLink__c` and `AsyncSchedule__c`, so a caller
written today keeps working on later versions.
