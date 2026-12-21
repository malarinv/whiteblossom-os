# Testing images in QEMU

Use this when a change must be observed at runtime, especially GUI behavior
(GDM, GNOME Initial Setup, Plasma).

## Boot a prepared root image headless

```bash
qemu-system-x86_64 -enable-kvm -m 4096 -smp 4 -cpu host \
  -kernel /boot/ostree/<deployment>/vmlinuz-<ver> \
  -initrd /boot/ostree/<deployment>/initramfs-<ver>.img \
  -append "root=/dev/vda rw rootfstype=ext4 console=ttyS0 selinux=0 systemd.unit=graphical.target" \
  -drive file=root.img,format=raw,if=virtio,cache=unsafe \
  -netdev user,id=net0,hostfwd=tcp::2222-:22 -device virtio-net-pci,netdev=net0 \
  -device virtio-vga -nographic
```

`-nographic` keeps the serial console on stdio while `virtio-vga` still provides a
DRM device for the graphical session; `screendump` works on that framebuffer.
Run it inside tmux so it survives and can be scripted.

## Screen: `screendump`

Switch the QEMU mux to the monitor with `Ctrl-a c` (send `C-a` then `c` via
`tmux send-keys`), then:

```
screendump /tmp/gui.ppm
```

Copy the PPM out of the host, convert and view it:

```bash
magick /tmp/gui.ppm /tmp/gui.png     # ImageMagick
```

Then read the PNG with the image reader. Switch back with `Ctrl-a c`.

## Input: `sendkey`

In the monitor:

```
sendkey ret          # Enter
sendkey tab
sendkey down
sendkey shift-m      # capital M
sendkey dot          # .
sendkey spc          # space
```

Type strings one character at a time (`sendkey <key>`, short pause between).
The relative PS/2 pointer is unreliable under Wayland (pointer acceleration),
so prefer keyboard navigation: Tab moves focus, Enter activates. In GISS the
focus order per page is typically widget(s) → Previous → Next.

## Reliable shell access inside the guest

The serial console mangles long commands (line-editor and baud-rate
interleaving). Instead:

- Add `hostfwd=tcp::2222-:22` to the QEMU netdev and `ssh -p 2222 root@localhost`
  from the host. Password login for root is disabled; install a public key first.
- Install the key while the VM is **stopped**:
  `mount -o loop root.img /mnt/vmroot`, write
  `/mnt/vmroot/var/roothome/.ssh/authorized_keys` (`/root` is a symlink to
  `/var/roothome`), umount.
- **Never** mount the image while QEMU runs - the host and guest would write the
  same filesystem (corruption, silently stale binaries).

## Reading logs after a failed GUI run

- journald is volatile in these test images: read logs before rebooting.
- Trace D-Bus with `busctl monitor org.freedesktop.home1 org.freedesktop.Accounts
  > /tmp/mon.log 2>&1` started over SSH (`setsid ... &`, redirect all fds), not on
  the serial console. Method calls appear as `Member=<Name>` with a `MESSAGE`
  block containing the arguments - that is how the GISS homed call was found.

## Web console alternative

`just run-vm-qcow2 <variant>` runs the `qemux/qemu` container with noVNC on
`http://localhost:8006` (tunnel the port if the VM runs elsewhere). Good for a
human clicking through a wizard; requires rootful podman to build the qcow2 first.

## Booting a hand-built root image (no bib)

`bootc-image-builder` needs rootful podman; where that is unavailable, build the
root image yourself from the container:

1. `podman create --name wb <image> && podman export wb > rootfs.tar`.
2. Lay it out as an ostree deployment inside a tree directory (as root, so the
   files keep their owners):
   `tree/ostree/deploy/default/deploy/<c>.0/` = the extracted rootfs,
   `tree/ostree/deploy/default/var/`, and
   `tree/ostree/boot.0/default/<c>/0 -> ../../../deploy/default/deploy/<c>.0`
   - **three** `..` levels; two silently leaves a dangling link.
   `<c>` can be any checksum (`sha256sum rootfs.tar`) as long as both names use it.
3. `truncate -s 30G root.img && mkfs.ext4 -q -d tree root.img` - `mke2fs -d`
   populates from the tree and writes the uid/gid numbers, so no loop mount or
   root privileges are needed beyond the extraction.
4. Boot the image's own kernel (`usr/lib/modules/<ver>/vmlinuz`) and
   `initramfs.img` with
   `-append "root=/dev/vda rw rootfstype=ext4 console=ttyS0 selinux=0 systemd.unit=graphical.target ostree=/ostree/boot.0/default/<c>/0"`.
   `ostree-prepare-root` is skipped without the `ostree=` argument.
5. Yellow images are composefs: `prepare-root.conf` has `composefs.enabled = yes`
   but the hand-built tree has no composefs image, so the mount fails. The initramfs
   is `[early cpio][zstd-compressed main cpio]`; split it with
   `/usr/lib/dracut/skipcpio`, decompress, extract, set
   `[composefs]\nenabled = no\n[sysroot]\nreadonly = true`, repack, and prepend the
   original early segment.

Set a root password in the image before booting so the serial console gives you
a shell: write the hash directly into `<deployment>/etc/shadow` (`chpasswd -R`
fails). Console login is on ttyS0; the GUI is on tty1.

Drive the GUI from the QEMU monitor in tmux: `C-a c` toggles monitor/serial,
`screendump /tmp/x.ppm`, `sendkey ret|tab|<char>`. Convert the PPM on the host
(`magick`). A `type.sh` helper loops characters through `sendkey`; only
`[a-z0-9]`, uppercase (`shift-<char>`), space, dot, minus and `@` are mapped.
In GISS the focus order is widget(s) → Previous → Next, and Next activates with
Enter.
