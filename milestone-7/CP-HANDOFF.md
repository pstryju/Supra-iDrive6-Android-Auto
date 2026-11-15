# Restoring the native CarPlay layer after Android Auto

Current behavior after the 2026-11-15 merge: upstream uses AA's own surface
1282 by default. The layer capture/restore mechanism described below now runs
only with explicit `NBT_AA_SURFACE=1280`, including RHMI crash recovery.
For the default path, use the upstream CarPlay compatibility setting and flow;
the old shared-layer fix is not applied. See [merge review](UPSTREAM-MERGE-2026-11-15.md).

After AA has been used, CarPlay's enter/exit animation can move diagonally.
A full head-unit restart restores the normal horizontal animation until AA
is used again. This also occurs with the original factory widget resources.

Previously, `VideoManager::fixCarPlayLayer()` changed the source region,
destination region and visibility of native layer `0x800d0000`. Hiding AA
restored only the regions of surface `1280`, leaving the layer modified.

## Layer capture and restoration

`src/lm_layer.hpp` stores the source region, destination region, visibility
and owner PID in `/dev/shmem/nbt-aad-cp-layer`. The daemon captures the native
layer before changing Screen visibility or issuing LayerManager show
commands. A complete, valid read and successful exclusive journal creation
are required before AA can override that layer. Missing/unreadable values
are never replaced with guessed coordinates.

Repeated shows during the same acquisition retain the original snapshot.
When AA hides, source, destination and finally visibility are restored.
Successful restoration removes the journal; the next acquisition samples
the current native state again. Failed or partial restoration retains the
original journal for retry. A failed AA override immediately attempts to
restore the saved native state.

Daemon startup/shutdown retry pending recovery. The HMI plugin also restores
the layer after an unclean daemon exit, checking the journal owner's PID and
command exit status. Recovery is skipped while a replacement daemon's
control port is active. Invalid journals are retained without display writes.

The fix leaves the existing surface restoration, HMI render-order settings
and decoder reuse in place. It does not change factory widget resources.
It closes a code-level save/restore asymmetry; verification that it resolves
the actual animation defect still requires an on-unit test.

## Validation and diagnostics

`make all` builds `test_lm_layer`; `tools/build-all.ps1` exports it to
`build/tools/test_lm_layer`. The test covers non-zero/negative native offsets,
original visibility, exclusive snapshot creation, wrong-owner refusal,
partial restoration/retry, fresh acquisition and malformed state.

For a host with a C++ compiler, from milestone-7:

```sh
g++ -std=c++98 -I src tests/test_lm_layer.cpp -o /tmp/test_lm_layer
/tmp/test_lm_layer
```

The complete QNX Docker build passes, including compilation/linking of the
daemon, HMI plugin and test executable. The runtime test has not yet been
executed on Evo.

`tools/capture-evo-display.ps1` collects read-only LayerManager snapshots over
SSH into `build/diagnostics`. For a controlled comparison:

1. Restart Evo and prevent the Android phone from connecting. Use CP, return
   to the iDrive home screen and capture `-Label cp-before-aa`.
2. Use and disconnect AA, use CP again, return to the same iDrive screen and
   capture `-Label cp-after-aa`.

The capture includes both layers, both surfaces and any pending recovery
journal. If the animation remains incorrect, compare layer `0x80000000`,
surface `256`, surface `1280` and the decoder handoff as well as the restored
layer. Do not substitute offsets measured on a different vehicle.
