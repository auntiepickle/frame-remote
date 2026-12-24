#!/usr/bin/env bash
# Starts the two pretend frames that the tests and the pictures want, and waits until they answer: 8080 with its drawn pieces, 8081
# with four paintings on the wall and all that a new frame can do. They run until the machine is given back.
set -euo pipefail
cd "$(dirname "$0")/.."
all="$(python3 -c 'import sys; sys.path.insert(0, "ci"); import fakeframe; print(",".join(fakeframe.CAN))')"
nohup python3 ci/fakeframe.py --port 8080 > fakeframe.log 2>&1 &
nohup python3 ci/fakeframe.py --port 8081 --paintings --can "$all" > fakeframe-paintings.log 2>&1 &
for port in 8080 8081; do
  for _ in {1..30}; do
    curl -fsS -m 2 -o /dev/null "http://localhost:$port/health" && break
    sleep 1
  done
  curl -fsS -m 5 -o /dev/null "http://localhost:$port/state" || { cat fakeframe*.log; exit 1; }
done
