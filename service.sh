#!/system/bin/sh
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/vendor/bin:$PATH"
MODDIR="$(cd "${0%/*}" 2>/dev/null && pwd)"
[ -d "$MODDIR/bin" ] || MODDIR="/data/adb/modules/AngleAppSwitch"

# Wait for boot completion (max 120s) as fallback for Magisk or managers without boot-completed.sh
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 120 ]; do
  sleep 1
  i=$((i + 1))
done

# Give SettingsProvider a moment to become ready
sleep 3

# Idempotent sync: read live persist.graphics.egl, sync per-app rules, refresh module.prop badges
sh "$MODDIR/bin/angle_ctl.sh" boot_sync
