/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public inherited sharing class IdChunkSource extends InMemoryChunkSource {
    public IdChunkSource(Set<Id> ids) {
        super(idOnlyRecordsOf(ids));
    }

    public override ChunkSource sourceForSchedule() {
        return this;
    }

    private static List<SObject> idOnlyRecordsOf(Set<Id> ids) {
        List<SObject> records = new List<SObject>();
        for (Id recordId : ids ?? new Set<Id>()) {
            records.add(recordId.getSObjectType().newSObject(recordId));
        }
        return records;
    }
}
