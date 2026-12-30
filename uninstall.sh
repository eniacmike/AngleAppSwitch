#!/system/bin/sh
# Restore native OpenGL ES driver, clean up per-app Settings.Global entries,
# and remove companion module config directory on uninstall.
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/vendor/bin:$PATH"

run_resetprop() {
  if command -v resetprop >/dev/null 2>&1; then
    resetprop "$@"
  elif [ -x /data/adb/ksu/bin/resetprop ]; then
    /data/adb/ksu/bin/resetprop "$@"
  elif [ -x /data/adb/ap/bin/resetprop ]; then
    /data/adb/ap/bin/resetprop "$@"
  elif [ -x /data/adb/magisk/magisk ]; then
    /data/adb/magisk/magisk resetprop "$@"
  else
    return 127
  fi
}

# 1. Revert global ANGLE property in both RAM and /data/property/persistent_properties.
# Safe during blocking post-fs-data (never calls setprop while init is waiting).
run_resetprop -p -d persist.graphics.egl >/dev/null 2>&1
run_resetprop -d persist.graphics.egl >/dev/null 2>&1

if [ -f /data/property/persistent_properties ]; then
  chown 0:0 /data/property/persistent_properties 2>/dev/null
  chmod 0600 /data/property/persistent_properties 2>/dev/null
  restorecon /data/property/persistent_properties 2>/dev/null
fi

# Fallback to setprop only when system is already booted and resetprop was unavailable
if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && [ "$(getprop persist.graphics.egl 2>/dev/null)" = "angle" ]; then
  setprop persist.graphics.egl "" 2>/dev/null
fi

# 2. Remove module configuration directory
rm -rf /data/adb/angle_app_switch

# 3. Clear Android Settings.Global ANGLE overrides once SettingsProvider is ready.
# Fully detached from stdio and module cwd so post-fs-data and directory removal never block.
(
  cd / 2>/dev/null || true
  i=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 300 ]; do
    sleep 2
    i=$((i + 2))
  done
  if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    sleep 3
    settings delete global angle_gl_driver_selection_pkgs </dev/null >/dev/null 2>&1
    settings delete global angle_gl_driver_selection_values </dev/null >/dev/null 2>&1
    settings delete global angle_gl_driver_all_angle </dev/null >/dev/null 2>&1
  fi
) </dev/null >/dev/null 2>&1 &

exit 0
