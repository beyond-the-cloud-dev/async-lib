/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 *
 * The base class orgs copied from extras/ before 3.3.0. It is kept here to prove those copies
 * still work.
 **/
public abstract class NsBaseChunkJob extends btcdev.ChunkJob {
    public virtual override btcdev.QueueableJob cloneForDeepCopy() {
        return NsBaseQueueableJob.deepCopy(this);
    }
}
