#!/bin/sh

# Node status report of the Besu execution client, run as the Docker healthcheck.
# Prints one JSON line (see node_status_tools.sh in dappnode/staker-package-scripts)
# telling the sync phase only Besu knows; the dappmanager decides by itself whether
# the node is synced, waiting for the consensus client or stalled.
#
# Signals (Besu 26.11):
#   - eth_syncing is false once the initial sync is done, and an object
#     {startingBlock, currentBlock, highestBlock} for the whole snap sync, where
#     currentBlock is the last block whose body and receipts the chain download stored.
#   - besu_synchronizer_sync_duration_count{name=<phase>} exists from the moment a
#     snap sync phase starts in this process, 0 while it runs and 1 once it ended.
#   - besu_synchronizer_fast_sync_pivot_block_current is the snap sync pivot block,
#     0 until the consensus client gave one.
#
# Environment:
#   NODE_STATUS_TOOLS: Path of node_status_tools.sh (default /etc/profile.d/node_status_tools.sh)
#   BESU_METRICS_PORT: Metrics port, read by Besu itself as well (default 9545)
#   NS_TIMEOUT: Timeout in seconds of each request (default 2)

# shellcheck source=/dev/null
. "${NODE_STATUS_TOOLS:-/etc/profile.d/node_status_tools.sh}" || exit 1

# A handful of calls stay well inside the 10 s healthcheck timeout
NS_TIMEOUT=${NS_TIMEOUT:-2}
METRICS_URL="http://127.0.0.1:${BESU_METRICS_PORT:-9545}/metrics"
BACKGROUND="Finishing background sync tasks"

# The JSON-RPC does not answer yet: Besu is still opening its database
if ! syncing=$(ns_rpc eth_syncing); then
    ns_emit starting
    exit $?
fi

state=syncing
[ "$syncing" = false ] && state=synced

# Value of a sync duration timer: 0 while the phase runs, 1 once it ended, nothing when
# the phase never started in this process
timer() {
    printf '%s\n' "$metrics" | ns_metric besu_synchronizer_sync_duration_count "name=$1"
}

# Every call below can take NS_TIMEOUT seconds: stop at the first one that fails
set --
answered=false
if head=$(ns_block_head); then
    # shellcheck disable=SC2086 # head is "height=<n> headTime=<n>"
    set -- $head
    if peers=$(ns_rpc net_peerCount); then
        set -- "$@" peers="$(ns_json_get "$peers")"
        answered=true
    fi
fi

# Synced, or nothing more to learn
if [ "$state" = synced ] || [ "$answered" = false ]; then
    ns_emit "$state" "$@"
    exit $?
fi

# eth_syncing is an object while the snap sync runs: work that may go on near the head
set -- "$@" background="$BACKGROUND"

# Only the lines read below, so that each lookup scans a few lines
metrics=$(ns_http_get "$METRICS_URL" |
    grep -E '^besu_synchronizer_(sync_duration_count|fast_sync_pivot_block_current)[{ ]')
total=$(timer TOTAL_SYNC_DURATION)

# The sync already ended in this process: nothing to add
if [ -n "$total" ] && [ "$total" != 0 ]; then
    ns_emit syncing "$@"
    exit $?
fi

world_state=$(timer SNAP_INITIAL_WORLD_STATE_DOWNLOAD_DURATION)
healing=$(timer SNAP_WORLD_STATE_HEALING_DURATION)
flat_heal=$(timer FLAT_DB_HEAL)
chain=$(timer CHAIN_DOWNLOAD_DURATION)
pivot=$(ns_hex_to_dec "$(printf '%s\n' "$metrics" | ns_metric besu_synchronizer_fast_sync_pivot_block_current)") ||
    pivot=0
[ "$pivot" -gt 0 ] && set -- "$@" detail="Pivot block:$pivot"

# The world state and the chain download in parallel; the state takes longer, so it names the phase
if [ "$world_state" = 0 ]; then
    ns_emit syncing phase="Downloading state" "$@"
    exit $?
fi
if [ "$healing" = 0 ]; then
    ns_emit syncing phase="Healing state" "$@"
    exit $?
fi
if [ "$flat_heal" = 0 ]; then
    ns_emit syncing phase="Healing the flat database" "$@"
    exit $?
fi

if [ "$chain" = 0 ]; then
    starting=$(ns_hex_to_dec "$(ns_json_get "$syncing" .startingBlock)") || starting=0
    current=$(ns_hex_to_dec "$(ns_json_get "$syncing" .currentBlock)") || current=0
    highest=$(ns_hex_to_dec "$(ns_json_get "$syncing" .highestBlock)") || highest=0
    # Headers are downloaded backwards from the pivot first; only the bodies and receipts
    # that follow move currentBlock
    if [ "$current" -le "$starting" ]; then
        ns_emit syncing phase="Downloading block headers" "$@"
        exit $?
    fi
    # The chain download runs up to the pivot
    target=$pivot
    [ "$target" -gt "$current" ] || target=$highest
    [ "$target" -gt "$current" ] || target=""
    ns_emit syncing phase="Downloading blocks" position="$current" target="$target" "$@"
    exit $?
fi

# The sync runs (its timer exists, so the metrics answered) but neither download started:
# no pivot block yet, which comes from the consensus client
if [ "$total" = 0 ] && [ -z "$world_state" ] && [ -z "$chain" ] && [ "$pivot" -eq 0 ]; then
    ns_emit syncing awaitingTarget=true "$@"
    exit $?
fi

ns_emit syncing "$@"
exit $?
