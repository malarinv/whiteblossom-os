# Keeping the machine awake for headless tests

Long test runs (VM harnesses, Cilium rehearsals, bootstrap runs) must not be
interrupted by idle suspend. Three independent layers can suspend a machine,
so each is handled separately.

## 1. logind (system level)

`systemd-logind` suspends when there is no active inhibitor and `IdleAction`
fires. The image does not change it (checked on a workstation:

```bash
busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
  org.freedesktop.login1.Manager IdleAction      # s "ignore" by default
```

If your host has a non-default `IdleAction`, set it in
`/etc/systemd/logind.conf.d/` and restart `systemd-logind`. Note that logind
being `ignore` does not stop the desktop from suspending (see 2): on the
`kraken` host `IdleAction` was already `ignore` while GNOME still suspended
the machine every ~20-40 min.

## 2. Desktop idle (UI) - per user

The desktop suspends on its own timer, independently of logind:

- GNOME: Settings -> Power -> *Automatic Suspend* off, or
  `gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'`
  (and `sleep-inactive-battery-type`).
- KDE: System Settings -> Power Management -> *Suspend session* off.
- Screen blanking only: `xset s off -dpms` (X11) or the Settings -> Power
  display options.

Re-enable automatic suspend through the same UI. At the GDM login screen the
greeter's own session applies (its settings live under `/var/lib/gdm`).

The bootloader has no idle or sleep handling; nothing is needed there.

## 3. Per run (no persistent change)

```bash
systemd-inhibit --what=idle:sleep:handle-lid-switch \
  --who=cilium-rehearsal --why="headless test" \
  mise run dev:vm:cloud:cilium-k3s
```

The inhibitor is released when the command exits, so normal sleeping resumes
immediately afterwards. Prefer this for one-off runs.

## Hard stop for unattended runs

A persistent mask survives a reboot; a runtime mask (`--runtime`, written to
`/run/systemd/system`) does not.

```bash
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
# undo
sudo systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target
sudo systemctl unmask --runtime sleep.target suspend.target hibernate.target hybrid-sleep.target
```

The calyx repo wraps all of this in `mise run dev:host:sleep:disable` (saves
the current values, applies the desktop settings, stops gdm and masks sleep)
and `mise run dev:host:sleep:restore` (undoes exactly that).
