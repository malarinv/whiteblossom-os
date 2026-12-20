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
