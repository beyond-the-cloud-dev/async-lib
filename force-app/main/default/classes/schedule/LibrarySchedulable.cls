/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - EmptyStatementBlock: prepareForSchedule() is a no-op virtual meant to be overridden
 **/
@SuppressWarnings('PMD.EmptyStatementBlock')
public abstract inherited sharing class LibrarySchedulable implements Schedulable {
    public abstract void execute(SchedulableContext scx);
    public abstract AsyncSchedule__c toScheduleRow();

    public virtual void prepareForSchedule() {
    }
}
