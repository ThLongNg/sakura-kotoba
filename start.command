#!/bin/bash
cd "$(dirname "$0")"
if ! lsof -i :47890 -sTCP:LISTEN >/dev/null 2>&1; then
  nohup python3 server.py >/tmp/sakura-kotoba.log 2>&1 &
  sleep 1
fi
open "http://127.0.0.1:47890"
