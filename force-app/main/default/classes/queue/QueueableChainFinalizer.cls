/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public inherited sharing class QueueableChainFinalizer implements Finalizer {
    @TestVisible
    private static Boolean rethrowsInTests = Test.isRunningTest();
    private QueueableChain chain;

    public QueueableChainFinalizer(QueueableChain chain) {
        if (chain == null) {
            throw new IllegalArgumentException('QueueableChain cannot be null');
        }
        this.chain = chain;
    }

    // Throwing rolls back what the finalizer saved, and the AsyncApexJob still reads Completed.
    public void execute(FinalizerContext ctx) {
        try {
            chain.enqueueNextJobIfAnyFromFinalizer(ctx);
        } catch (Exception frameworkFailure) {
            recordOrRethrow(chain, frameworkFailure);
        }
    }

    public static void recordOrRethrow(QueueableChain chain, Exception frameworkFailure) {
        Boolean isRecorded = chain.recordFrameworkFailure(frameworkFailure);
        if (rethrowsInTests || !isRecorded) {
            throw frameworkFailure;
        }
    }
}
