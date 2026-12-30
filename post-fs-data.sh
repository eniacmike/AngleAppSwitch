#!/system/bin/sh
# Inject global ANGLE property into RAM only (resetprop -n) without persisting to /data/property,
# so Safe Mode, module disable, TWRP removal, or uninstall immediately falls back to native driver.
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/vendor/bin:$PATH"

CFG_DIR="/data/adb/angle_app_switch"
GLOBAL_FILE="$CFG_DIR/global_mode"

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

fix_persist_prop_perms() {
  if [ -f /data/property/persistent_properties ]; then
    chown 0:0 /data/property/persistent_properties 2>/dev/null
    chmod 0600 /data/property/persistent_properties 2>/dev/null
    restorecon /data/property/persistent_properties 2>/dev/null
  fi
}

mkdir -p "$CFG_DIR" 2>/dev/null

# If an external toggle (e.g. third-party ANGLE module) or older version wrote persist.graphics.egl
# to /data/property/persistent_properties, adopt its value and migrate off disk before load_persist_props.
if DISK_EGL="$(run_resetprop -P persist.graphics.egl 2>/dev/null)"; then
  DISK_EGL="$(printf '%s' "$DISK_EGL" | tr -d ' \r\n')"
  if [ "$DISK_EGL" = "angle" ]; then
    printf 'angle\n' > "$GLOBAL_FILE"
  else
    printf 'native\n' > "$GLOBAL_FILE"
  fi
  run_resetprop -p -d persist.graphics.egl >/dev/null 2>&1
  fix_persist_prop_perms
fi

POLICY="native"
if [ -f "$GLOBAL_FILE" ]; then
  POLICY="$(tr -d ' \r\n' < "$GLOBAL_FILE" 2>/dev/null)"
fi

if [ "$POLICY" = "angle" ]; then
  run_resetprop -n persist.graphics.egl angle >/dev/null 2>&1
else
  run_resetprop -d persist.graphics.egl >/dev/null 2>&1
fi
