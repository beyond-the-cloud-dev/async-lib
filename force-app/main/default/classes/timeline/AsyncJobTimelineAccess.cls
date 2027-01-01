/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public with sharing class AsyncJobTimelineAccess {
    private static final String REQUEUE_PERMISSION = 'AsyncRequeue';
    private static final String ERROR_DETAILS_PERMISSION = 'AsyncTimelineErrorDetails';

    public final Boolean canOpenResults;
    public final Boolean canSeeErrorDetails;
    public final Boolean canRequeue;

    public AsyncJobTimelineAccess() {
        canOpenResults = Schema.SObjectType.AsyncResult__c.isAccessible();
        canSeeErrorDetails =
            FeatureManagement.checkPermission(ERROR_DETAILS_PERMISSION) || canReadErrorFields();
        canRequeue = FeatureManagement.checkPermission(REQUEUE_PERMISSION);
    }

    public static Boolean canRead(Id recordId) {
        if (recordId == null) {
            return false;
        }
        try {
            List<UserRecordAccess> access = [
                SELECT RecordId, HasReadAccess
                FROM UserRecordAccess
                WHERE UserId = :UserInfo.getUserId() AND RecordId = :recordId
                WITH USER_MODE
            ];
            return !access.isEmpty() && access[0].HasReadAccess;
        } catch (QueryException objectNotSupportedByUserRecordAccess) {
            return false;
        }
    }

    public AsyncJobTimelineController.TimelinePage withheldFrom(
        AsyncJobTimelineController.TimelinePage page
    ) {
        page.canOpenResults = canOpenResults;
        page.canRequeue = canRequeue;
        for (AsyncJobTimelineController.Sequence sequence : page.sequences) {
            for (AsyncJobTimelineController.Step step : sequence.steps) {
                withholdFrom(step);
            }
        }
        return page;
    }

    private void withholdFrom(AsyncJobTimelineController.Step step) {
        if (!canSeeErrorDetails) {
            withholdErrorDetails(step);
        }
        if (!canOpenResults) {
            withholdWhatOnlyResultReadersSee(step);
        }
    }

    private static void withholdErrorDetails(AsyncJobTimelineController.Step step) {
        step.errorDetailsHidden = step.exceptionType != null || step.exceptionMessage != null;
        step.exceptionType = null;
        step.exceptionMessage = null;
        step.retryHistory = null;
    }

    private static void withholdWhatOnlyResultReadersSee(AsyncJobTimelineController.Step step) {
        step.name = null;
        step.requeuedFromName = null;
        List<AsyncJobTimelineController.LinkedRecord> readable = new List<AsyncJobTimelineController.LinkedRecord>();
        for (AsyncJobTimelineController.LinkedRecord record : step.records) {
            if (!record.isSalesforceRecordTheUserCannotRead) {
                readable.add(record);
            }
        }
        step.records = readable;
    }

    private static Boolean canReadErrorFields() {
        return Schema.SObjectType.AsyncResult__c.fields.ExceptionType__c.isAccessible() &&
            Schema.SObjectType.AsyncResult__c.fields.ExceptionMessage__c.isAccessible() &&
            Schema.SObjectType.AsyncResult__c.fields.RetryHistory__c.isAccessible();
    }
}
