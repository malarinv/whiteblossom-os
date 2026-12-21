#!/bin/bash
# Boot the VM root image built by vm/setup-vm.sh.
# Run inside tmux (e.g. `mise run vm:run`), the serial console is on stdio.
set -euo pipefail
dir=$(dirname "$(readlink -f "$0")")
cd "$dir"

if [ -f vm.env ]; then
    # shellcheck disable=SC1091
    . ./vm.env
fi
: "${OSTREE_ARG:?vm.env missing OSTREE_ARG - see vm/README.md}"

exec qemu-system-x86_64 -enable-kvm -m 4096 -smp 4 -cpu host \
    -kernel vmlinuz \
    -initrd initramfs.img \
    -append "root=/dev/vda rw rootfstype=ext4 console=ttyS0 selinux=0 systemd.unit=graphical.target ${OSTREE_ARG}" \
    -drive file=root.img,format=raw,if=virtio,cache=unsafe \
    -netdev user,id=net0,hostfwd=tcp::2222-:22 \
    -device virtio-net-pci,netdev=net0 \
    -device virtio-vga \
    -nographic
