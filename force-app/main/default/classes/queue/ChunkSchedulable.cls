/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
// `inherited sharing` means `with sharing` in a Schedulable, so the query would leave out records.
public without sharing class ChunkSchedulable extends LibrarySchedulable {
    public ChunkBuilder builder;

    public ChunkSchedulable(ChunkBuilder builder) {
        this.builder = builder;
    }

    public override void prepareForSchedule() {
        builder.prepareForSchedule();
    }

    public override AsyncSchedule__c toScheduleRow() {
        return new AsyncSchedule__c(
            JobType__c = AsyncScheduleRegistry.JOB_TYPE_CHUNK,
            ClassName__c = builder.getJob().className,
            ScopeSize__c = builder.getChunkSize()
        );
    }

    public override void execute(SchedulableContext scx) {
        builder.getJob().cronTriggerId = scx.getTriggerId();
        AsyncScheduleRegistry.recordRun(this, scx, builder.enqueue().job?.chainId);
    }
}
