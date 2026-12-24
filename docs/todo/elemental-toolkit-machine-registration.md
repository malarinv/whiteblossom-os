# TODO: migrate node provisioning to Elemental Toolkit machine registration

Status: open, decision not made (2026-12-25).

Context: see `docs/k3s-node-identity-and-registration.md` for the current
design (bootc image + Butane/Ignition + `wb-register` + `k3s-agent`).

## Problem

Today the cloud variant is a `fedora-bootc:44` image (`Containerfile`,
`cloud` stage) built with `bootc`, written to disk by `bootc-image-builder`
(qcow2/raw/iso), and joined to the cluster on first boot by three hand-written
systemd units (`build_files/cloud/configure-cluster.sh`):
`wb-register.service` (fetch secrets from the registration service),
`k3s-config.service` (write `/etc/rancher/k3s/config.yaml`), and a `k3s-agent`
drop-in. Per-node configuration only happens through Ignition/Butane or a
registration service we maintain ourselves, and there is no fleet lifecycle
(no inventory of machines, no upgrade/rollback per machine, no reset).

## Candidate

[Rancher Elemental Toolkit](https://github.com/rancher/elemental-toolkit) with
[Elemental machine registration](https://elemental.docs.rancher.com/machineregistration-reference/)
(Elemental Operator):

- The image is built from an Elemental base (`elemental build`), and the ISO
  boots into a minimal system that registers the machine with the Elemental
  Operator via a `MachineRegistration` resource (a config URL + token embedded
  in the ISO).
- The operator labels and groups machines, assigns them to `MachineInventory`
  entries, and applies a `SeedImage`/upgrade plan; machines are tracked as CRs
  in the management cluster.
- Registration is per-machine (the machine calls home), which matches what
  `wb-register` does today, but the inventory, labels and lifecycle live in
  Kubernetes instead of our own service.
- Elemental supports k3s as a cluster distro in its `MachineRegistration` /
  `SeedImage` config, so the join can be expressed declaratively.

## Why it might fit

- Fleet inventory and approval (`MachineInventory` + labels) instead of a
  ConfigMap allowlist.
- Reset / upgrade / rollback per machine, which autoscaling and rebuilds need.
- Registration via a token in the ISO, no secrets baked per node.
- Same "identical image, identity at register time" principle as our design.

## Why it might not

- It pulls in the Elemental Operator (a Rancher component) on the management
  cluster, a second opinion about node lifecycle next to k3s + our own
  registration service.
- Elemental's registration talks to its operator, not to OpenBao/ZTNET; we
  would still need our approval policy (ZeroTier member authorization, group →
  profile) plugged in.
- We lose the bootc-native `bootc upgrade`/`bootc switch` model for the
  workstation, iot and handheld variants; only the cloud/k3s variant would
  move, so two OS build systems would coexist (or all variants move).
- The current disk build uses `bootc-image-builder` with known upstream bugs
  (anaconda-iso disabled in `disk_config/iso.toml`); Elemental replaces that
  toolchain wholesale.

## Investigation steps

1. Prototype a minimal Elemental ISO for the cloud variant and register it
   against a throwaway Elemental Operator on the calyx k3d harness.
2. Check whether `MachineRegistration` can express: ZeroTier join, k3s join
   with a short-lived token, node labels (`topology.k8s.whiteblossom.net/*`,
   `node.longhorn.io/*`), and Longhorn disk setup.
3. Decide whether the registration service `wb-register` is replaced,
   wrapped, or kept as the policy layer in front of Elemental.
4. Compare upgrade/rollback with `bootc upgrade` for the other variants.
5. Evaluate the autoscaling story (provision a machine from a template,
   register, join) against the scaling-system node-autoscaling todo.

## Open questions

- Does Elemental support the `otel`-free, airgap bootstrap that calyx needs?
- Is the Elemental Operator compatible with k3s on the management cluster?
- Can one image serve all four variants (workstation, iot, cloud, handheld),
  or is this cloud-only?

## Workaround

Keep the current bootc + `wb-register` design until the prototype decides.
