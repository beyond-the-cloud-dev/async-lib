/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public class NsBridgeTopLevelJob extends btcdev.QueueableJob {
    public List<String> seen = new List<String>();

    public override void work() {
        insert new Account(Name = 'NS-BRIDGE-TOP-LEVEL-' + seen.size());
        seen.add('attempt');
        throw new IllegalArgumentException('ns bridge retry failure');
    }
}
