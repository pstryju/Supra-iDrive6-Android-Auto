This folder contains a list of tools for help testing and getting things worked out.

test_controls - helps generate a more digestible config for getting different button layouts working.

Windows development scripts:

- `build-all.ps1`: build all QNX targets and package resources in `build/`.
- `build-nbt-aad.ps1`: rebuild only the daemon.
- `deploy-evo.ps1`: transfer/install over legacy SSH/SCP, restoring read-only mode.
- `capture-evo-display.ps1`: collect read-only display snapshots over SSH.
- `inspect-hmi-wire.mjs` / `inspect-hmi-schema.mjs`: inspect owner-supplied HMI data.

See [BUILD-PL.md](BUILD-PL.md) for setup and usage. The SDK and license live
outside this repository in the sibling `qnx650-docker` directory.

The home-branding generators are experimental reproduction helpers, disabled
by default. Their rendering has known regressions; the restore script returns
the original widget files after an experimental installation.

Run the Node tests with `node --test tools/tests/*.test.mjs`. Firmware-specific
checks additionally use `NBT_HMI_DIR` (the ID5 directory) and `NBT_HMI_DATA`
(its data/ro directory); without those variables, firmware checks are skipped.
