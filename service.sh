#!/system/bin/sh
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:$PATH"
MODDIR="${0%/*}"

# Wait for boot completion (max 60s)
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 60 ]; do
  sleep 1
  i=$((i + 1))
done

# Give SettingsProvider a moment to become ready
sleep 2

# Enforce configured global policy (if not set to keep) and sync per-app rules
sh "$MODDIR/bin/angle_ctl.sh" boot_sync
