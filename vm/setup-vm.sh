#!/bin/bash
# Build a bootable VM root image from a whiteblossom container image.
#
# The container rootfs is laid out as an ostree deployment and written into an
# ext4 image with `mke2fs -d`, so no loop mount is needed. Run as root: the
# extraction must preserve ownership. The image itself may live in the
# caller's podman storage - run the script with `runuser -u <user> -- podman`
# semantics by invoking it as root after loading the image there, or adapt it.
#
# usage: sudo ROOT_PASSWORD=secret vm/setup-vm.sh [IMAGE]
#
# Afterwards boot it with vm/run-vm.sh inside tmux.
set -euxo pipefail

image=${1:-localhost/whiteblossom:latest}
dir=$(dirname "$(readlink -f "$0")")
cd "$dir"

rm -rf tree rootfs.tar vmlinuz initramfs.img root.img vm.env

podman create --name wbvm-build "$image"
podman export wbvm-build > rootfs.tar
podman rm wbvm-build

c=$(sha256sum rootfs.tar | cut -c1-64)
deploy=$c.0
mkdir -p "tree/ostree/deploy/default/deploy/$deploy" \
         tree/ostree/deploy/default/var \
         "tree/ostree/boot.0/default/$c"
tar -C "tree/ostree/deploy/default/deploy/$deploy" -xf rootfs.tar
# Three levels: /ostree/boot.0/default/<c>/0 -> ../../../deploy/default/deploy/<c>.0
ln -s "../../../deploy/default/deploy/$deploy" "tree/ostree/boot.0/default/$c/0"

kdir=$(ls -d "tree/ostree/deploy/default/deploy/$deploy/usr/lib/modules/"*/ | head -1)
cp "${kdir}vmlinuz"* vmlinuz
cp "${kdir}initramfs"*.img initramfs.img

# Optional root password for the serial console (the image has no users).
if [ -n "${ROOT_PASSWORD:-}" ]; then
    hash=$(openssl passwd -6 -salt vm "$ROOT_PASSWORD")
    sed -i "s|^root:[^:]*:|root:${hash}:|" "tree/ostree/deploy/default/deploy/$deploy/etc/shadow"
fi

# The bootc initramfs is a composefs one, but this hand-built tree has no
# composefs image, so ostree-prepare-root fails to mount it. The initramfs is
# [early cpio][zstd-compressed main cpio]: split it, disable composefs in
# prepare-root.conf and reassemble.
tmp=$(mktemp -d)
/usr/lib/dracut/skipcpio initramfs.img > "$tmp/main.cpio.zst"
prefix=$(( $(stat -c %s initramfs.img) - $(stat -c %s "$tmp/main.cpio.zst") ))
head -c "$prefix" initramfs.img > "$tmp/early.cpio"
# The zstd stream can have a trailing segment; the payload is still complete.
zstd -d -c "$tmp/main.cpio.zst" > "$tmp/main.cpio" || true
mkdir "$tmp/main"
( cd "$tmp/main" && cpio -idm --quiet < "$tmp/main.cpio" )
printf '[composefs]\nenabled = no\n[sysroot]\nreadonly = true\n' > "$tmp/main/usr/lib/ostree/prepare-root.conf"
( cd "$tmp/main" && find . -print0 | cpio --null -o -H newc --quiet | zstd -q > "$tmp/main-new.cpio.zst" )
cat "$tmp/early.cpio" "$tmp/main-new.cpio.zst" > initramfs.img
rm -rf "$tmp"

truncate -s 30G root.img
mkfs.ext4 -q -d tree root.img
rm -rf tree rootfs.tar
printf 'OSTREE_ARG=ostree=/ostree/boot.0/default/%s/0\n' "$c" > vm.env
ls -lh vmlinuz initramfs.img root.img vm.env
