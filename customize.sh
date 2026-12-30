#!/system/bin/sh
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:$PATH"

ui_print "- Installing ANGLE Per-App Switch..."

# Keep module systemless (no files mounted into /system)
touch "$MODPATH/skip_mount"

set_perm "$MODPATH/bin/angle_ctl.sh" 0 0 0755
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/boot-completed.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644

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

CFG_DIR="/data/adb/angle_app_switch"
mkdir -p "$CFG_DIR"

# First-time install: migrate existing Android global ANGLE per-app settings
if [ ! -f "$CFG_DIR/rules.conf" ]; then
  ui_print "- Importing existing per-app ANGLE rules from system settings..."
  sh "$MODPATH/bin/angle_ctl.sh" import_existing
fi

CUR_EGL="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
if [ ! -f "$CFG_DIR/global_mode" ]; then
  if [ "$CUR_EGL" = "angle" ]; then
    echo "angle" > "$CFG_DIR/global_mode"
  else
    echo "native" > "$CFG_DIR/global_mode"
  fi
fi

# Migrate any disk-persisted persist.graphics.egl (e.g. from v1.1.4) to RAM-only (-n)
# so Safe Mode / module disable / uninstall can always fall back to native driver.
if run_resetprop -P persist.graphics.egl >/dev/null 2>&1; then
  if [ "$CUR_EGL" = "angle" ]; then
    echo "angle" > "$CFG_DIR/global_mode"
  fi
  run_resetprop -p -d persist.graphics.egl >/dev/null 2>&1
  if [ -f /data/property/persistent_properties ]; then
    chown 0:0 /data/property/persistent_properties 2>/dev/null
    chmod 0600 /data/property/persistent_properties 2>/dev/null
    restorecon /data/property/persistent_properties 2>/dev/null
  fi
  if [ "$CUR_EGL" = "angle" ]; then
    run_resetprop -n persist.graphics.egl angle >/dev/null 2>&1
  fi
fi

# Detect whether a third-party ANGLE library module is installed
EXT_ANGLE_FOUND=0
for d in /data/adb/modules/* /data/adb/modules_update/*; do
  [ -d "$d" ] || continue
  [ "${d##*/}" = "$MODID" ] && continue
  if [ -f "$d/system/lib64/libGLESv2_angle.so" ] || [ -f "$d/system/lib64/libEGL_angle.so" ]; then
    EXT_ANGLE_FOUND=1
    break
  fi
done

if [ "$EXT_ANGLE_FOUND" = "1" ]; then
  ui_print "- Detected third-party ANGLE library module"
else
  ui_print "- Using system built-in ANGLE libraries (if present)"
fi

ui_print "- Open WebUI in KernelSU Manager to toggle ANGLE per app."
