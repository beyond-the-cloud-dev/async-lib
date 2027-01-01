/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public class NsBridgePublicLogger implements btcdev.Async.OnJobEnqueued, btcdev.Async.OnJobSucceeded {
    public void onJobEnqueued(btcdev.Async.JobContext ctx) {
        insert new Account(Name = 'NS-BRIDGE-LOG-ENQUEUED', Description = ctx.className);
    }

    public void onJobSucceeded(btcdev.Async.JobContext ctx) {
        insert new Account(Name = 'NS-BRIDGE-LOG-SUCCEEDED', Description = ctx.className);
    }
}
