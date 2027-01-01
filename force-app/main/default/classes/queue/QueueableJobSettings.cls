/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public inherited sharing class QueueableJobSettings {
    private static final String SWITCHED_ON = 'Yes';

    @TestVisible
    public static Map<String, QueueableJobSetting__mdt> jobSettingByName {
        get {
            if (jobSettingByName == null) {
                jobSettingByName = fromCustomMetadata();
            }
            return jobSettingByName;
        }
        private set;
    }

    private static Map<String, QueueableJobSetting__mdt> fromCustomMetadata() {
        Map<String, QueueableJobSetting__mdt> settings = new Map<String, QueueableJobSetting__mdt>();
        for (QueueableJobSetting__mdt setting : QueueableJobSetting__mdt.getAll().values()) {
            settings.put(setting.QueueableJobName__c, setting);
        }
        return settings;
    }

    private static List<QueueableJobSetting__mdt> mostSpecificFirst(String jobClassName) {
        List<QueueableJobSetting__mdt> settings = new List<QueueableJobSetting__mdt>();
        for (
            String settingName : new List<String>{
                jobClassName,
                QueueableManager.QUEUEABLE_JOB_SETTING_ALL
            }
        ) {
            QueueableJobSetting__mdt setting = jobSettingByName.get(settingName);
            if (setting != null) {
                settings.add(setting);
            }
        }
        return settings;
    }

    public static Object valueFor(String jobClassName, SObjectField field) {
        for (QueueableJobSetting__mdt setting : mostSpecificFirst(jobClassName)) {
            Object value = setting.get(field);
            if (value != null && String.isNotBlank(String.valueOf(value))) {
                return value;
            }
        }
        return null;
    }

    public static Boolean isSwitchedOn(String jobClassName, SObjectField field) {
        return valueFor(jobClassName, field) == SWITCHED_ON;
    }

    private static Boolean isTickedOnAnyRecordFor(String jobClassName, SObjectField field) {
        for (QueueableJobSetting__mdt setting : mostSpecificFirst(jobClassName)) {
            if (setting.get(field) == true) {
                return true;
            }
        }
        return false;
    }

    public static Boolean hasRecordForAllJobs() {
        return jobSettingByName.containsKey(QueueableManager.QUEUEABLE_JOB_SETTING_ALL);
    }

    public static Boolean isEveryJobDisabled() {
        return isTickedOnAnyRecordFor(null, QueueableJobSetting__mdt.IsDisabled__c);
    }

    public static Boolean createResultEnabledFor(QueueableJob job) {
        return createResultEnabledFor(job.className);
    }

    public static Boolean createResultEnabledFor(String jobClassName) {
        return isTickedOnAnyRecordFor(jobClassName, QueueableJobSetting__mdt.CreateResult__c);
    }

    public static Boolean isDisabled(QueueableJob job) {
        return jobSettingByName.get(job.className)?.IsDisabled__c == true;
    }

    public static void applyRetryDefaults(QueueableJob job) {
        if (job.maxRetries > 0) {
            return;
        }

        QueueableJobSetting__mdt setting = retrySettingFor(job.className);
        if (setting == null) {
            return;
        }

        if (!QueueableManager.declaresRetryStateHandling(job)) {
            job.recordConfigurationWarning(
                String.format(
                    QueueableManager.WARNING_CMDT_RETRY_WITHOUT_RESET,
                    new List<String>{ job.className, QueueableManager.API_PREFIX }
                )
            );
            return;
        }

        job.maxRetries = QueueableManager.cappedRetries(job, setting.MaxRetries__c.intValue());
        QueueableManager.applyBackoffDefault(job, setting);

        if (job.retryOnExceptionTypes == null) {
            job.retryOnExceptionTypes = parseExceptionTypes(setting.RetryableExceptions__c);
        }
    }

    private static QueueableJobSetting__mdt retrySettingFor(String jobClassName) {
        for (QueueableJobSetting__mdt setting : mostSpecificFirst(jobClassName)) {
            if (setting.MaxRetries__c != null) {
                return setting.MaxRetries__c > 0 ? setting : null;
            }
        }
        return null;
    }

    private static Set<String> parseExceptionTypes(String csv) {
        if (String.isBlank(csv)) {
            return null;
        }
        Set<String> types = new Set<String>();
        for (String exceptionType : csv.split(',')) {
            if (String.isNotBlank(exceptionType)) {
                types.add(exceptionType.trim());
            }
        }
        return types.isEmpty() ? null : types;
    }
}
