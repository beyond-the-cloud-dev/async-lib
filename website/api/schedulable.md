# Schedulable API

Apex classes `SchedulableBuilder.cls`, `SchedulableManager.cls`, and `CronBuilder.cls`.

New to async jobs? See
[Standard Apex vs Async Lib](/introduction/standard-apex-vs-async-lib#schedulable)
for how this maps to a plain `System.schedule`.

**Common SchedulableJob class example:**

Your class is a normal `Schedulable`. Async Lib only replaces the
`System.schedule(...)` call, building the cron expression and skipping the job
when one with the same name is already scheduled.

```apex
public class AccountReportJob implements Schedulable {
  public void execute(SchedulableContext context) {
    // ... work ...
  }
}
```

**Common Schedulable example:**

```apex
List<Async.Result> results = Async.schedulable(new AccountReportJob())
	.name('Daily Processing Job')
	.cronExpression('0 0 2 * * ? *')
	.skipWhenAlreadyScheduled()
	.schedule();
System.debug('Scheduled job results: ' + results);
```

## Methods

The following are methods for using Async with Schedulable jobs:

[**INIT**](#init)

- [`schedulable(Schedulable scheduleJob)`](#schedulable)

[**Build - Schedulable**](#build---schedulable)

- [`name(String name)`](#name)
- [`cronExpression(String cronExpression)`](#cronexpression)
- [`cronExpression(CronBuilder builder)`](#cronexpression-1)
- [`cronExpression(List<CronBuilder> builders)`](#cronexpression-2)
- [`skipWhenAlreadyScheduled()`](#skipwhenalreadyscheduled)

[**Build - Cron Expression**](#build---cron-expression)

- [`second(String second)`](#second)
- [`minute(String minute)`](#minute)  
- [`hour(String hour)`](#hour)
- [`dayOfMonth(String dayOfMonth)`](#dayofmonth)
- [`month(String month)`](#month)
- [`dayOfWeek(String dayOfWeek)`](#dayofweek)
- [`optionalYear(String optionalYear)`](#optionalyear)
- [`buildForEveryXMinutes(Integer everyXMinutes)`](#buildforeveryxminutes)
- [`everyHour(Integer minute)`](#everyhour)
- [`everyXHours(Integer everyXHours, Integer minute)`](#everyxhours)
- [`everyDay(Integer hour, Integer minute)`](#everyday)
- [`everyXDays(Integer everyXDays, Integer hour, Integer minute)`](#everyxdays)
- [`everyMonth(Integer day, Integer hour, Integer minute)`](#everymonth)
- [`everyXMonths(Integer everyXMonths, Integer dayOfMonth, Integer hour, Integer minute)`](#everyxmonths)
- [`getCronExpression()`](#getcronexpression)


[**Schedule**](#schedule)

- [`schedule()`](#schedule)

### INIT

#### schedulable

Constructs a new SchedulableBuilder instance with the specified schedulable job.

**Signature**

```apex
Async schedulable(Schedulable scheduleJob);
```

**Strict Example**

```apex
Async.schedulable(new MySchedulableJob());
```

**Batchable Conversion Example**

```apex
Async.batchable(new MyBatchJob())
	.asSchedulable();
```

**Queueable Conversion Example**

```apex
Async.queueable(new MyQueueableJob())
	.asSchedulable();
```

### Build - Schedulable

#### name

Sets the name for the scheduled job. This is required for scheduling.

**Signature**

```apex
SchedulableBuilder name(String name);
```

**Example**

```apex
Async.schedulable(new MySchedulableJob())
	.name('Daily Cleanup Job');
```

#### cronExpression string

Sets a cron expression for scheduling the job. Can be called multiple times to schedule at different intervals.

**Signature**

```apex
SchedulableBuilder cronExpression(String cronExpression);
```

**Example**

```apex
Async.schedulable(new MySchedulableJob())
	.name('Hourly Job')
	.cronExpression('0 0 * * * ? *');
```

#### cronExpression builder

Sets a cron expression using a CronBuilder for more advanced scheduling configuration.

**Signature**

```apex
SchedulableBuilder cronExpression(CronBuilder builder);
```

**Example**

```apex
CronBuilder cron = new CronBuilder().everyHour(1);
Async.schedulable(new MySchedulableJob())
	.name('Nightly Job')
	.cronExpression(cron);
```

#### cronExpression multiple builders

Sets multiple cron expressions using a list of CronBuilder instances for complex scheduling scenarios.

**Signature**

```apex
SchedulableBuilder cronExpression(List<CronBuilder> builders);
```

**Example**

```apex
List<CronBuilder> crons = new List<CronBuilder>{
	new CronBuilder().everyHour(0),
	new CronBuilder().everyDay(0, 0)
};
Async.schedulable(new MySchedulableJob())
	.name('Business Hours Job')
	.cronExpression(crons);
```

#### skipWhenAlreadyScheduled

If set, the job will not be scheduled if it is already scheduled with the same name. This prevents throwing the `System.AsyncException`.

With several cron expressions each job is named `name/minute`. If any of them is already scheduled, none is scheduled, so the call never mixes an old set of jobs with a new one. To change the expressions, abort the old jobs first.

**Signature**

```apex
SchedulableBuilder skipWhenAlreadyScheduled();
```

**Example**

```apex
Async.schedulable(new MySchedulableJob())
	.skipWhenAlreadyScheduled();
```

### Build - Cron Expression

#### second

Sets the second value for the cron expression (0-59).

**Signature**

```apex
CronBuilder second(String second);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.second('30')
	.minute('0')
	.hour('12');
```

#### minute

Sets the minute value for the cron expression (0-59).

**Signature**

```apex
CronBuilder minute(String minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.minute('15')
	.hour('10');
```

#### hour

Sets the hour value for the cron expression (0-23).

**Signature**

```apex
CronBuilder hour(String hour);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.hour('14')
	.minute('0');
```

#### dayOfMonth

Sets the day of month value for the cron expression (1-31).

**Signature**

```apex
CronBuilder dayOfMonth(String dayOfMonth);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.dayOfMonth('15')
	.hour('9');
```

#### month

Sets the month value for the cron expression (1-12).

**Signature**

```apex
CronBuilder month(String month);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.month('6')
	.dayOfMonth('1');
```

#### dayOfWeek

Sets the day of week value for the cron expression (1-7, where 1=Sunday).

**Signature**

```apex
CronBuilder dayOfWeek(String dayOfWeek);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.dayOfWeek('2')  // Monday
	.hour('9');
```

#### optionalYear

Sets the optional year value for the cron expression.

**Signature**

```apex
CronBuilder optionalYear(String optionalYear);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.optionalYear('2024')
	.hour('12');
```

#### buildForEveryXMinutes

Creates multiple CronBuilder instances for execution every X minutes (max 30 minutes).

**Signature**

```apex
List<CronBuilder> buildForEveryXMinutes(Integer everyXMinutes);
```

**Example**

```apex
CronBuilder baseCron = new CronBuilder().hour('9');
List<CronBuilder> crons = baseCron.buildForEveryXMinutes(15);
// Runs every 15 minutes during hour 9
```

#### everyHour

Sets the cron to run every hour at the specified minute.

**Signature**

```apex
CronBuilder everyHour(Integer minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyHour(30);  // Run at 30 minutes past every hour
```

#### everyXHours

Sets the cron to run every X hours at the specified minute (max 12 hours).

**Signature**

```apex
CronBuilder everyXHours(Integer everyXHours, Integer minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyXHours(4, 0);  // Run every 4 hours at minute 0
```

#### everyDay

Sets the cron to run every day at the specified hour and minute.

**Signature**

```apex
CronBuilder everyDay(Integer hour, Integer minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyDay(14, 30);  // Run daily at 2:30 PM
```

#### everyXDays

Sets the cron to run every X days at the specified hour and minute (max 15 days).

**Signature**

```apex
CronBuilder everyXDays(Integer everyXDays, Integer hour, Integer minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyXDays(3, 9, 0);  // Run every 3 days at 9:00 AM
```

#### everyMonth

Sets the cron to run every month on the specified day, hour, and minute.

**Signature**

```apex
CronBuilder everyMonth(Integer day, Integer hour, Integer minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyMonth(1, 2, 0);  // Run on 1st of every month at 2:00 AM
```

#### everyXMonths

Sets the cron to run every X months on the specified day, hour, and minute (max 6 months).

**Signature**

```apex
CronBuilder everyXMonths(Integer everyXMonths, Integer dayOfMonth, Integer hour, Integer minute);
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyXMonths(3, 15, 10, 30);  // Run every 3 months on 15th at 10:30 AM
```

#### getCronExpression

Returns the complete cron expression string.

**Signature**

```apex
String getCronExpression();
```

**Example**

```apex
CronBuilder cron = new CronBuilder()
	.everyDay(14, 0);
String cronExpr = cron.getCronExpression();
// Returns: "0 0 14 * * ? *"
```

### Schedule

#### schedule

Schedules the job with the configured options. Returns a list of Async.Result objects (one per cron expression).

**Signature**

```apex
List<Async.Result> schedule();
```

**Example**

```apex
List<Async.Result> results = Async.schedulable(new MySchedulableJob())
	.name('Every Hour Processing')
	.cronExpression(new CronBuilder().everyHour(1))
	.schedule();
```

Returns a list with one result per cron expression. Each `result.salesforceJobId` contains the Salesforce Job Id.

## One schedule, one job

A schedule runs one job: a queueable, a [chunk run](/api/chunk#asschedulable), a batch or your own
`Schedulable`. To run a chain every night, schedule a queueable that builds it:

```apex
public class NightlySync extends QueueableJob {
  public override void work() {
    Async.queueable(new PrepareJob())
      .chunk(new AccountRecalcJob(), ChunkSource.query('SELECT Id FROM Account'))
      .chain(new NotifyJob())
      .chain();
  }
}

Async.queueable(new NightlySync())
  .asSchedulable()
  .name('Nightly sync')
  .cronExpression(new CronBuilder().everyDay(2, 0))
  .schedule();
```

The chain is built from your current code on every run, and it can leave out a step when there is
nothing to do.

`schedule()` throws an `IllegalArgumentException` when the job could never run the way you wrote it:

| What you scheduled | Instead |
| ------------------ | ------- |
| a builder with more than one job, or one with `dependsOn(...)` | the pattern above |
| `Async.queueable()` without a job | pass a job |
| a `ChunkJob` through `Async.queueable(job)` | `Async.chunk(job, source).asSchedulable()` |
| a chunk run over `ChunkSource.of(...)` | `ChunkSource.ofIds(...)` for a set you chose, `ChunkSource.query(...)` for the records of each run |
| a chunk run over `ChunkSource.cursor(...)` | the same SOQL in `ChunkSource.query(...)` |
| `retry(n)` or a chunk job that does not say how its state resets | see [Job State Between Runs](/explanations/job-state-between-runs) |

Only the jobs of that builder count. Jobs chained elsewhere in the same transaction are not affected.

## `AsyncSchedule__c`

Salesforce knows the name, the cron expression and the next run of a scheduled job, but not what
is inside it: every queueable scheduled through Async Lib shows up as `QueueableSchedulable`.
With [`TrackSchedules__c`](#turning-it-on) on, Async Lib keeps the missing part, one row per
scheduled job, written a moment after `schedule()`.

| Field | Holds |
| ----- | ----- |
| `CronTriggerId__c` | the id `schedule()` returned in `salesforceJobId`; unique, join on it |
| `JobType__c` | `QUEUEABLE`, `CHUNK`, `BATCHABLE` or `SCHEDULABLE`; later versions may add values |
| `ClassName__c` | the class that runs, with its namespace; do not count on it being filled for types added later |
| `ScopeSize__c` | `BATCHABLE`: records per `execute()`; `CHUNK`: records per page; empty for the other types |
| `LastRunId__c` | the latest run: the `AsyncApexJob` id for `BATCHABLE`, the `ChainId__c` of the `AsyncResult__c` records for `QUEUEABLE` and `CHUNK`; empty before the first run, for `SCHEDULABLE` and for `minutesFromNow()` |

Who scheduled the job and when is on `CronTrigger`, in `CreatedById` and `CreatedDate`. Read access to
the rows comes with the `AsyncResultAccess` permission set.

What a run leaves behind carries the same id: `AsyncResult__c.CronTriggerId__c` is set on the row
of the queueable the schedule started, on every page of a chunk run, and on the failures of the
batch it started.

```apex
AsyncSchedule__c schedule = [
    SELECT CronTriggerId__c, JobType__c, ClassName__c, LastRunId__c
    FROM AsyncSchedule__c
    WHERE ClassName__c = 'NightlyJob'
];
CronTrigger timing = [
    SELECT CronJobDetail.Name, CronExpression, State, NextFireTime
    FROM CronTrigger
    WHERE Id = :schedule.CronTriggerId__c
];
```

`LastRunId__c` finds the latest run. For a queueable that includes every job it added to the chain,
for a chunk run every page:

```apex
List<AsyncResult__c> lastRun = [
    SELECT ClassName__c, Status__c, ChunkPage__c, ChunkPages__c
    FROM AsyncResult__c
    WHERE ChainId__c = :schedule.LastRunId__c
];
```

Every time the schedule fires is a run of its own. The pages of one chunk run, and their retries,
share one `ChainId__c` and one `ChunkRunId__c`, and no two runs share either.

### Turning it on

No rows are written until you turn it on: set `TrackSchedules__c` to `Yes` on the `All` record of
`QueueableJobSetting__mdt`, under **Setup → Custom Metadata Types → Queueable Job Setting → Manage
Records**. To choose for one class, set it on the record named after that class.

| `All` record | Record of the class | Rows |
| ------------ | ------------------- | ---- |
| empty or `No` | none, or empty | not written |
| empty or `No` | `Yes` | written |
| `Yes` | none, or empty | written |
| `Yes` | `No` | not written |

**Jobs that are already scheduled get no row right away.** A queueable, a chunk run and a batch get
one on their next run, your own `Schedulable` class when it is scheduled again.

When off, `schedule()` writes nothing and runs none of the queries below. The failures of a
scheduled batch then carry no `CronTriggerId__c`, because the row is what connects them. Queueable
results still do. Rows that are already there stay until their job is unscheduled.

### What the rows cost

| When | SOQL | DML |
| ---- | ---- | --- |
| `schedule()`, however many crons | 0 | 0, it publishes one platform event instead |
| the trigger that writes the rows, in its own transaction | 2 | 1 upsert, plus 1 delete when there are rows to remove |
| a scheduled queueable, chunk run or batch starts | 0 | 1, or one platform event when the row cannot be saved there |
| batch failures arrive, up to 50 at a time | 1 | 0 |

### Good to know

- **The row is written by another transaction, a moment after `schedule()`.** `schedule()`
  publishes the platform event `AsyncLibEvent__e`, and a trigger writes the row as Automated Process.
  So a change to a setup object (`User`, `PermissionSetAssignment`, `GroupMember`) works before and
  after `schedule()` in the same transaction, and the row may not be there yet in that transaction.
  In a test, call `Test.getEventBus().deliver()`, or read the row after `Test.stopTest()`. The row's
  `CreatedById` is Automated Process; who scheduled the job is `CronTrigger.CreatedById`.
- **Each `schedule()` call publishes one event.** It counts towards the org's hourly limit of
  published platform events (`HourlyPublishedPlatformEvents`, 250,000 in the orgs we checked), which
  other apps share.
- **Unscheduling does not delete the row right away.** Salesforce tells nobody when a job is
  deleted in Setup or aborted. The row goes the next time anything is scheduled through Async Lib,
  or when [AsyncResult Cleanup](/features/asyncresult-cleanup) runs. A row younger than 15 minutes
  stays, because the transaction that scheduled its job may not have committed yet. A transaction
  that rolled back can leave such a row too; it goes the same way. To list what is scheduled now,
  start from `CronTrigger`, and leave out the states `DELETED` and `COMPLETE`.
- **`CronTriggerId__c` rows are not a run count.** A queueable writes a row only when results are
  on, a chunk run writes one per page, and a batch writes one per failed scope and none when all went
  well. Count runs of queueables and chunks by distinct `ChainId__c`. `CronTrigger.TimesTriggered`
  counts every run, also the ones that left no row.
- **`LastRunId__c` without any `AsyncResult__c`** means the run has not finished yet, results are
  off, or the cleanup removed them.
- **A chunk run that finds no records leaves no row** and empties `LastRunId__c`.
  `CronTrigger.PreviousFireTime` still says when it ran.
- **Some rows carry no `CronTriggerId__c`:** jobs the scheduled job added (find them through its
  `ChainId__c`), requeues, batches scheduled with `minutesFromNow()`, and failures of a batch run
  that was still going when the next one started.
- **Do not read the status of a chunk run from `AsyncApexJob`.** Every page is its own job, and
  Salesforce shows a failed page as `Completed`, because the run goes on with the next one. The
  result rows have the real status.
- **A row that cannot be written never stops the schedule.** When Salesforce refuses the row, the
  reason is an `AsyncResult__c` row with `Status__c` = `FRAMEWORK_ERROR`. When the org has used up
  its hourly limit of platform events, `schedule()` leaves no row and no reason. Either way a
  queueable, a chunk run and a batch write their row on their next run, and need no event for it.
  Your own `Schedulable` class writes it when it is scheduled again.
