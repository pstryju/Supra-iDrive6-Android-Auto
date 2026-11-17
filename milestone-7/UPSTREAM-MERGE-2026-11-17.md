# Upstream integration - 2026-11-17

Upstream: `441b389`, v1.9.91-sppreq3 / rhmiapp-68-autors.
Previous develop: `58e502c`. The experimental widget worktree was left separate.

## Integrated changes

- PR #223 contains our fragment reassembly fix and the deterministic socket-based
  regression test. Both now match upstream exactly. The older local test was
  replaced, and the duplicate test-manifest entry removed.
- Navigation prompts can use the car's navigation speech endpoint and audio focus,
  including while listening to the radio. Browser audio enables this path by
  default, retains prompts in its mix while AA media owns the browser source, and
  has fallbacks for refused focus requests. Speech endpoint format, lifetime and
  stalls are handled separately. The volume overlay suppresses focus-only changes.
- BT audio has an optional Settings checkbox, "Prompts on car radio (BT, beta)".
  It is not silently enabled by the merge. Endpoint/source overrides remain
  available for cars whose audio routing differs from the tested configuration.
- Bluetooth SPP re-registration respects requests from the phone, retains a
  registration the car kept, and registers again after deregistration. A default
  30-second hold (`NBT_SPP_REREG_HOLD_S`) is capped by a re-registration every
  60 seconds of continuous hold, avoiding indefinite suppression.
- On leaving Settings for the AA main page, changed checkboxes can trigger a
  daemon restart. Toggling a setting back to its original value does not count;
  the policy also considers an absent daemon, an intervening start and an existing
  stop/restart operation.
- `nbt_paths.hpp` supports the existing manual installation and NBTApps-managed
  app/data/config directories in the same binaries. A release workflow and
  package builder generate signed NBTApps archives from release artifacts.
- About-page contributor credits were expanded, including @pstryju.

## Local integration

The working native shortcut and official AA Media/Radio images remain. Its
enable flag now uses `nbt::flagSet("home-shortcut.enable")`, matching the selected
manual/package app and data directories. The manual installer still creates the
flag in `/opt/aa`; packaging does not automatically enable this local,
firmware-profiled extension. Plugin resources keep their factory Plugins path,
as upstream's package layout does. The conflicting Images archive was regenerated
from the current local source PNGs and spinner frames.

The previous local recovery guards and legacy surface-1280 layer journal remain.
Default surface-1282 operation does not invoke that layer override. RHMI build
dependencies now include the path helper and Settings watcher headers.

## Verification

- Full QNX ARMv7LE build, including RHMI plugin and auxiliary binaries.
- 87 host checks passed, including speech focus/policy/format, SPP, Settings,
  path selection, protocol schemas, 32-bit checks and ThreadSanitizer.
- 9 Node HMI inspection tests passed against the owner's dump.
- Logs: `build/merge-nov17-qnx.log` and `build/merge-nov17-tests.log`.

The release-signing workflow was not run and no signed NBTApps package was
published. No deployment or vehicle test was performed. Artifacts are in `build/`.
