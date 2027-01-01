/**
 * Copyright (c) 2026 Beyond The Cloud Sp. z o.o. (BeyondTheCloud.Dev)
 * Licensed under the MIT License (https://github.com/beyond-the-cloud-dev/async-lib/blob/main/LICENSE)
 *
 * v3.2.0
 **/
public inherited sharing class QueryChunkSource extends ChunkSource {
    private String soql;
    private Map<String, Object> binds;
    private AccessLevel accessLevel;
    private CursorChunkSource openedCursor;

    public QueryChunkSource(String soql, Map<String, Object> binds, AccessLevel accessLevel) {
        this.soql = soql;
        this.binds = binds;
        this.accessLevel = accessLevel;
        openCursor();
    }

    public override Integer getNumRecords() {
        return cursorSource().getNumRecords();
    }

    public override List<SObject> fetch(Integer position, Integer count) {
        return cursorSource().fetch(position, count);
    }

    public override Integer maxChunkSize() {
        return cursorSource().maxChunkSize();
    }

    public override ChunkSource sourceForSchedule() {
        openedCursor = null;
        return this;
    }

    public override ChunkSource sourceForPages() {
        return cursorSource();
    }

    private CursorChunkSource cursorSource() {
        if (openedCursor == null) {
            openCursor();
        }
        return openedCursor;
    }

    private void openCursor() {
        openedCursor = new CursorChunkSource(
            binds == null
                ? Database.getCursor(soql, accessLevel)
                : Database.getCursorWithBinds(soql, binds, accessLevel)
        );
    }
}
