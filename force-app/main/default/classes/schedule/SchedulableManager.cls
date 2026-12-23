/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - CognitiveComplexity: This was intended to have all the logic in one class
 * - OperationWithLimitsInLoop: This schedules up to 60 jobs in case "every minute" was used in CronBuilder.buildForEveryXMinutes(). It is intended.
 **/
@SuppressWarnings('PMD.CognitiveComplexity,PMD.OperationWithLimitsInLoop')
public inherited sharing class SchedulableManager {
    @TestVisible
    private static final String ERROR_MESSAGE_JOB_NOT_SET = 'Batch job must be set.';
    @TestVisible
    private static final String ERROR_MESSAGE_JOB_NAME = 'Job name must be set.';
    @TestVisible
    private static final String ERROR_MESSAGE_CRON_AND_MINUTES_NOT_SET = 'Cron expressions or minutes from now must be set.';
    @TestVisible
    private static final String ERROR_MESSAGE_CRON_AND_MINUTES_SET = 'Cannot set both cron expressions and minutes from now.';
    @TestVisible
    private static final String ERROR_MESSAGE_JOB_BATCHABLE = 'Job must be a batch job when using minutes from now.';

    private static SchedulableManager instance;

    public List<Async.Result> schedule(SchedulableBuilder builder) {
        assertSchedulable(builder);
        prepareForSchedule(builder.scheduleJob);

        if (shouldSkipWhenAlreadyScheduled(builder)) {
            return new List<Async.Result>();
        }

        List<Async.Result> scheduled = hasMinutesFromNow(builder)
            ? new List<Async.Result>{ scheduleBatchFromNow(builder) }
            : scheduleCrons(builder);
        AsyncScheduleRegistry.register(builder.scheduleJob, scheduled);
        return scheduled;
    }

    private void assertSchedulable(SchedulableBuilder builder) {
        if (builder == null || builder.scheduleJob == null) {
            throw new IllegalArgumentException(ERROR_MESSAGE_JOB_NOT_SET);
        }
        if (String.isBlank(builder.name)) {
            throw new IllegalArgumentException(ERROR_MESSAGE_JOB_NAME);
        }
        assertExactlyOneTrigger(builder);
    }

    private void prepareForSchedule(Schedulable scheduleJob) {
        if (scheduleJob instanceof LibrarySchedulable) {
            ((LibrarySchedulable) scheduleJob).prepareForSchedule();
        }
    }

    private void assertExactlyOneTrigger(SchedulableBuilder builder) {
        Boolean cronTriggered = hasCrons(builder);
        Boolean delayTriggered = hasMinutesFromNow(builder);
        if (!cronTriggered && !delayTriggered) {
            throw new IllegalArgumentException(ERROR_MESSAGE_CRON_AND_MINUTES_NOT_SET);
        }
        if (cronTriggered && delayTriggered) {
            throw new IllegalArgumentException(ERROR_MESSAGE_CRON_AND_MINUTES_SET);
        }
    }

    private Boolean hasCrons(SchedulableBuilder builder) {
        return builder.crons != null && !builder.crons.isEmpty();
    }

    private Boolean hasMinutesFromNow(SchedulableBuilder builder) {
        return builder.batchableBuilder?.minutesFromNow != null;
    }

    private Async.Result scheduleBatchFromNow(SchedulableBuilder builder) {
        BatchableBuilder batchable = builder.batchableBuilder;
        return new Async.Result(
                System.scheduleBatch(
                    batchable.job,
                    builder.name,
                    batchable.minutesFromNow,
                    batchable.scopeSize ?? BatchableManager.DEFAULT_BATCH_SIZE
                )
            )
            .setAsyncType(Async.AsyncType.SCHEDULABLE);
    }

    private List<Async.Result> scheduleCrons(SchedulableBuilder builder) {
        List<Async.Result> results = new List<Async.Result>();
        for (CronBuilder cron : builder.crons) {
            results.add(
                new Async.Result(
                        System.schedule(
                            jobNameOf(builder, cron),
                            cron.getCronExpression(),
                            builder.scheduleJob
                        )
                    )
                    .setAsyncType(Async.AsyncType.SCHEDULABLE)
            );
        }
        return results;
    }

    private String jobNameOf(SchedulableBuilder builder, CronBuilder cron) {
        return builder.crons.size() == 1 ? builder.name : builder.name + '/' + cron.minute;
    }

    private Boolean shouldSkipWhenAlreadyScheduled(SchedulableBuilder builder) {
        if (!builder.skipWhenAlreadyScheduled) {
            return false;
        }
        Set<String> jobNames = new Set<String>{ builder.name };
        for (CronBuilder cron : builder.crons) {
            jobNames.add(jobNameOf(builder, cron));
        }
        return ![SELECT Id FROM CronJobDetail WHERE Name IN :jobNames WITH SYSTEM_MODE].isEmpty();
    }

    public static SchedulableManager get() {
        if (instance == null) {
            instance = new SchedulableManager();
        }
        return instance;
    }
}
