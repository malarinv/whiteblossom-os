# GUI firstboot with systemd-homed

## Working flow (verified in a VM)

1. `accountsservice` is rebuilt with `-Dcreate_homed=true` (Fedora builds it
   with the option off). `CreateUser` then creates a homed user through
   `CreateHome("")` - a home whose password is empty.
2. `gnome-initial-setup` (GISS) is installed. GDM starts it automatically when
   no user exists (`InitialSetupEnable` defaults to true in `gdm/custom.conf`).
3. GISS detects the homed user (`act_user_uses_homed`) and does **not** call
   AccountsService `SetPassword`. It calls homed directly:
   ```
   org.freedesktop.home1.Manager.ChangePasswordHome(
     "malar", '{"password":["Testpass123"]}', '{"password":[""]}')
   ```
4. The empty old secret is accepted on the empty-password home, so no further
   patch is needed. Result: homed user (dynamic UID 60xxx), member of `wheel`,
   LUKS-encrypted `<user>.home`, and the chosen password activates the home.

`homectl activate <user>` (with the password) proves the home unlocks.

## Dead ends - do not repeat

- `RegisterHome` at CreateUser + `RealizeHome` at SetPassword: realize refuses
  the record (`User record has no hashed passwords, refusing`).
- `UpdateHomeEx` from a plain D-Bus client: homed requires its own signed
  identity record (`JSON data is not a valid identity record`). Only homectl
  re-signs records.
- `homectl passwd` / activation on a passwordless home: the empty current
  password is rejected.

## Console wizard (headless variants)

`systemd-homed-firstboot.service` ships **disabled**, and its
`ConditionFirstBoot=yes` never fires in practice because the initramfs commits
a machine-id before units start. To use it, add a drop-in:

```ini
[Unit]
ConditionFirstBoot=

[Service]
ExecStart=
ExecStart=homectl firstboot --prompt-new-user --prompt-shell=no --prompt-groups=no -G wheel --mute-console=yes
```

- `--prompt-groups` only *asks* for groups; `-G wheel` is what makes the first
  user an admin.
- The service blocks boot until answered - do not enable it on headless nodes.
- If Ignition should take precedence, add
  `ConditionPathExists=!/boot/ignition.firstboot` and
  `ConditionKernelCommandLine=!ignition.firstboot`.

## Rebuilding accountsservice in the image

Builder stage in `Containerfile`, from the same base as the variant, running
`build_files/shared/build-accountsservice.sh`; copy only the daemon:

```dockerfile
COPY --from=accountsservice-build /out/accounts-daemon /usr/libexec/accounts-daemon
```

Build script essentials:

```bash
export HOME=/tmp            # /root is a dangling symlink to /var/roothome
version=$(rpm -q --qf '%{VERSION}-%{RELEASE}' accountsservice)
dnf5 install -y rpm-build redhat-rpm-config meson ninja-build gcc dnf5-plugins
dnf5 download --source --enablerepo=fedora-source "accountsservice-${version}"
rpm --define "_topdir /tmp/rpmbuild" -i accountsservice-*.src.rpm
dnf5 builddep -y /tmp/rpmbuild/SPECS/accountsservice.spec
rpmbuild --define "_topdir /tmp/rpmbuild" -bp /tmp/rpmbuild/SPECS/accountsservice.spec --nodeps
cd /tmp/rpmbuild/BUILD/accountsservice-*-build/accountsservice-*
meson setup build -Dcreate_homed=true -Dlocalstatedir=/var -Dadmin_group=wheel
meson compile -C build
cp build/src/accounts-daemon /out/
```

- Pin the source RPM to the installed version; the repo can serve a newer one
  than the base image. Use `fedora-updates-archive-source` only if that repo is
  configured - guard it, an unknown repo id aborts `dnf5`.
- Mirror Fedora's `%meson` options: without `-Dlocalstatedir=/var` the daemon
  looks in `/var/local/lib/AccountsService` and exits.
- Verify at runtime with a VM (see [vm-testing.md](vm-testing.md)).

## Observed on real hardware (kraken)

- GISS creates the user (exact name typed) and then **hangs on the last
  screen** instead of exiting. Cause: `accounts-daemon` crashes in
  `save_homed_extra_data` (called from `user_change_session_authorized_cb`) -
  a `g_set_error` format argument is invalid, `strlen` faults. GISS waits
  forever for the reply and GDM never returns to its greeter.
  Unblock without rebooting:
  ```bash
  sudo touch /var/lib/gdm/.config/gnome-initial-setup-done
  sudo loginctl terminate-user gnome-initial-setup
  sudo systemctl restart gdm
  ```
  The user is already created and usable; only the wizard exit is broken.
  With the double-free fix in `user_prepare_blobs()` (g_steal_pointer before
  `g_propagate_prefixed_error`) the wizard reaches "All done!" and exits to the
  GDM login screen - verified in a VM.
- The post-wizard session does not start (the homed home needs the password),
  so the expected flow is: reboot, then log in at GDM.
- `/home` is a symlink to `/var/home`. The home is `/home/<user>`; the LUKS
  container is `/home/<user>.home`, a sparse file sized to nearly the whole
  disk. Shrink it with `homectl resize <user> <size>`.
- Unlocking at a VT: the first password attempt can fail
  (`systemd-homed: Password for home <user> is incorrect`), the retry succeeds
  (`Home <user> is signed exclusively by our key, accepting`). Not a wrong
  password - retry.
- `gnome-initial-setup-first-login.service` is skipped when
  `/home/<user>/.config/gnome-initial-setup-done` exists.
- GDM does not list a homed user before their first login. `ListCachedUsers`
  returns nothing for them (`ao 0`, reproduced in a VM with the rebuilt
  daemon), although `ListHomes` and `GetUserRecordByName` return the record
  and `FindUserByName` resolves it. After one login the account is listed
  until the next reboot. Workaround: "Not listed?" at the greeter, or a VT
  login. Root cause not identified - `entry_generator_homed()` in
  accountsservice yields nothing silently; ship a fix there rather than
  working around it in GDM.
- Temporary rescue access used during this work: a throwaway
  `useradd -m -G wheel` account, and a rescue root password on the console.
