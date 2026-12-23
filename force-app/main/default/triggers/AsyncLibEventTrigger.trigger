/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
trigger AsyncLibEventTrigger on AsyncLibEvent__e(after insert) {
    AsyncLibEventSubscriber.handle(Trigger.new);
}
