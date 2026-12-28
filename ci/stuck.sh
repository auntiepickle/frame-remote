#!/usr/bin/env bash
# Beside a walk through the screens: looks every few seconds at what the app's main thread does. At rest it waits in its run loop, and
# then `sample` finds it there nearly every time. If less than a tenth of the looks find it there, twice in a row, what it was doing is
# kept in <folder>/stuck-<n>.txt. Each of these files is something to look at. <folder>/stuck.log has a line for each look.
#   stuck.sh <folder>      runs until it is stopped, and keeps no more than twelve
set -uo pipefail
folder=$1 count=0 last="" missed=0
look="$(mktemp)"
trap 'rm -f "$look"' EXIT
while (( count < 12 )); do
  sleep 5
  pid="$(pgrep -f '/FrameRemote\.app/FrameRemote( |$)' | head -1)"
  if [[ -z "$pid" ]]; then echo "$(date -u +%T) not there" >> "$folder/stuck.log"; continue; fi
  [[ "$pid" == "$last" ]] || missed=0
  last=$pid
  : > "$look"
  sample "$pid" 1 10 -mayDie -file "$look" > "$look.said" 2>&1 || true
  # Only the main thread, the first one in the list: how often it was looked at, and how often it waited.
  read -r all rest < <(awk '/Thread_/ { n++; if (n == 1) { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) { all = $i; break } } }
    n == 1 && /__CFRunLoopServiceMachPort/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) { rest += $i; break } }
    END { print all + 0, rest + 0 }' "$look")
  echo "$(date -u +%T) $pid looks $all at rest $rest $(ps -o pcpu=,etime= -p "$pid" | tr -s ' ') $( ((all)) || tail -1 "$look.said")" >> "$folder/stuck.log"
  (( all > 0 )) || continue
  if (( rest * 10 >= all )); then missed=0; continue; fi
  missed=$((missed + 1))
  if (( missed >= 2 )); then
    count=$((count + 1)) missed=0
    { date -u; ps -o pid,pcpu,etime,args -p "$pid"; cat "$look"; } > "$folder/stuck-$count.txt"
    echo "::warning::The app's main thread did not come to rest (stuck-$count)"
  fi
done
