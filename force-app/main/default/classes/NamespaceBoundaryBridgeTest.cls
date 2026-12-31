/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * PMD False Positives:
 * - ApexAssertionsShouldIncludeMessage: not every assertion needs a message
 **/
@SuppressWarnings('PMD.ApexAssertionsShouldIncludeMessage')
@IsTest
private class NamespaceBoundaryBridgeTest {
    private static final String UNRESOLVABLE_CLASS_NAME = 'ClassOnlyTheSubscriberCanSee';
    private static final String CLASS_WITH_A_FAILING_CONSTRUCTOR = 'ClassWhoseConstructorThrows';
    private static final String SERIALIZER_MARK = 'marked:';
    private static final String PREFIX_NO_TEST_CLASS_HAS = 'someOtherPackage.';

    static {
        ignoreTheSettingsOfThisOrg();
    }

    private static void ignoreTheSettingsOfThisOrg() {
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());
    }

    @IsTest
    private static void shouldReachNothingWhenNoBridgeIsDeployed() {
        Assert.isFalse(NamespaceBoundaryBridge.reaches(PlainJob.class.getName()));
    }

    @IsTest
    private static void shouldCopyAJobThroughTheBridge() {
        RecordingBridge bridge = deployBridge();
        PlainJob original = new PlainJob();
        original.processedIds.add('a');
        original.deepClone = true;

        PlainJob copy = (PlainJob) original.cloneJob();

        Assert.areEqual(new List<String>{ 'deepCopy' }, bridge.actions);
        Assert.areEqual(new List<String>{ 'a' }, copy.processedIds);
        Assert.isFalse(copy.processedIds === original.processedIds);
    }

    @IsTest
    private static void shouldKeepTheCopyLogicOfAJobThatHasItsOwn() {
        RecordingBridge bridge = deployBridge();
        SelfCopyingJob original = new SelfCopyingJob();
        original.deepClone = true;

        SelfCopyingJob copy = (SelfCopyingJob) original.cloneJob();

        Assert.isTrue(bridge.actions.isEmpty());
        Assert.isTrue(copy.madeByItsOwnCopyLogic);
    }

    @IsTest
    private static void shouldStoreAndReadAPayloadThroughTheBridgeWhenNoSerializerIsRegistered() {
        RecordingBridge bridge = deployBridge();
        AsyncMock.jobSettings(new List<QueueableJobSetting__mdt>());
        PlainJob job = new PlainJob();
        job.processedIds.add('a');

        String payload = JobPayload.forJob(job);
        PlainJob replayed = (PlainJob) JobPayload.toJob(job.className, payload);

        Assert.areEqual(new List<String>{ 'serialize', 'deserialize' }, bridge.actions);
        Assert.areEqual(new List<String>{ 'a' }, replayed.processedIds);
    }

    @IsTest
    private static void shouldPreferARegisteredSerializerOverTheBridge() {
        RecordingBridge bridge = deployBridge();
        AsyncMock.jobSettings(
            new List<QueueableJobSetting__mdt>{
                new QueueableJobSetting__mdt(
                    QueueableJobName__c = QueueableManager.QUEUEABLE_JOB_SETTING_ALL,
                    JobSerializerClass__c = MarkingSerializer.class.getName()
                )
            }
        );
        PlainJob job = new PlainJob();

        String payload = JobPayload.forJob(job);
        JobPayload.toJob(job.className, payload);

        Assert.isTrue(bridge.actions.isEmpty());
        Assert.isTrue(payload.startsWith(SERIALIZER_MARK));
    }

    @IsTest
    private static void shouldCreateAClassTheLibraryCannotResolveThroughTheBridge() {
        RecordingBridge bridge = deployBridge();
        bridge.instanceByClassName.put(UNRESOLVABLE_CLASS_NAME, new MarkingSerializer());

        Object created = GlobalClassFactory.newInstance(UNRESOLVABLE_CLASS_NAME);

        Assert.isInstanceOfType(created, MarkingSerializer.class);
        Assert.areEqual(new List<String>{ 'newInstance' }, bridge.actions);
    }

    @IsTest
    private static void shouldCreateAClassTheLibraryCanResolveWithoutTheBridge() {
        RecordingBridge bridge = deployBridge();

        Object created = GlobalClassFactory.newInstance(MarkingSerializer.class.getName());

        Assert.isInstanceOfType(created, MarkingSerializer.class);
        Assert.isTrue(bridge.actions.isEmpty());
    }

    @IsTest
    private static void shouldTreatAClassTheBridgeCannotFindAsUnresolved() {
        deployBridge();

        Assert.isNull(GlobalClassFactory.newInstance(UNRESOLVABLE_CLASS_NAME));
    }

    @IsTest
    private static void shouldTreatAStoredClassTheBridgeCannotFindAsUnresolved() {
        deployBridge();

        Assert.isNull(JobPayload.toJob(UNRESOLVABLE_CLASS_NAME, '{}'));
    }

    @IsTest
    private static void shouldReportAConstructorThatFailsBehindTheBridge() {
        deployBridge();

        try {
            GlobalClassFactory.newInstance(CLASS_WITH_A_FAILING_CONSTRUCTOR);
            Assert.fail('A constructor that throws is not the same as a class that is missing');
        } catch (NullPointerException constructorFailure) {
            Assert.isNotNull(constructorFailure);
        }
    }

    private static RecordingBridge deployBridge() {
        RecordingBridge bridge = new RecordingBridge();
        NamespaceBoundaryBridge.bridge = bridge;
        NamespaceBoundaryBridge.libraryClassPrefix = PREFIX_NO_TEST_CLASS_HAS;
        return bridge;
    }

    private class RecordingBridge implements Callable {
        private List<String> actions = new List<String>();
        private Map<String, Object> instanceByClassName = new Map<String, Object>();

        public Object call(String action, Map<String, Object> args) {
            actions.add(action);
            switch on action {
                when 'deepCopy' {
                    return JSON.deserialize(
                        JSON.serialize(args.get('value')),
                        Type.forName((String) args.get('className'))
                    );
                }
                when 'serialize' {
                    return JSON.serialize(args.get('value'));
                }
                when 'deserialize' {
                    Type target = Type.forName((String) args.get('className'));
                    return target == null
                        ? null
                        : JSON.deserialize((String) args.get('payload'), target);
                }
                when else {
                    String className = (String) args.get('className');
                    if (className == CLASS_WITH_A_FAILING_CONSTRUCTOR) {
                        throw new NullPointerException();
                    }
                    return instanceByClassName.get(className);
                }
            }
        }
    }

    public class PlainJob extends QueueableJob {
        public List<String> processedIds = new List<String>();

        public override void work() {
            processedIds.add('work');
        }
    }

    public class SelfCopyingJob extends QueueableJob {
        public Boolean madeByItsOwnCopyLogic = false;

        public override void work() {
            madeByItsOwnCopyLogic = false;
        }

        public override QueueableJob cloneForDeepCopy() {
            SelfCopyingJob copy = new SelfCopyingJob();
            copy.madeByItsOwnCopyLogic = true;
            return copy;
        }
    }

    public class MarkingSerializer implements Async.JobSerializer {
        public String serialize(QueueableJob job) {
            return SERIALIZER_MARK + JSON.serialize(job);
        }

        public QueueableJob deserialize(String className, String payload) {
            return (QueueableJob) JSON.deserialize(
                payload.removeStart(SERIALIZER_MARK),
                Type.forName(className)
            );
        }
    }
}
