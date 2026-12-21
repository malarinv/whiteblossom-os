#!/bin/bash
# Type text into the VM through the QEMU monitor (sendkey), one key at a time.
# usage: vm/type.sh "text"
# Requires the VM to run in the tmux session named "wbvm" (see vm/run-vm.sh).
set -euo pipefail
session=${VM_TMUX_SESSION:-wbvm}
text=${1:?usage: type.sh "text"}

tmux send-keys -t "$session" C-a; sleep 0.3
tmux send-keys -t "$session" c; sleep 0.3
for ((i = 0; i < ${#text}; i++)); do
    ch=${text:i:1}
    case "$ch" in
        [a-z0-9]) key=$ch ;;
        [A-Z]) key=shift-$(echo "$ch" | tr 'A-Z' 'a-z') ;;
        ' ') key=spc ;;
        .) key=dot ;;
        -) key=minus ;;
        @) key=shift-2 ;;
        *) echo "skipping unsupported character: $ch" >&2; continue ;;
    esac
    tmux send-keys -t "$session" "sendkey $key" Enter
    sleep 0.15
done
tmux send-keys -t "$session" C-a; sleep 0.3
tmux send-keys -t "$session" c
