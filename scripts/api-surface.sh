#!/bin/bash
# Single source of truth for the `public` -> `global` rewrite applied to Apex
# source before a package version is built.
#
# Source this, do not execute it:
#     source scripts/api-surface.sh
#     globalize_api_surface        # rewrite, then revert internal wiring
#     api_surface_files            # prints the touched files, one per line
#
# Both scripts/create-unlocked-package-version.sh and scripts/release.sh
# use it. They used to keep separate copies, which drifted: the chunk classes were
# added to one and not the other, so a release would have shipped ChunkJob and
# friends as `public` and no subscriber could have used Async.chunk.

API_SURFACE_FILES=(
    "force-app/main/default/classes/Async.cls"
    "force-app/main/default/classes/queue/QueueableJob.cls"
    "force-app/main/default/classes/queue/QueueableBuilder.cls"
    "force-app/main/default/classes/queue/ChunkSource.cls"
    "force-app/main/default/classes/queue/ChunkJob.cls"
    "force-app/main/default/classes/queue/ChunkBuilder.cls"
    "force-app/main/default/classes/queue/Backoff.cls"
    "force-app/main/default/classes/queue/BackoffFactory.cls"
    "force-app/main/default/classes/batch/BatchableBuilder.cls"
    "force-app/main/default/classes/cleanup/AsyncResultCleanupBatch.cls"
    "force-app/main/default/classes/schedule/SchedulableBuilder.cls"
    "force-app/main/default/classes/schedule/CronBuilder.cls"
    "force-app/main/default/classes/mocks/AsyncMock.cls"
)

api_surface_files() {
    printf '%s\n' "${API_SURFACE_FILES[@]}"
}

# sed -i.bak is portable across GNU (Linux/CI) and BSD (macOS) sed; the bare
# `sed -i ''` form only works on BSD and breaks on GNU.
api_surface_sed() {
    local expr="$1" file="$2"
    sed -i.bak "$expr" "$file"
    rm -f "$file.bak"
}

globalize_api_surface() {
    local file
    for file in "${API_SURFACE_FILES[@]}"; do
        if [ ! -f "$file" ]; then
            echo "Error: API surface file not found: $file" >&2
            return 1
        fi
        api_surface_sed 's/public /global /g' "$file"
    done

    revert_internal_wiring
}

# The blanket rename also hits members that must stay namespace-internal. Anything
# returning or accepting a type that is not itself global has to come back, or the
# package will not compile.
revert_internal_wiring() {
    api_surface_sed 's/global QueueableManager\.EnqueueType/public QueueableManager.EnqueueType/g' \
        "force-app/main/default/classes/Async.cls"
    api_surface_sed 's/global QueueableChainState setEnqueueType/public QueueableChainState setEnqueueType/g' \
        "force-app/main/default/classes/Async.cls"
    # Built by BatchFailureRecorder from a failure row. A subscriber receives the context, it never
    # constructs one, and a global constructor can never be withdrawn.
    api_surface_sed 's/global FailureContext(AsyncResult__c batchFailure)/public FailureContext(AsyncResult__c batchFailure)/g' \
        "force-app/main/default/classes/Async.cls"
    api_surface_sed 's/global void enqueue(QueueableChain chain)/public void enqueue(QueueableChain chain)/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"

    # Enqueue-time snapshot plumbing. QueueableChain, QueueableManager and ChunkJob call these
    # across class boundaries so they cannot be protected, but a subscriber has no use for them
    # and a global member can never be withdrawn. See dev/docs/api-evolution.md.
    api_surface_sed 's/global void captureEnqueuedState(/public void captureEnqueuedState(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global Boolean canRestoreEnqueuedState(/public Boolean canRestoreEnqueuedState(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global QueueableJob restoreEnqueuedState(/public QueueableJob restoreEnqueuedState(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global void recordConfigurationWarning(/public void recordConfigurationWarning(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global QueueableJob copyWithoutRuntimeState(/public QueueableJob copyWithoutRuntimeState(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"

    # Requeue bookkeeping. AsyncRequeue and QueueableChain write these across class boundaries, but
    # a subscriber reads them from AsyncResult__c instead, and a global field can never be withdrawn.
    api_surface_sed 's/global String requeuePayload;/public String requeuePayload;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global String requeueStatus;/public String requeueStatus;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global Integer requeuePayloadSize;/public Integer requeuePayloadSize;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global Id requeuedFromResultId;/public Id requeuedFromResultId;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"

    # Timeline plumbing. QueueableChain sets these across class boundaries; a subscriber reads
    # the same facts from AsyncResult__c. jobName, chainName and links stay global on purpose:
    # a subscriber job may read what it was given on the builder.
    api_surface_sed 's/global Boolean nextInChain = false;/public Boolean nextInChain = false;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global String addedByCustomJobId;/public String addedByCustomJobId;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global Datetime startedAt;/public Datetime startedAt;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global Integer recordLinksWritten = 0;/public Integer recordLinksWritten = 0;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global Id cronTriggerId;/public Id cronTriggerId;/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global void linkRecords(/public void linkRecords(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global void linkExternalRecords(/public void linkExternalRecords(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
    api_surface_sed 's/global void addLinks(/public void addLinks(/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"


    api_surface_sed 's/global ChunkRun getRun(/public ChunkRun getRun(/g' \
        "force-app/main/default/classes/queue/ChunkJob.cls"
    api_surface_sed 's/global ChunkJob nextPageOrNull(/public ChunkJob nextPageOrNull(/g' \
        "force-app/main/default/classes/queue/ChunkJob.cls"

    api_surface_sed 's/global ChunkBuilder(ChunkJob job, ChunkSource source, Async.Result previousJob)/public ChunkBuilder(ChunkJob job, ChunkSource source, Async.Result previousJob)/g' \
        "force-app/main/default/classes/queue/ChunkBuilder.cls"
    api_surface_sed 's/global QueueableBuilder(QueueableJob job, Async.Result previousJob)/public QueueableBuilder(QueueableJob job, Async.Result previousJob)/g' \
        "force-app/main/default/classes/queue/QueueableBuilder.cls"

    # Schedule plumbing. Only the library's own schedulables call these; a subscriber goes through
    # asSchedulable().
    api_surface_sed 's/global QueueableJob getJob(/public QueueableJob getJob(/g' \
        "force-app/main/default/classes/queue/QueueableBuilder.cls"
    api_surface_sed 's/global void assertSchedulable(/public void assertSchedulable(/g' \
        "force-app/main/default/classes/queue/QueueableBuilder.cls"
    api_surface_sed 's/global ChunkJob getJob(/public ChunkJob getJob(/g' \
        "force-app/main/default/classes/queue/ChunkBuilder.cls"
    api_surface_sed 's/global Integer getChunkSize(/public Integer getChunkSize(/g' \
        "force-app/main/default/classes/queue/ChunkBuilder.cls"
    api_surface_sed 's/global void prepareForSchedule(/public void prepareForSchedule(/g' \
        "force-app/main/default/classes/queue/ChunkBuilder.cls"
    api_surface_sed 's/global SchedulableBuilder(ChunkBuilder builder)/public SchedulableBuilder(ChunkBuilder builder)/g' \
        "force-app/main/default/classes/schedule/SchedulableBuilder.cls"
    api_surface_sed 's/global virtual ChunkSource sourceForSchedule(/public virtual ChunkSource sourceForSchedule(/g' \
        "force-app/main/default/classes/queue/ChunkSource.cls"
    api_surface_sed 's/global virtual ChunkSource sourceForPages(/public virtual ChunkSource sourceForPages(/g' \
        "force-app/main/default/classes/queue/ChunkSource.cls"

    # The blanket rename rewrites the "public override ..." guidance string inside
    # QueueableJob.cloneJob(); restore it so consumers get correct override syntax.
    api_surface_sed 's/global override QueueableJob cloneForDeepCopy/public override QueueableJob cloneForDeepCopy/g' \
        "force-app/main/default/classes/queue/QueueableJob.cls"
}
