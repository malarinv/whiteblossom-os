# Boot chain, upgrades and SELinux

Use this when an installed system fails to boot after an upgrade, drops a
staged deployment, or boots into emergency mode.

## How an installed system is mounted

- `/` is a composefs overlay, read-only.
- `/sysroot` is the physical root, bind-mounted read-only (the ext4
  superblock is rw; only the bind is ro).
- `/etc` and `/var` are rw bind mounts of the same filesystem.
- `/boot` is an autofs trigger that mounts `<disk>[/boot]` read-only. It
  cannot be remounted rw directly (`ext4: Unknown parameter 'fd'`).

Because `/boot` is ro at runtime, `ostree-finalize-staged.service` fails at
shutdown (`status=1`) and the staged deployment is **silently dropped** on the
next boot (`bootc status` shows `staged: null`). This is why an upgrade can
download for minutes and then boot the old image.

## Completing a staged deployment by hand

```bash
sudo bootc switch ghcr.io/malarinv/whiteblossom-<variant>:latest   # or bootc upgrade
mkdir -p /mnt/rootrw
sudo mount --bind /sysroot /mnt/rootrw
sudo mount -o remount,rw /mnt/rootrw
sudo mount --bind /mnt/rootrw/boot /boot
sudo ostree admin finalize-staged
# expect: Bootloader updated; bootconfig swap: yes; bootversion: ..., deployment count change: 1
```

`ostree --sysroot=/mnt/rootrw admin finalize-staged` is a no-op - the staged
state lives in `/run`, not under the sysroot.

## Deployment paths and GRUB

- `/boot/ostree/default-<bootcsum>/` and `/ostree/boot.<N>/default/<bootcsum>/<index>`
  are keyed by the **boot checksum** (kernel + initramfs), not the deployment
  commit. Deployments that share a kernel reuse the same bootcsum.
- `<index>` selects the deployment:
  `/ostree/boot.<N>/default/<bootcsum>/<index>` symlinks to
  `../../deploy/default/deploy/<deploy-checksum>.<serial>`. After a finalize,
  index 0 is the newest and the highest index is the oldest.
- The ESP entry (`/boot/efi/EFI/fedora/grub.cfg`) can be a **static
  menuentry** that bypasses `/boot/loader/entries` entirely, so editing BLS
  files has no effect. Always compare `/proc/cmdline` with
  `/boot/loader/entries/ostree-*.conf` before editing either.
- `bootupctl update` refuses to run with Secure Boot enabled when the
  firmware lacks the Microsoft UEFI CA 2023 certificate. Do not force it.
- If a boot fails, the rescue OS (the old Fedora install) can mount the root
  **read-only** (`mount -o ro`): kernel 5.0 does not support ext4
  `orphan_file`, so rw mounts fail. The physical root is writable from a
  dracut shell or from a rw bind inside the running system.

## SELinux after installing

A newly installed system can have `unlabeled_t` files (created after the
image was unpacked). With SELinux enforcing this cascades: dbus-broker cannot
start, logind/polkit/upower fail, greenboot marks the boot failed and reboots
in a loop. `journalctl -b -1` shows thousands of `unlabeled_t` AVCs.

Fix from a booted system with SELinux disabled (add `selinux=0` to the entry):

```bash
sudo setfiles /etc/selinux/targeted/contexts/files/file_contexts /etc /var /root
sudo setfiles /etc/selinux/targeted/contexts/files/file_contexts /boot   # offline: /boot is ro at runtime
# verify - expect 0
sudo setfiles -n -v /etc/selinux/targeted/contexts/files/file_contexts /etc /var /root | wc -l
```

`restorecon` is not reliable here: it silently skips files that have no
context when SELinux is disabled. `setfiles` labels them.

A later deployment can bring the problem back: after an upgrade, mutable files
like `/etc/passwd` and `/etc/shadow` were unlabeled again. Re-run the `setfiles`
pass and the dry-run check before switching SELinux back to enforcing.

## Reading a failed boot's journal

The install's journal is persistent
(`/ostree/deploy/default/var/log/journal/`), but the rescue OS's journalctl is
too old to read it. Copy it to a current system and read it there:

```bash
ssh <rescue> 'sudo tar -C <root>/ostree/deploy/default/var/log/journal -cf - .' \
  | tar -C /tmp/kraken-journal -xf -
journalctl --directory=/tmp/kraken-journal --list-boots
journalctl --directory=/tmp/kraken-journal -b -1 -p warning
```

The dracut emergency shell also writes `/run/initramfs/rdsosreport.txt`;
`grep -iE "error|fail|ostree|sysroot"` on it gives the switch-root failure.
