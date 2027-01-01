/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public inherited sharing class QueueableSchedulable extends LibrarySchedulable {
    public QueueableBuilder builder;

    public QueueableSchedulable(QueueableBuilder builder) {
        this.builder = builder;
    }

    public override void prepareForSchedule() {
        builder.assertSchedulable();
    }

    public override AsyncSchedule__c toScheduleRow() {
        return new AsyncSchedule__c(
            JobType__c = Async.AsyncType.QUEUEABLE.name(),
            ClassName__c = builder.getJob().className
        );
    }

    public override void execute(SchedulableContext scx) {
        QueueableJob job = builder.getJob();
        if (job == null) {
            return;
        }
        job.cronTriggerId = scx.getTriggerId();
        AsyncScheduleRegistry.recordRun(this, scx, builder.enqueue().job.chainId);
    }
}
