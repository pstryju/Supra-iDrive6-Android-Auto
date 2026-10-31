#!/bin/sh
# Run as root on hu-omap: sh install.sh [payload-directory] [--with-tools]
set -e
umask 022
case "$0" in
    */*) cd "${0%/*}" ;;
esac
SOURCE=
WITH_TOOLS=0
for arg in "$@"; do
    case "$arg" in
        --with-tools) WITH_TOOLS=1 ;;
        -*) echo "ERROR: Unknown option: $arg"; exit 1 ;;
        *)
            [ -z "$SOURCE" ] || { echo 'ERROR: Specify only one payload directory.'; exit 1; }
            SOURCE=$arg
            ;;
    esac
done
if [ -z "$SOURCE" ]; then
    if [ -s ./nbt-aad ]; then SOURCE=.
    elif [ -s ./build/nbt-aad ]; then SOURCE=./build
    else echo 'ERROR: No payload beside install.sh or in build/.'; exit 1
    fi
fi
APP=/opt/aa
HMI=/opt/hmi/ID5/data/ro/Plugins/NbtAad
[ -d /opt/hmi/ID5/data/ro ] || {
    echo 'ERROR: Run on hu-omap.'
    exit 1
}
for file in nbt-aad libNbtAad.so NbtAad.xml NbtAad_ALL_Texts.zip NbtAad_ALL_Images.zip NbtAad.manifest; do
    [ -s "$SOURCE/$file" ] || {
        echo "ERROR: Missing or empty file: $SOURCE/$file"
        exit 1
    }
done
if [ "$WITH_TOOLS" = 1 ]; then
    for file in test_display test_controls; do
        [ -s "$SOURCE/tools/$file" ] || {
            echo "ERROR: Missing or empty tool: $SOURCE/tools/$file"
            exit 1
        }
    done
fi
for file in NbtAad_Direct.xml NbtAad_Multimedia.xml home-label.txt home-icon.png; do
    if [ -e "$SOURCE/$file" ] && [ ! -s "$SOURCE/$file" ]; then
        echo "ERROR: Empty optional file: $SOURCE/$file"
        exit 1
    fi
done
echo "Installing from: $SOURCE"
mount -o remount rw /fs/sda0
if [ -d "$SOURCE/home-branding" ]; then
    [ -s "$SOURCE/home-branding/home-branding-check" ] || { echo 'ERROR: Branding checker missing.'; exit 1; }
    mkdir -p /fs/sda0/var/tmp
    checker=/fs/sda0/var/tmp/nbt-aad-branding-check-$$
    cp "$SOURCE/home-branding/home-branding-check" "$checker"
    chmod 755 "$checker"
    if ! "$checker" "$SOURCE/home-branding"; then
        rm -f "$checker"
        echo 'ERROR: Branding profile check failed. Installation stopped.'
        exit 1
    fi
    rm -f "$checker"
fi
mkdir -p "$APP" "$HMI"

# Stage first and rename old files instead of overwriting loaded binaries.
install_file() {
    source_file=$1
    target=$2
    mode=$3
    backup="$target.old-$$"
    [ ! -e "$backup" ] || {
        echo "ERROR: Backup already exists: $backup"
        exit 1
    }
    cp "$source_file" "$target.new-$$"
    chmod "$mode" "$target.new-$$"
    if [ -e "$target" ]; then mv "$target" "$backup"; fi
    if ! mv "$target.new-$$" "$target"; then
        if [ -e "$backup" ]; then mv "$backup" "$target"; fi
        exit 1
    fi
    echo "Installed: $target"
}
install_file "$SOURCE/nbt-aad" "$APP/nbt-aad" 755
install_file "$SOURCE/libNbtAad.so" "$HMI/libNbtAad.so" 755
install_file "$SOURCE/NbtAad.xml" "$HMI/NbtAad.xml" 644
install_file "$SOURCE/NbtAad_ALL_Texts.zip" "$HMI/NbtAad_ALL_Texts.zip" 644
install_file "$SOURCE/NbtAad_ALL_Images.zip" "$HMI/NbtAad_ALL_Images.zip" 644
for file in NbtAad_Direct.xml NbtAad_Multimedia.xml home-label.txt home-icon.png; do
    if [ -s "$SOURCE/$file" ]; then
        install_file "$SOURCE/$file" "$HMI/$file" 644
    fi
done
if [ "$WITH_TOOLS" = 1 ]; then
    mkdir -p "$APP/tools"
    for file in test_display test_controls; do
        install_file "$SOURCE/tools/$file" "$APP/tools/$file" 755
    done
fi
if [ -d "$SOURCE/home-branding" ]; then
    BASE=/opt/hmi/ID5/data/ro/bmw/id6l
    mkdir -p "$BASE/widgetasset/NbtAad_Pad/resources"
    for file in ID56SeeNowTablet.pbw LT_State_ID6L_CarPlay_Pad.pbw; do
        if [ ! -e "$BASE/widget/$file.nbt-aad-original" ]; then
            cp "$BASE/widget/$file" "$BASE/widget/$file.nbt-aad-original"
        fi
        install_file "$SOURCE/home-branding/widget/$file" "$BASE/widget/$file" 644
    done
    install_file "$SOURCE/home-branding/widgetasset/NbtAad_Pad/widget.pbw" "$BASE/widgetasset/NbtAad_Pad/widget.pbw" 644
    for file in carplay_inactive.png carplay_selected.png carplay_touch.png; do
        install_file "$SOURCE/home-branding/widgetasset/NbtAad_Pad/resources/$file" "$BASE/widgetasset/NbtAad_Pad/resources/$file" 644
    done
    if [ ! -e "$BASE/widgetasset/resources.pbr.nbt-aad-original" ]; then
        cp "$BASE/widgetasset/resources.pbr" "$BASE/widgetasset/resources.pbr.nbt-aad-original"
    fi
    # Publish the new asset bundle only after all of its files exist.
    install_file "$SOURCE/home-branding/widgetasset/resources.pbr" "$BASE/widgetasset/resources.pbr" 644
    echo 'Installed conditional AA appearance; factory CarPlay resources preserved.'
fi
if [ -s "$SOURCE/restore-home-branding.sh" ]; then
    install_file "$SOURCE/restore-home-branding.sh" "$APP/restore-home-branding.sh" 755
fi
# Manifest last: publish the new plugin after its files exist.
install_file "$SOURCE/NbtAad.manifest" "$HMI/NbtAad.manifest" 644
echo 'DONE. Reboot the head unit now (hold power about 30 seconds).'
echo 'Do not start Android Auto before reboot. Backups: *.old-<PID> beside installed files.'
echo 'Existing settings are preserved. legacy/ and build metadata are not installed.'
