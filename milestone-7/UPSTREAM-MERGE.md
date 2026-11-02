# main integration into develop — 2026-11-02

Upstream snapshot: `dc4adba` (including PR #34, Browser audio and PR #49).
Develop base: `42c89b5`.

## Included upstream changes

- Session, settings and Bluetooth fixes from PR #34. Its touch changes are
  identical to the touch fix already present on develop.
- Browser audio, mixing/ducking of media, guidance and system audio, sample-rate
  handling and audio-source release. Browser is the daemon's new default;
  explicit `NBT_AUDIO_MODE` and legacy `NBT_AUDIO_BT` settings still apply.
- Reverse-to-neutral resume timer for manual transmissions.
- Optional Android Auto navigation arrows, distance units and lane guidance for
  the J29 cluster/HUD, with a menu checkbox. It remains off by default. This is
  the J29 SOME/IP implementation, not CarPlay-to-MOST support for other BMWs.

## Preserved local work

The native dashboard shortcut, factory Apple CarPlay caption/artwork, MENU
configuration, layer capture/restoration, official AA menu images, Windows
build/deploy tooling and the simplified installer remain in develop. No
experimental widget branding was included. No SDK or license was moved into
the application repository.

The merge had one textual conflict, the RHMI app version. The merged version
is `rhmiapp-37-upstream-home-shortcut`; the daemon identifies as
`v1.8.61-develop`.

## Integration corrections

- Neither launcher silently injects `NBT_AUDIO_BT=1` when the environment file
  is absent. This lets a normal iDrive launch use the upstream Browser default;
  explicit settings in `/opt/aa/nbt-aad.env` are retained.
- Microphone/focus requests use a mutex-protected latest desired state rather
  than replaying an eight-entry queue over later main-loop ticks. Pending state
  is cleared when a session ends.
- A MIDDLE fragment cannot create a fragmented message without FIRST. LAST
  requires a recorded FIRST; BULK discards an older partial message on that
  channel. This fixes the orphan-fragment path; it does not claim complete
  validation of the upstream encrypted-size accounting.
- UDP liveness probes accept exact pong replies only from the daemon endpoint;
  the daemon accepts an exact ping. State formatting rejects truncation.
- Added incremental Makefile dependencies for the changed session/runtime
  headers and KOMBI model.

## Validation

The targeted host suite (`tools/test-host.sh`) passed: settings/audio mode
precedence, concurrent desired-state requests, mixed controller protocols,
controller captures, Bluetooth detection/handshake, service discovery, audio
mixer/route, neutral resume, navigation messages/model/runtime with fake KOMBI,
layer restoration, touch parsing/forwarding and session fragment delivery.
Session lifecycle tests completed 400 cycles each with touch forwarding off
and on, without FD growth. The Node suite passed all nine tests with firmware
fixtures enabled. Installer/test shell scripts and Windows build/deploy
scripts passed syntax checks.

Touch parser tests disable UDP peer learning with `NBT_TOUCH_CONNECT=0` to
isolate datagram assembly from the pre-existing timing-dependent Linux socket
connect transition. They do not certify that transition on the head unit.

The complete QNX Makefile build packages the merged daemon, RHMI plugin,
resources, native tests and legacy plugin into `build/`. No deployment or
on-car testing was performed as part of this merge.

Before treating this build as car-verified, check the native shortcut and
CarPlay handoff, Browser audio/guidance/Assistant, reconnect and reverse/PDC.
Keep KOMBI output disabled on an unprofiled vehicle. Existing explicit audio
settings can keep Bluetooth active despite the new default; do not overwrite
the owner's environment file to force a migration.
