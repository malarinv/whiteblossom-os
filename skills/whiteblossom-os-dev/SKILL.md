---
name: whiteblossom-os-dev
description: Build and modify WhiteBlossom OS bootc images in the whiteblossom-os repo with just + podman. Use when working in ~/Work/mainline/malarinv/whiteblossom-os on any variant (workstation, legacy-workstation, iot, cloud, handheld) for Containerfile or build_files changes, package additions, disk_config or ISO configs, CI matrices, variant build failures, firstboot/systemd-homed/GNOME Initial Setup/accountsservice work, or testing a built image in a QEMU VM (serial console, VGA screendump/sendkey, noVNC).
---

# whiteblossom-os-dev

## Quick Reference

| What | Where |
|---|---|
| Multi-variant Containerfile | `Containerfile` |
| ISO overlay | `Containerfile.iso`, `iso_config/` |
| Build scripts | `build_files/{shared,workstation,cloud,iot,handheld}/` |
| Files copied into the image at build time | `system_files/` |
| Disk / ISO configs | `disk_config/*.toml` |
| Recipes | `Justfile` (`just --list`) |
| CI | `.github/workflows/build.yml`, `.github/workflows/build-disk.yml` |
| Project skills | `skills/` |

## Variants

`workstation` (default, `ghcr.io/ublue-os/bazzite-gnome-nvidia-open:stable`), `legacy-workstation` (same userland on `bazzite-gnome-nvidia:stable` - proprietary driver for Pascal and older GPUs), `iot`, `cloud`, `handheld`. Images are published as `ghcr.io/malarinv/whiteblossom-<variant>`; the Containerfile target is the variant name.

## Build and test

```bash
just build legacy-workstation      # podman build --target <variant>
just build-qcow2 legacy-workstation
just build-iso legacy-workstation  # uses disk_config/iso-<variant>.toml if present
just run-vm-qcow2                  # qemux/qemu web console on http://localhost:8006
```

- `just build` must pass `--target <variant>`; without it the default (first) stage is built.
- Disk/ISO builds run bootc-image-builder through rootful podman (`sudoif`), so they need sudo. The plain image build is rootless.
- Disk space matters: a build commit can fail with `no space left on device`. Check `podman system df` and prune (`podman container prune`, `podman image prune`) before retrying.
- The Containerfile ends every variant with `bootc container lint`; keep that as the last step.

## Conventions

- Add packages in the variant script (e.g. `build_files/workstation/configure-system.sh`) with `dnf5 install -y`; do not leave `|| true` on packages the feature depends on.
- Keep variant-specific logic in `build_files/<variant>/`, shared logic in `build_files/shared/`.
- `system_files/` is copied over `/`; use it for static config (units, confs).
- CI matrices in `build.yml` need the variant in the `variant` choice options and an include entry with `primary_image: whiteblossom-<variant>`; `build-disk.yml` needs the same in both the qcow2 and ISO matrices.
- Verify a variant change by building the image and booting it; for GUI behavior see [references/vm-testing.md](references/vm-testing.md).

## Firstboot, homed, accountsservice

Work on GUI firstboot, systemd-homed users, GISS or the rebuilt accountsservice: read [references/homed-firstboot.md](references/homed-firstboot.md). It documents the verified flow, the dead ends and the build recipe.

## Boot failures after an install or upgrade

An upgrade can download and stage a deployment and still boot the old image, or drop into emergency mode. Before debugging anything else read [references/boot-chain-and-upgrades.md](references/boot-chain-and-upgrades.md): it covers the read-only `/boot` chain, the silently dropped staged deployment, manual `ostree admin finalize-staged`, the GRUB/BLS static-entry trap, SELinux relabeling and reading the persisted journal from another OS.
