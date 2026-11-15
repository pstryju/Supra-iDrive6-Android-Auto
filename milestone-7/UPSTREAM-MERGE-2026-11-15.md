# Upstream integration and local-fix review - 2026-11-15

Upstream: `b6934b5`, v1.9.78-pr218 / rhmiapp-64-navsettings.
Previous develop: `6eafb31`, v1.9.09. This review supersedes the current-behavior
descriptions in the older merge notes; those remain historical records.
The separate `experiment/aa-home-branding` worktree was not merged or changed.

## Local changes after review

| Area | Decision and evidence |
|---|---|
| Duplicate taps / touch continuity | Use upstream implementation. The resulting `touch_probe.cpp` and `touch_frame.hpp` have no local diff against the incoming head. Keep touch regression coverage, including split datagrams. |
| CCS controller state | Use upstream decoder/input. No local diff in `car/ccs_decoder.hpp` or `car/ccs_input.cpp`. Keep the independent-controller release regression test. |
| Focus and microphone requests | Remove the local latest-value `PendingRequest` implementation and its test. Use upstream's mutex-protected ordered queues. Preserve clearing both queues under the same mutex at session end, so requests from an ended session are not replayed. |
| AA message reassembly | Keep strict FIRST tracking for MIDDLE/LAST and reset unfinished fragments on an unfragmented BULK. Upstream's allocation/copy reductions remain intact (`swap`, reused buffers). `test_session_fragments` covers the local behavior. |
| Native CarPlay layer snapshot | Retain only for explicit `NBT_AA_SURFACE=1280`. Snapshot, override and restoration never run for the default AA surface 1282; RHMI crash recovery also checks the recorded daemon surface. Keep journal validation and owner checks for the legacy shared path. |
| CP black-screen / animation experiments | Take upstream's separate surface and compatibility flow. Do not import the unfinished `wip/aa-carplay-handoff` experiments. Car validation is still required on this HU. |
| Daemon health/recovery | Keep exact four-byte ping/pong checks, replies restricted to the connected daemon endpoint, and the active-control-port check before crash recovery. |
| State-file formatting | Keep the snprintf truncation check. |
| Native dashboard shortcut | Preserve the working shared native entry, selection, availability and installer enable file. Factory Apple CarPlay artwork/caption remain; this is not the independent-widget experiment. |
| AA Media/Radio artwork | Keep the local official-logo PNGs and regenerate the conflicting Images archive from current source assets, including the upstream spinner frames. |
| Windows build/deploy tools | Preserve SDK separation and SSH/RO handling. Export the newly built standalone `pf_aa` into `build/tools`; the daemon also contains it, as upstream intends. |
| Build/test integration | Keep local regressions in upstream's test manifest and CMake source/link additions. Remove stale pre-refactor manual dependencies; automatic `.d` dependencies handle them. Preserve QNX `all` as the default goal. |

The test runner no longer globally forces `NBT_TOUCH_CONNECT=0`. Upstream now
isolates and removes the host test's persisted touch peer. The split-datagram
regression remains a separate serialized run because both variants bind UDP
30599. The split run also passes with `NBT_TOUCH_CONNECT=1`, so its explicit
peer-learning override was removed too.

Windows checkout changed the new J29 golden transcript to CRLF. The test compares
bytes with LF output, so `.gitattributes` now pins this fixture to LF. The expected
navigation transcript itself was not regenerated or relaxed.

## User-visible upstream additions

- AA draws on its own LayerManager surface 1282, instead of sharing CP's 1280.
  The volume overlay also has its own surface. CarPlay compatibility is a separate
  Settings checkbox (`NBT_CP_COMPAT`): it controls yielding, decoder detach versus
  destruction and window-group handling. These are upstream defaults; this merge
  does not silently enable the checkbox.
- Expanded Settings, version information, logging control, display resolution/FPS
  options and navigation distance settings. The briefly introduced USB 1080p mode
  was removed upstream before this snapshot; it is not offered by this merge.
- USB has a Settings checkbox and uses direct io-usb transport by default. USB
  mode stops offering wireless AA. Session shutdown, reset and retry paths improved.
- Wireless selects one source: the CarPlay hotspot by default or Wi-Fi Direct
  explicitly, rather than the previous automatic BOTH fallback.
- Car location, GPS satellite status, heading, wheel speed, gear and parking brake
  feed AA sensors. Phone GPS is selectable for cars without a usable car fix.
- Media metadata and optional steering-wheel media controls for non-BT audio;
  native audio can be selected in Settings. BT remains the default without an
  explicit mode or native-audio flag.
- iDrive warnings, camera contexts and automatic-start controller focus handling
  were expanded. These are particularly relevant to overlays and hidden native UI.
- Navigation has a common cluster layer, retaining J29 Ethernet and adding the
  F-series 6WA MOST HUDTerminal driver, junction views and time-based approaches.
  The default cluster is still `j29`: a 6WA uses `NBT_CLUSTER=6wa`, plus the
  navigation setting. `NBT_HUDTERM=log` is the non-sending shadow mode. This is a
  specific 6WA profile, not a promise of compatibility with every MOST cluster.
- Firewall installation/check/removal is available from Settings via embedded
  `pf_aa`, instead of requiring broad packet-filter disabling as the only path.
- Shared protobuf readers/writers and schemas, bounds checks, session timeouts,
  keyframe recovery and reduced allocation/copy churn in video/audio/data paths.

## Validation

Full QNX ARM build (all 48 translation units listed consistently in Makefile and
CMake), 81 host checks including protoc schema roundtrips, 32-bit protocol checks
and ThreadSanitizer, and 9 Node HMI tests completed successfully. The split-touch
run was additionally checked with peer learning enabled. Logs are in
`build/merge-nov15-{qnx-final,verified,touch-peer}.log`. No vehicle
deployment or car test is part of this merge. The compiled artifacts are in
`build/`; the older experimental widget build remains in its separate worktree.

As an A/B check, the local fragment regression was compiled against the unchanged
upstream `aa_session.cpp`. It reproduced the expected assertion failure, whereas
the merged session implementation passed. The retained fragment fix is therefore
not redundant with this upstream snapshot (`build/merge-nov15-fragment-audit.log`).
