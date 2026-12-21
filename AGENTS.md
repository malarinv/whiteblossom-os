# whiteblossom-os

## Skill maintenance (mandatory)

This repository keeps its agent knowledge in `skills/whiteblossom-os-dev/`.
Keep it current as the project evolves:

- Learned something durable (build quirk, boot/upgrade pitfall, VM-testing
  trick, package workaround)? Update the skill in the same PR - rules that
  change a decision go in `SKILL.md`, details in `references/`.
- A command, path or variant changed? Fix the skill instead of leaving stale
  instructions.
- Do not scatter agent docs elsewhere; the skill is the single place.

## Build and test

- `just --list` for recipes: `just build <variant>`, `just build-qcow2
  <variant>`, `just run-vm-qcow2 <variant>`.
- Test in a VM before hardware. For GUI behavior use the QEMU
  screendump/sendkey method in
  `skills/whiteblossom-os-dev/references/vm-testing.md`.
- Keep `bootc container lint` as the last build step.

## Installed systems

An upgrade can silently keep booting the old deployment, and a boot failure
usually has several layers. Read
`skills/whiteblossom-os-dev/references/boot-chain-and-upgrades.md` before
debugging, and keep a rescue OS installed.

## Conventions

- Variants: `workstation`, `legacy-workstation`, `iot`, `cloud`, `handheld`.
  Variant logic in `build_files/<variant>/`, shared logic in
  `build_files/shared/`.
- One change per branch; rebase, never merge commits.
