#!/bin/bash
# Terminal 3: start BEFORE booting. Records the phone's kernel log to ~/se1-work/boot-kmsg.log
source "$(dirname "$0")/env.sh"
say "Listening for the phone's kernel log on port 5556 (Ctrl+C to stop)"
nc -l 5556 > "$SE1_WORK/boot-kmsg.log"
