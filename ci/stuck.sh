#!/usr/bin/env bash
# Beside a walk through the screens: whenever the app has kept a processor busy for 15 s without a pause, it writes down what the app was
# doing then, into <folder>/stuck-<n>.txt. An app at rest does nothing, so each of these files is a fault to look at.
#   stuck.sh <folder>      runs until it is stopped, and takes no more than eight
set -uo pipefail
folder=$1 busy=0 last="" count=0
while (( count < 8 )); do
  sleep 3
  read -r pid share < <(ps -Axo pid=,pcpu=,comm= | awk '$3 ~ /FrameRemote\.app\/FrameRemote$/ { print $1, int($2); exit }') || true
  if [[ -z "${pid:-}" || "$pid" != "$last" ]]; then last=${pid:-} busy=0; continue; fi
  if (( share >= 80 )); then busy=$((busy + 1)); else busy=0; fi
  if (( busy >= 5 )); then
    count=$((count + 1)) busy=0
    { date -u; ps -o pid,pcpu,time,args -p "$pid"; } > "$folder/stuck-$count.txt"
    sample "$pid" 3 -mayDie -file "$folder/stuck-$count.sample.txt" > /dev/null 2>&1 || true
    echo "::warning::The app kept a processor busy for 15 s (stuck-$count)"
  fi
done
