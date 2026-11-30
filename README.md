# Important Info

You can limit the resource usage (eg. RAM) in BESU_OPTS in the Advanced Configuration. Just pass it the standard JVM memory arguments. 

Looks like this:
```
-Xms8G -Xmx12G
```

This package by default uses the newer BONSAI storage structure. You can switch it to the older FOREST one in the Settings. Does require a resync and potentially a volume removal. 
# Used Ports

| Port | Used For | Exposed |
| ---- | -------- | ------- |
| 8545 | JSON-RPC | No      |
| 8546 | WebSocket| No      |
| 8551 | Engine API | No      |
| 9545 | Metrics  | No      |
| 30414 | Peer Traffic| Yes  |

# General

This DAppNode package uses the Besu Execution Client. 

# Node status

The package reports Besu's sync phase (snap sync state download, healing, chain download, waiting for the consensus client) to the DAppNode dashboard through its Docker healthcheck, which prints one JSON status line. The script is `besu/node-status.sh`, installed in the image as `/usr/local/bin/node-status`. Its test is `test/node_status_test.sh`: run `sh test/node_status_test.sh` with a clone of `dappnode/staker-package-scripts` next to this repository, or point `NODE_STATUS_TOOLS` at its `scripts/node_status_tools.sh`.

# License

This repository is offered under the Apache 2.0 license. See LICENSE for details.
