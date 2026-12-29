#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ -z "${NESSA_WAN_GATEWAY:-}" ]]; then
  gateway=$(cd "${NESSA_AGENT_ROOT:-../nessa-agent}" &&
    cargo test --locked -p nessa-server --lib --no-run --message-format=json-render-diagnostics |
      python3 -c '
import json, sys
paths = [event["executable"] for event in map(json.loads, sys.stdin)
         if event.get("executable") and event["target"]["name"] == "nessa_server"]
assert len(paths) == 1, paths
print(paths[0])
')
  export NESSA_WAN_GATEWAY="$gateway"
fi
[[ "$NESSA_WAN_GATEWAY" = /* && -x "$NESSA_WAN_GATEWAY" ]] || {
  echo "Set NESSA_WAN_GATEWAY to an absolute nessa-server library test executable" >&2
  exit 1
}
runs=${NESSA_WAN_RUNS:-3}
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || exit 2
log=$(mktemp)
trap 'rm -f "$log"' EXIT
flags=()
for ((i=0; i<runs; i++)); do
  for scenario in 0 40 80 120 200 retry; do
    export NESSA_WAN_RTT="$scenario" NESSA_WAN_FAIL_FIRST=0
    if [[ "$scenario" == retry ]]; then
      export NESSA_WAN_RTT=80 NESSA_WAN_FAIL_FIRST=1
    fi
    swift test ${flags[@]+"${flags[@]}"} --filter linkedInboxWAN | tee -a "$log"
    flags=(--skip-build)
  done
done
python3 - "$log" "$runs" <<'PY'
import collections, statistics, sys
groups = collections.defaultdict(list)
for line in open(sys.argv[1]):
    if line.startswith("ios_wan_ms "):
        sample = dict(item.split("=") for item in line.split()[1:])
        groups[int(sample["rtt"]), sample["fail_first"]].append(sample)
if len(groups) != 6 or any(len(rows) != int(sys.argv[2]) for rows in groups.values()):
    sys.exit("Missing linked inbox measurements")
print("RTT_ms fail_first redial_median_ms ready_median_ms read_median_ms read_max_ms budget_ms samples")
for (rtt, fail), rows in sorted(groups.items()):
    def times(key):
        return [int(row[key]) for row in rows]
    print(rtt, fail, *(statistics.median(times(k)) for k in ("redial", "ready", "read")),
          max(times("read")), rows[0]["budget_ms"], len(rows))
PY
