#!/bin/sh
# Run as root on hu-omap, then reboot HMI. Does not alter AA or CP services.
set -e
BASE=/opt/hmi/ID5/data/ro/bmw/id6l/widget
for file in ID56SeeNowTablet.pbw LT_State_ID6L_CarPlay_Pad.pbw; do
    [ -s "$BASE/$file.nbt-aad-original" ] || { echo "ERROR: Original missing: $file"; exit 1; }
done
ASSETS=/opt/hmi/ID5/data/ro/bmw/id6l/widgetasset/resources.pbr
mount -o remount rw /fs/sda0
trap 'mount -o remount ro /fs/sda0' 0
for file in ID56SeeNowTablet.pbw LT_State_ID6L_CarPlay_Pad.pbw; do
    cp "$BASE/$file.nbt-aad-original" "$BASE/$file.nbt-aad-restore"
    chmod 644 "$BASE/$file.nbt-aad-restore"
    mv "$BASE/$file.nbt-aad-restore" "$BASE/$file"
done
if [ -s "$ASSETS.nbt-aad-original" ]; then
    cp "$ASSETS.nbt-aad-original" "$ASSETS.nbt-aad-restore"
    chmod 644 "$ASSETS.nbt-aad-restore"
    mv "$ASSETS.nbt-aad-restore" "$ASSETS"
fi
echo 'Factory shortcut widgets restored. Reboot Evo now.'
