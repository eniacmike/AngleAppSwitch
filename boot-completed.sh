#!/system/bin/sh
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/vendor/bin:$PATH"
MODDIR="$(cd "${0%/*}" 2>/dev/null && pwd)"
[ -d "$MODDIR/bin" ] || MODDIR="/data/adb/modules/AngleAppSwitch"

# Give SettingsProvider a moment after boot_completed
sleep 2

# Read live persist.graphics.egl, sync per-app rules, and refresh module.prop badges
sh "$MODDIR/bin/angle_ctl.sh" boot_sync
