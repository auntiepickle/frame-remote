#!/usr/bin/env bash
# Beside a walk through the screens: looks every few seconds at what the app's main thread does. At rest it waits in its run loop. If it
# is not found there twice in a row, 10 s apart, it stands still or never comes to an end, and what it was doing is kept in
# <folder>/stuck-<n>.txt. Each of these files is something to look at.
#   stuck.sh <folder>      runs until it is stopped, and keeps no more than twelve
set -uo pipefail
folder=$1 count=0 last="" missed=0
look="$(mktemp)"
trap 'rm -f "$look"' EXIT
while (( count < 12 )); do
  sleep 7
  pid="$(ps -Axo pid=,comm= | awk '$2 ~ /FrameRemote\.app\/FrameRemote$/ { print $1; exit }')"
  [[ -n "$pid" ]] || continue
  [[ "$pid" == "$last" ]] || missed=0
  last=$pid
  sample "$pid" 1 -mayDie -file "$look" > /dev/null 2>&1 || continue
  # Only the main thread: the first one in the list.
  main="$(awk '/Thread_/ { n++ } n == 1' "$look")"
  [[ -n "$main" ]] || continue
  if grep -q '__CFRunLoopServiceMachPort' <<< "$main"; then missed=0; continue; fi
  missed=$((missed + 1))
  if (( missed >= 2 )); then
    count=$((count + 1)) missed=0
    { date -u; ps -o pid,pcpu,etime,args -p "$pid"; cat "$look"; } > "$folder/stuck-$count.txt"
    echo "::warning::The app's main thread did not come to rest (stuck-$count)"
  fi
done
