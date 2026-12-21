# VM test harness

Boots a whiteblossom image in QEMU on the serial console with a virtual GPU,
so GUI flows (firstboot, GDM) can be driven and screenshotted without hardware.

| File | Purpose |
|---|---|
| `setup-vm.sh` | Build `root.img`, `vmlinuz`, `initramfs.img` from a container image (run as root) |
| `run-vm.sh` | Boot them (`mise run vm:run`, inside tmux) |
| `type.sh` | Type text into the VM via the QEMU monitor (`mise run vm:type -- "text"`) |
| `vm.env` | `OSTREE_ARG=...` written by `setup-vm.sh` |

The image is an ostree deployment, so the kernel needs
`ostree=/ostree/boot.0/default/<bootcsum>/0` on the command line - `run-vm.sh`
takes it from `vm.env`. `setup-vm.sh` also disables composefs in the
initramfs, because the hand-built tree has no composefs image.

Drive the GUI from the tmux pane: `C-a c` switches to the QEMU monitor,
`screendump /tmp/shot.ppm` captures the screen (convert with `magick`), and
`sendkey ret|tab|<char>` injects keys.

Background and the failure modes we hit: `skills/whiteblossom-os-dev/references/vm-testing.md`.
