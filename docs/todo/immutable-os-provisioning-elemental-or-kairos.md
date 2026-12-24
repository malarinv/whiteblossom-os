# TODO: node provisioning on an immutable OS manager (Elemental or Kairos)

Status: open, decision not made (2026-12-25).

Context: `docs/k3s-node-identity-and-registration.md` (current design: bootc image
+ Butane/Ignition + `wb-register` + `k3s-agent`) and
`docs/k3s-first-boot-design.md`.

## Problem

The cloud variant is a `fedora-bootc:44` image (`Containerfile`, `cloud` stage)
built with `bootc`, written to disk by `bootc-image-builder`, and joined on
first boot by three hand-written systemd units
(`build_files/cloud/configure-cluster.sh`: `wb-register`, `k3s-config`, a
`k3s-agent` drop-in). Per-node configuration only arrives through Ignition or
our own registration service, and there is no fleet lifecycle: no inventory of
machines, no per-machine upgrade/rollback, no reset.

Two immutable-OS managers with machine registration are candidates. Both keep
the "identical image, identity at register time" principle; they differ in how
much of the node lifecycle they take over.

## Candidate A: Rancher Elemental Toolkit

[elemental-toolkit](https://github.com/rancher/elemental-toolkit) +
[MachineRegistration](https://elemental.docs.rancher.com/machineregistration-reference/)
(Elemental Operator).

From the reference:
- `MachineRegistration.spec.config.cloud-config` is injected into the node and
  evaluated on reboot; both yip and cloud-init syntax are supported.
- `config.elemental.registration` connects the node to the operator
  (`url`, `ca-cert`, `no-smbios`, `no-toolkit` for an unmanaged OS); auth is
  `tpm` (default), `mac` or `sys-uuid`, with TPM emulation for hosts without one.
- `config.elemental.install` covers install (`device` or `device-selector`,
  `firmware`, `system-uri`, snapshotter `loopdevice|btrfs`), and
  `config.elemental.reset` covers recovery (`reset-persistent`, `reset-oem`).
- `config.network` integrates Declarative Networking with CAPI IPAM providers
  (`nmc`, `nmstate`, `nmconnections`).
- `machineName`, `labelPrefix` and `machineInventoryLabels` template the
  `MachineInventory` entry; the operator exposes a registration URL + service
  account once `Ready`.
- The management side is a Rancher operator on a cluster: machines become CRs.

## Candidate B: Kairos (provider-kubernetes)

[Kairos](https://kairos.io/provider-kubernetes-docs/) turns a node into a
Kubernetes node from the same cloud-config used to install it.

From the docs:
- The provider runs `kubeadm` on first boot: one node `role: init`, others join
  as control planes or workers, including HA control planes behind a shared
  endpoint (`controlPlaneEndpoint` is baked into the API server certificate).
- The image ships the whole toolchain (kubeadm, kubelet, containerd, runc, CNI
  reference plugins) and bundles control-plane images, so it works without a
  registry (airgap) and is pinned per Kubernetes minor.
- The cloud-config carries `install:` (device, reboot) and a `cluster:` block:
  `cluster_token` (a >=16 char correlation value, *not* key material),
  `control_plane_host`, `role`, `providerConfig.cluster_root_path`, and a
  `config` with `clusterConfiguration` (`kubernetesVersion`,
  `controlPlaneEndpoint`, `podSubnet`, `serviceSubnet`).
- Boot artifact via AuroraBoot (`build-iso --cloud-config`).
- Deliberately does NOT: install a CNI, manage a fleet (the Kairos operator does
  day-2), or re-bootstrap a node that already joined (explicit reset only).
- One reconcile pass per boot, no controller/watch loop; status in
  `/run/provider-kubernetes/status.yaml` (persisted to `/var/log/...`).

## Key difference for us

| | Elemental | Kairos provider-kubernetes |
|---|---|---|
| Cluster join | you write it (cloud-config, k3s or kubeadm) | kubeadm is the product (`init`/join, HA) |
| Registration | operator-driven, TPM/mac/sys-uuid, `MachineInventory` CRs | config embedded in the image/cloud-config, no operator needed for a node |
| Inventory / day-2 | Elemental Operator (Rancher) | Kairos operator (optional) |
| Airgap | `system-uri` + operator registry | bundled toolchain + images |
| Fit for k3s | neutral (cloud-config can install k3s) | provider is kubeadm; using k3s means *not* using the provider |
| Auth to secrets | TPM / identity in operator | none built in; our `wb-register`/OpenBao still needed |

The important mismatch: whiteblossom clusters are **k3s** (etcd/sqlite,
kube-vip, ZeroTier `node-ip`), while Kairos provider-kubernetes is **kubeadm**.
Either we adopt Kairos only as the OS layer (yip + cloud-config) and keep k3s,
or we move the cluster to kubeadm-managed Kubernetes. Elemental is neutral
here: its cloud-config can install k3s exactly as today.

Neither replaces our open concerns: ZeroTier member authorization (see
`platform/calyx` todo `zerotier-l2-substrate-and-node-authorization.md`) and
secret delivery from OpenBao.

## Investigation steps

1. Prototype each in the calyx Cloud Hypervisor harness: boot an Elemental ISO
   that registers against a throwaway operator, and a Kairos ISO with a k3s
   cloud-config (no provider) and with the kubeadm provider.
2. Check whether either can express: ZeroTier join, k3s join with a short-lived
   token, node labels (`topology.k8s.whiteblossom.net/*`, `node.longhorn.io/*`),
   Longhorn disk setup.
3. Decide whether `wb-register` is replaced, wrapped, or kept as the policy
   layer (identity → approval → OpenBao).
4. Compare upgrade/rollback/reset with `bootc upgrade` for the workstation, iot
   and handheld variants; decide if only cloud moves or all variants.
5. Autoscaling: which manager can be driven by the scaling-system node
   autoscaler (`platform/scaling-system/docs/todo/node-autoscaling.md`) for
   provision → register → join → deauthorize on scale-in.

## Open questions

- Airgap: does either bootstrap without an external registry in calyx's
  bundle-only environment?
- Does the management side run on k3s (Elemental Operator, Kairos operator)?
- Can one image serve all four variants, or is this cloud-only?
- Who owns the approval policy if both ZTNET and the OS manager have identities?

## Workaround

Keep the current bootc + `wb-register` design until a prototype decides.
