This folder contains a list of tools for help testing and getting things worked out.

test_controls - helps generate a more digestible config for getting different button layouts working.

Windows development scripts:

- `build-all.ps1`: build all QNX targets and package resources in `build/`.
- `build-nbt-aad.ps1`: rebuild only the daemon.
- `deploy-evo.ps1`: transfer/install over legacy SSH/SCP, restoring read-only mode.
- `capture-evo-display.ps1`: collect read-only display snapshots over SSH.
- `inspect-hmi-wire.mjs` / `inspect-hmi-schema.mjs`: inspect owner-supplied HMI data.

See [BUILD-PL.md](BUILD-PL.md) for build, full/individual tests, USB installation
and SSH deployment commands. The SDK and license live
outside this repository in the sibling `qnx650-docker` directory.

The develop branch retains factory CarPlay shortcut artwork and caption.
Experimental AA widget appearance lives on experiment/aa-home-branding.

Run the Node tests with `node --test tools/tests/*.test.mjs`. Firmware-specific
checks additionally use `NBT_HMI_DIR` (the ID5 directory) and `NBT_HMI_DATA`
(its data/ro directory); without those variables, firmware checks are skipped.

`test-host.sh` runs the full native host regression suite, including audio,
KOMBI against a local fake server, touch and session lifecycle tests. Run it
from a writable copy of `milestone-7` on Linux with g++, pthreads and OpenSSL
development libraries: `sh ../tools/test-host.sh`. It does not contact the car.
