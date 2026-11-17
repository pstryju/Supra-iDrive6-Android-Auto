# Native dashboard shortcut with factory CarPlay appearance

The develop branch provides the small native ID6L home-screen shortcut.
With AA connected and native CarPlay unavailable, selecting it restores AA.
The icon and focused caption remain the factory **Apple CarPlay** assets.
Appearance replacement is isolated on `experiment/aa-home-branding`; it is
not part of the develop build or installer.

The owner confirmed visibility and selection on the profiled NBT Evo.
Support is limited to the supplied firmware profile; equivalent ID5
appearance/placement has not been verified. The normal Media/Radio AA entry
continues to work independently.

## Build, install and enable

Since the 2026-11-17 merge, the enable flag follows upstream's `nbt_paths`:
`home-shortcut.enable` is accepted in the selected app or data directory.
Hand installs still use `/opt/aa` and `/var/opt/aa`. For an NBTApps install,
the directories are `/var/opt/nbtapp/apps/com.github.sq00ky.android-auto` and
`/var/opt/nbtapp/data/com.github.sq00ky.android-auto`. The manual installer
continues to enable the hand-installed shortcut. Package installation does not
automatically opt into this firmware-profiled local extension.

```powershell
.\tools\build-all.ps1
.\build\deploy-evo.ps1
```

Reboot the head unit after updating the library. The installer creates
`/opt/aa/home-shortcut.enable` automatically on fresh installs and updates.
No manual activation is needed. For an older installation, enable it as root:

```sh
mount -o remount rw /fs/sda0
echo 1 > /opt/aa/home-shortcut.enable
mount -o remount ro /fs/sda0
```

The existing enable file is retained across updates. With no enable
file the integration stays off. Removing it disables the shortcut behavior
until the next installation, which creates it again;
reboot for a clean HMI lifecycle. `/dev/shmem/nbt-aad-home-probe`, when present,
puts the integration in read-only comparison mode and suppresses AA actions.

The build exports home-label.txt/home-icon.png into the plugin's private
directory. These resources support the older generic menu-entry path;
they do not replace the native ID6L shortcut's Apple CarPlay label or image.
The develop installer never patches factory PBW/PBR files and rejects an
experimental home-branding payload. Old experimental output is quarantined
when publishing a stable build.

For a head unit previously installed with experimental artwork, restore its
factory resources with the already installed
`sh /opt/aa/restore-home-branding.sh`, then reboot before testing develop.
That one-time recovery script belongs to the experimental branch.

## Native integration

`home_shortcut.cpp` verifies executable/library profiles, resolves the native
dispatcher and services, and schedules work on CHmiAppProcUnit. The plugin
library is pinned for HMI lifetime so retained callbacks cannot be unloaded
by an on-disk update. A reboot is required to load a new version.

`home_visibility.cpp` uses the existing native CarPlayVisible scene-model
setter (0x45e638) for AA ownership. It reads actual CP availability without
changing the CP service state, coding or SWT. When native CP is available,
AA releases ownership and leaves CP's visibility transitions to native code.

`home_selection.cpp` obtains CHmiSceneManager through the native HMI-thread
dependency cache (getter 0x2278f4, service at cache +8). The global resolver
does not expose this service on the supplied firmware. The scene manager's
graphics pointer (+0xf8) leads to the widget command holder (+0x204).

A separate native command observes ID_SIGNAL_CLICKAPPLECARPLAYTOUCHHOOK.
It verifies the signal parameter type/identifier and queues the existing
PluginApp startDaemonOrShow path. The original CP handler is retained.
Actual CP availability, disconnected AA, disabled integration or comparison
mode prevent the observer from taking an AA action.

The supplied HmiMain3D is 59,792,948 bytes, SHA256
`6e2267a592e8b6b8b7c66a70e1f0d4eedced798ddc90866793d82c89a85a3878`.
Loaded instruction samples, exported anchors, RTTI/vtables and library sizes
guard native calls. These are compatibility checks, not a full runtime SHA256
verification. Other firmware needs its own analysis/profile.

Enable Save logs to USB to collect [Home] visibility/selection diagnostics.
The independent CP layer handoff correction is documented in
[CP-HANDOFF.md](../CP-HANDOFF.md); its animation result still needs a car test.
