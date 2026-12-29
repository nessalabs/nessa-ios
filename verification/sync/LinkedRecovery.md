# Linked inbox recovery over a delayed relay

- [test] `linkedInboxWAN` pairs with the local gateway. The foreground inbox
  must load both seeded sessions on direct and recover the same sessions
  over the configured relay after direct traffic stops in both directions.
- [test] Every `linkedInboxWAN` sample must complete a fresh authenticated
  catalogue read in under 3 seconds at 0–120 ms RTT, or under 4 seconds
  above 120 ms RTT or with an injected first relay failure. The selected
  scenario sets the limit before the outage. An unexpected retry on a
  normal path still counts against 3 seconds. The app owns retry and backoff.
- [test] `linkedRecoveryBudgetBoundaries` checks both cutoffs and the
  classification of the latency and forced retry profiles without a gateway.

## Run on macOS

From the iOS checkout with the matching Nessa native package installed, run

```sh
NESSA_WAN_RUNS=5 ./verification/sync/run-linked-recovery.sh
```

The runner builds the Rust server's library tests from the adjacent
`../nessa-agent` checkout. Set `NESSA_AGENT_ROOT` for another checkout or
`NESSA_WAN_GATEWAY` for an absolute path to an existing test executable.
By default the runner takes three samples per scenario. For a single sample
with an existing executable, export `NESSA_WAN_GATEWAY` and run

```sh
NESSA_WAN_RTT=80 NESSA_WAN_FAIL_FIRST=1 swift test --filter linkedInboxWAN
```

The Swift test runs the foreground iOS client code on macOS. Its child hosts
the local relay and gateway. Each sample uses a new invitation, temporary
private storage, owner approval and an active receiver. The client connects
through `DesktopLinking`, `LinkedDesktopProducts`, `NativeLinkedProducts` and
the vendored native library. It uses an in-memory signed-in Cloud account
and redirects the two addresses to loopback forwarding sockets.
The real inbox watcher and `ConnectionRecovery` own reconnection. The wait
observer records the requested delay and delegates to `SystemRecoveryWait`.

The direct adapter stops accepting new connections and discards subsequent
traffic on the existing connection. The test sends no path hint. The relay
adapter holds initial bytes for one RTT to approximate TCP setup and delays
each direction by half the RTT. In the retry case it closes the first accepted
relay socket after the setup delay, then requires a second attempt and a
500 ms backoff request. All subsequent sessions use the original pairing.

All times start at direct traffic loss. `redial` marks the first new native
open, `ready` the reconnected inbox with a new connection revision, and
`read` a further authenticated `sessions.list` response. The response must
contain both seeded conversation IDs and the relay must carry bytes both
ways. Each Swift sample prints its limit in milliseconds and fails at or
above that limit. The runner exits nonzero on the first failed test or
if measurements are missing. Medians summarize the runs without masking
a single slow recovery.

The simulated delay applies to the phone-to-relay stream. The gateway's
relay registration stays local. These measurements exclude radio wakeup,
mobile suspension, packet loss on the relay, bandwidth limits, jitter and
a change in the OS network path. They do not measure a rendered screen.

## Local results

Five samples per scenario on one Mac with native package `49823537b`.
All 30 runs recovered both seeded IDs. Times are in milliseconds.

| RTT | First relay connection | Median redial | Median ready | Median read | Slowest read | Reads within target |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 0 | Accepted | 1,616 | 1,854 | 1,949 | 1,951 | 5/5 |
| 40 | Accepted | 1,616 | 2,174 | 2,311 | 2,324 | 5/5 |
| 80 | Accepted | 1,614 | 2,441 | 2,623 | 2,643 | 5/5 |
| 120 | Accepted | 1,616 | 2,722 | 2,945 | 2,951 | 5/5 |
| 200 | Accepted | 1,614 | 3,282 | 3,592 | 3,599 | 5/5 |
| 80 | Closed during setup | 1,615 | 3,286 | 3,474 | 3,482 | 5/5 |

The slowest successful read at 120 ms left 49 ms of margin. At 80 ms,
losing the first relay connection added 851 ms to the median, including
one request for a 500 ms wait. Five samples per profile cannot establish
a production latency percentile.
