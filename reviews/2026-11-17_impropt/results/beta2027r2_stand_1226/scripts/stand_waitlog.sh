#!/bin/bash
# waitlog.sh <log name> <end text>: waits for the end text in <STAND>\out\<log>.log
for i in $(seq 1 1200); do
  ssh -o ConnectTimeout=10 -o BatchMode=yes $STAND "findstr /c:\"$2\" E:\\beta27\\out\\$1.log" 2>/dev/null | grep -q . && break; sleep 20; done
ssh -o BatchMode=yes $STAND "type E:\\beta27\\out\\$1.log" | tr -d '\r' | tail -${3:-60}
