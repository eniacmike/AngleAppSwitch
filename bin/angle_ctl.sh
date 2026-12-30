#!/system/bin/sh
# ANGLE Per-App Switch CLI controller (Android mksh / POSIX sh compatible)
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/vendor/bin:$PATH"

SCRIPT_DIR="$(cd "${0%/*}" 2>/dev/null && pwd)"
MODDIR="${SCRIPT_DIR%/bin}"
CFG_DIR="/data/adb/angle_app_switch"
RULES_FILE="$CFG_DIR/rules.conf"
GLOBAL_FILE="$CFG_DIR/global_mode"
MOD_PROP="$MODDIR/module.prop"

mkdir -p "$CFG_DIR"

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

valid_pkg() {
  case "$1" in
    ""|*[!A-Za-z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}

trim_cr() {
  printf '%s' "$1" | tr -d '\r'
}

decode_vk_ver() {
  RAW="$(printf '%s' "$1" | tr -d ' \r\n",')"
  RAW="${RAW%%.*}"
  case "$RAW" in
    ""|0|0x0|0X0) return 0 ;;
    0x*|0X*) N=$((RAW)) ;;
    *[!0-9]*) return 0 ;;
    *) N="$RAW" ;;
  esac
  [ "$N" -le 0 ] 2>/dev/null && return 0
  MAJ=$(( (N >> 22) & 127 ))
  MIN=$(( (N >> 12) & 1023 ))
  PAT=$(( N & 4095 ))
  [ "$MAJ" -le 0 ] && return 0
  if [ "$PAT" -gt 0 ]; then
    printf '%s.%s.%s' "$MAJ" "$MIN" "$PAT"
  else
    printf '%s.%s' "$MAJ" "$MIN"
  fi
}

decode_gles_ver() {
  RAW="$(printf '%s' "$1" | tr -d ' \r\n')"
  case "$RAW" in
    ""|0|*[!0-9]*) return 0 ;;
  esac
  MAJ=$(( (RAW >> 16) & 65535 ))
  MIN=$(( RAW & 65535 ))
  [ "$MAJ" -gt 0 ] && printf '%s.%s' "$MAJ" "$MIN"
}

load_hw_specs() {
  HW_CACHE="$CFG_DIR/.hw_cache"
  BOOT_ID="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d ' \r\n')"
  GPU_NAME=""
  SYS_GLES_VER=""
  SYS_VK_VER=""
  LOADER_VK_VER=""
  VK_DRV_INFO=""

  if [ -n "$BOOT_ID" ] && [ -f "$HW_CACHE" ]; then
    CACHED_BOOT="$(grep '^BOOT_ID=' "$HW_CACHE" 2>/dev/null | cut -d'=' -f2-)"
    if [ "$CACHED_BOOT" = "$BOOT_ID" ]; then
      GPU_NAME="$(grep '^GPU_NAME=' "$HW_CACHE" | cut -d'=' -f2-)"
      SYS_GLES_VER="$(grep '^SYS_GLES_VER=' "$HW_CACHE" | cut -d'=' -f2-)"
      SYS_VK_VER="$(grep '^SYS_VK_VER=' "$HW_CACHE" | cut -d'=' -f2-)"
      LOADER_VK_VER="$(grep '^LOADER_VK_VER=' "$HW_CACHE" | cut -d'=' -f2-)"
      VK_DRV_INFO="$(grep '^VK_DRV_INFO=' "$HW_CACHE" | cut -d'=' -f2-)"
      return 0
    fi
  fi

  GLES_RAW="$(getprop ro.opengles.version 2>/dev/null | tr -d ' \r\n')"
  SYS_GLES_VER="$(decode_gles_ver "$GLES_RAW")"

  VK_LINES="$(cmd gpu vkjson </dev/null 2>/dev/null | grep -E '"apiVersion"|"deviceName"|"driverName"|"driverInfo"')"
  if [ -n "$VK_LINES" ]; then
    FIRST_API="$(printf '%s\n' "$VK_LINES" | grep '"apiVersion"' | head -n 1 | cut -d':' -f2)"
    DEV_API="$(printf '%s\n' "$VK_LINES" | grep '"apiVersion"' | tail -n 1 | cut -d':' -f2)"
    LOADER_VK_VER="$(decode_vk_ver "$FIRST_API")"
    SYS_VK_VER="$(decode_vk_ver "$DEV_API")"
    GPU_NAME="$(printf '%s\n' "$VK_LINES" | grep -m 1 '"deviceName"' | cut -d':' -f2- | sed 's/^[[:space:]]*"//; s/"[[:space:]]*,*[[:space:]]*$//' | tr -d '\r')"
    DRV_NAME="$(printf '%s\n' "$VK_LINES" | grep -m 1 '"driverName"' | cut -d':' -f2- | sed 's/^[[:space:]]*"//; s/"[[:space:]]*,*[[:space:]]*$//; s/Technologies Inc\. //' | tr -d '\r')"
    DRV_DATE="$(printf '%s\n' "$VK_LINES" | grep -m 1 '"driverInfo"' | grep -oE 'Date:[[:space:]]*[0-9/.-]+' | head -n 1 | sed 's/Date:[[:space:]]*//')"
    if [ -n "$DRV_NAME" ] && [ -n "$DRV_DATE" ]; then
      VK_DRV_INFO="$DRV_NAME ($DRV_DATE)"
    elif [ -n "$DRV_NAME" ]; then
      VK_DRV_INFO="$DRV_NAME"
    fi
  fi

  if [ -z "$SYS_VK_VER" ] || [ -z "$SYS_GLES_VER" ]; then
    GPU_HEAD="$(dumpsys gpu </dev/null 2>/dev/null | head -n 25)"
    if [ -z "$SYS_VK_VER" ]; then
      VK_HEAD="$(printf '%s\n' "$GPU_HEAD" | grep -m 1 '^vulkanVersion = ' | cut -d'=' -f2)"
      SYS_VK_VER="$(decode_vk_ver "$VK_HEAD")"
    fi
    if [ -z "$SYS_GLES_VER" ]; then
      GL_HEAD="$(printf '%s\n' "$GPU_HEAD" | grep -m 1 '^glesVersion = ' | cut -d'=' -f2)"
      SYS_GLES_VER="$(decode_gles_ver "$GL_HEAD")"
    fi
  fi

  if [ -n "$BOOT_ID" ] && [ -n "$SYS_VK_VER" ]; then
    {
      printf 'BOOT_ID=%s\n' "$BOOT_ID"
      printf 'GPU_NAME=%s\n' "$GPU_NAME"
      printf 'SYS_GLES_VER=%s\n' "$SYS_GLES_VER"
      printf 'SYS_VK_VER=%s\n' "$SYS_VK_VER"
      printf 'LOADER_VK_VER=%s\n' "$LOADER_VK_VER"
      printf 'VK_DRV_INFO=%s\n' "$VK_DRV_INFO"
    } > "$HW_CACHE" 2>/dev/null
  fi
}

find_ext_angle_mod() {
  for d in /data/adb/modules/*; do
    [ -d "$d" ] || continue
    [ "${d##*/}" = "AngleAppSwitch" ] && continue
    if [ -f "$d/disable" ] || [ -f "$d/remove" ]; then
      continue
    fi
    if [ -f "$d/system/lib64/libGLESv2_angle.so" ] || [ -f "$d/system/lib64/libEGL_angle.so" ]; then
      printf '%s\n' "$d"
      return 0
    fi
  done
  return 1
}

sync_ext_angle_mod() {
  EXT_DIR="$(find_ext_angle_mod)" || return 0
  if [ -f "$EXT_DIR/service.sh" ]; then
    sh "$EXT_DIR/service.sh" >/dev/null 2>&1
  fi
}

import_existing() {
  PKGS_RAW="$(settings get global angle_gl_driver_selection_pkgs </dev/null 2>/dev/null | tr -d '\r\n')"
  VALS_RAW="$(settings get global angle_gl_driver_selection_values </dev/null 2>/dev/null | tr -d '\r\n')"
  : > "$RULES_FILE"
  if [ -z "$PKGS_RAW" ] || [ "$PKGS_RAW" = "null" ] || [ -z "$VALS_RAW" ] || [ "$VALS_RAW" = "null" ]; then
    return 0
  fi

  TMP_P="$CFG_DIR/.pkgs.tmp"
  TMP_V="$CFG_DIR/.vals.tmp"
  printf '%s\n' "$PKGS_RAW" | tr ',' '\n' > "$TMP_P"
  printf '%s\n' "$VALS_RAW" | tr ',' '\n' > "$TMP_V"

  exec 3<"$TMP_P" 4<"$TMP_V"
  while IFS= read -r p <&3 && IFS= read -r v <&4; do
    p="$(trim_cr "$p")"
    v="$(trim_cr "$v")"
    if valid_pkg "$p" && { [ "$v" = "angle" ] || [ "$v" = "native" ]; }; then
      printf '%s=%s\n' "$p" "$v" >> "$RULES_FILE"
    fi
  done
  exec 3<&- 4<&-
  rm -f "$TMP_P" "$TMP_V"
}

ensure_rules_file() {
  if [ ! -f "$RULES_FILE" ]; then
    import_existing
  fi
}

detect_zygote_egl() {
  ZYGOTE_EGL="unknown"
  set -- $(pidof zygote64 2>/dev/null)
  ZPID="$1"
  if [ -z "$ZPID" ]; then
    set -- $(pidof zygote 2>/dev/null)
    ZPID="$1"
  fi
  if [ -n "$ZPID" ] && [ -r "/proc/$ZPID/maps" ]; then
    if grep -qE 'lib(EGL|GLESv2)_angle\.so' "/proc/$ZPID/maps" 2>/dev/null; then
      ZYGOTE_EGL="angle"
    elif grep -qE 'lib(EGL|GLESv2)_(adreno|mali|powervr|mtk|tegra|vivante|samsung)\.so|/vendor/lib(64)?/egl/lib(EGL|GLES)' "/proc/$ZPID/maps" 2>/dev/null; then
      ZYGOTE_EGL="native"
    else
      ZYGOTE_EGL="none"
    fi
  fi
}

detect_home_pkg() {
  HOME_PKG=""
  HOME_LINE="$(cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME </dev/null 2>/dev/null | tail -n 1 | tr -d ' \r\n')"
  case "$HOME_LINE" in
    */*)
      CAND="${HOME_LINE%%/*}"
      if [ "$CAND" != "android" ] && valid_pkg "$CAND"; then
        HOME_PKG="$CAND"
      fi
      ;;
  esac
}

update_mod_prop() {
  [ -f "$MOD_PROP" ] || return 0
  ensure_rules_file
  EGL_NOW="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
  [ "$EGL_NOW" = "angle" ] || EGL_NOW="native"
  detect_zygote_egl
  REBOOT_NOTE=""
  if { [ "$ZYGOTE_EGL" = "angle" ] || [ "$ZYGOTE_EGL" = "native" ]; } && [ "$ZYGOTE_EGL" != "$EGL_NOW" ]; then
    if [ "$EGL_NOW" = "angle" ]; then
      REBOOT_NOTE="·建议重启"
    else
      REBOOT_NOTE="·待重启"
    fi
  fi
  ANGLE_CNT=0
  NATIVE_CNT=0
  while IFS='=' read -r p v; do
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    [ "$v" = "angle" ] && ANGLE_CNT=$((ANGLE_CNT + 1))
    [ "$v" = "native" ] && NATIVE_CNT=$((NATIVE_CNT + 1))
  done < "$RULES_FILE"

  if [ "$EGL_NOW" = "angle" ]; then
    TAG="[✅ 全局ANGLE${REBOOT_NOTE} | 单独原生:${NATIVE_CNT} 单独ANGLE:${ANGLE_CNT}]"
  else
    TAG="[✅ 全局原生${REBOOT_NOTE} | 单独ANGLE:${ANGLE_CNT} 单独原生:${NATIVE_CNT}]"
  fi

  NEW_DESC="description=${TAG} 通过 KSU WebUI 逐应用单独切换 ANGLE / 原生 OpenGL ES 驱动，免重启即时生效，兼容系统内置 ANGLE 库或第三方 ANGLE 库模块。"
  CUR_DESC="$(grep -m 1 '^description=' "$MOD_PROP" 2>/dev/null | tr -d '\r')"
  [ "$CUR_DESC" = "$NEW_DESC" ] && return 0

  TMP_PROP="$CFG_DIR/.module.prop.tmp"
  while IFS= read -r line; do
    case "$line" in
      description=*)
        printf '%s\n' "$NEW_DESC"
        ;;
      *)
        printf '%s\n' "$line"
        ;;
    esac
  done < "$MOD_PROP" > "$TMP_PROP"
  mv "$TMP_PROP" "$MOD_PROP"
  chmod 0644 "$MOD_PROP" 2>/dev/null
}

apply_rules() {
  ensure_rules_file
  PKGS=""
  VALS=""
  HAS_NATIVE=0

  while IFS='=' read -r p v; do
    p="$(trim_cr "$p")"
    v="$(trim_cr "$v")"
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    if valid_pkg "$p" && { [ "$v" = "angle" ] || [ "$v" = "native" ]; }; then
      if [ -z "$PKGS" ]; then
        PKGS="$p"
        VALS="$v"
      else
        PKGS="$PKGS,$p"
        VALS="$VALS,$v"
      fi
      [ "$v" = "native" ] && HAS_NATIVE=1
    fi
  done < "$RULES_FILE"

  # Clear angle_gl_driver_all_angle if forced to 1, otherwise per-app native rules are ignored
  ALL_ANGLE="$(settings get global angle_gl_driver_all_angle </dev/null 2>/dev/null | tr -d '\r\n')"
  if [ "$ALL_ANGLE" = "1" ] && [ "$HAS_NATIVE" = "1" ]; then
    settings delete global angle_gl_driver_all_angle </dev/null >/dev/null 2>&1
  fi

  if [ -n "$PKGS" ]; then
    settings put global angle_gl_driver_selection_pkgs "$PKGS" </dev/null >/dev/null 2>&1
    settings put global angle_gl_driver_selection_values "$VALS" </dev/null >/dev/null 2>&1
  else
    settings delete global angle_gl_driver_selection_pkgs </dev/null >/dev/null 2>&1
    settings delete global angle_gl_driver_selection_values </dev/null >/dev/null 2>&1
  fi

  update_mod_prop
}

set_rule() {
  PKG="$1"
  MODE="$2"
  FORCE_STOP="${3:-1}"

  if ! valid_pkg "$PKG"; then
    echo "ERR: invalid package name" >&2
    return 1
  fi
  case "$MODE" in
    angle|native|default) ;;
    *)
      echo "ERR: invalid mode (use angle, native, or default)" >&2
      return 1
      ;;
  esac

  ensure_rules_file
  TMP_R="$CFG_DIR/.rules.tmp"
  : > "$TMP_R"
  while IFS='=' read -r p v; do
    p="$(trim_cr "$p")"
    v="$(trim_cr "$v")"
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    if [ "$p" != "$PKG" ] && valid_pkg "$p" && { [ "$v" = "angle" ] || [ "$v" = "native" ]; }; then
      printf '%s=%s\n' "$p" "$v" >> "$TMP_R"
    fi
  done < "$RULES_FILE"

  if [ "$MODE" = "angle" ] || [ "$MODE" = "native" ]; then
    printf '%s=%s\n' "$PKG" "$MODE" >> "$TMP_R"
  fi
  mv "$TMP_R" "$RULES_FILE"

  apply_rules

  if [ "$FORCE_STOP" = "1" ]; then
    # Brief delay so SettingsProvider propagates rules to system_server before persistent apps respawn
    sleep 0.3
    am force-stop "$PKG" </dev/null >/dev/null 2>&1
  fi
  echo "OK:$PKG=$MODE"
}

set_global_mode() {
  POLICY="$1"
  case "$POLICY" in
    angle)
      echo "angle" > "$GLOBAL_FILE"
      # Keep /data/property/persistent_properties free of persist.graphics.egl and set RAM-only (-n),
      # so Safe Mode, module disable, TWRP removal, or uninstall immediately recovers to native driver.
      run_resetprop -p -d persist.graphics.egl >/dev/null 2>&1
      fix_persist_prop_perms
      if ! run_resetprop -n persist.graphics.egl angle >/dev/null 2>&1; then
        setprop persist.graphics.egl angle
      fi
      ;;
    native)
      echo "native" > "$GLOBAL_FILE"
      run_resetprop -p -d persist.graphics.egl >/dev/null 2>&1
      run_resetprop -d persist.graphics.egl >/dev/null 2>&1
      fix_persist_prop_perms
      if [ "$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')" = "angle" ]; then
        setprop persist.graphics.egl ""
      fi
      ;;
    keep)
      echo "keep" > "$GLOBAL_FILE"
      ;;
    *)
      echo "ERR: invalid global mode (use angle, native, or keep)" >&2
      return 1
      ;;
  esac

  # Sync third-party ANGLE library module status badge if present
  sync_ext_angle_mod

  apply_rules
  echo "OK:GLOBAL=$POLICY"
}

boot_sync() {
  # Trust live persist.graphics.egl (injected by post-fs-data.sh or external ANGLE module)
  EGL_NOW="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
  [ "$EGL_NOW" = "angle" ] || EGL_NOW="native"
  printf '%s\n' "$EGL_NOW" > "$GLOBAL_FILE" 2>/dev/null
  sync_ext_angle_mod

  # Re-read in case third-party module service.sh toggled persist.graphics.egl, and demote any
  # disk-persisted entry to RAM-only so Safe Mode / module disable recovery stays guaranteed.
  EGL_NOW="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
  [ "$EGL_NOW" = "angle" ] || EGL_NOW="native"
  printf '%s\n' "$EGL_NOW" > "$GLOBAL_FILE" 2>/dev/null
  if run_resetprop -P persist.graphics.egl >/dev/null 2>&1; then
    run_resetprop -p -d persist.graphics.egl >/dev/null 2>&1
    fix_persist_prop_perms
    if [ "$EGL_NOW" = "angle" ]; then
      run_resetprop -n persist.graphics.egl angle >/dev/null 2>&1
    fi
  fi

  apply_rules
}

cmd_status() {
  ensure_rules_file
  EGL_NOW="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
  [ "$EGL_NOW" = "angle" ] || EGL_NOW="native"
  POLICY="$EGL_NOW"
  if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    CUR_SAVED=""
    [ -f "$GLOBAL_FILE" ] && CUR_SAVED="$(tr -d ' \r\n' < "$GLOBAL_FILE" 2>/dev/null)"
    if [ "$CUR_SAVED" != "$EGL_NOW" ]; then
      printf '%s\n' "$EGL_NOW" > "$GLOBAL_FILE" 2>/dev/null
    fi
  fi
  # Keep module.prop badge automatically synced with live persist.graphics.egl & Zygote state (only writes if changed)
  update_mod_prop

  MAIN_MOD=0
  MAIN_VER="未安装（使用系统内置 ANGLE 库）"
  EXT_DIR="$(find_ext_angle_mod)"
  if [ -n "$EXT_DIR" ]; then
    MAIN_MOD=1
    if [ -f "$EXT_DIR/module.prop" ]; then
      MAIN_VER="$(grep '^version=' "$EXT_DIR/module.prop" | head -n 1 | cut -d'=' -f2- | tr -d '\r')"
    else
      MAIN_VER="已启用"
    fi
  fi

  SYS_SO=0
  [ -f "/system/lib64/libGLESv2_angle.so" ] && SYS_SO=1

  ACTIVE_GLES="$(dumpsys SurfaceFlinger </dev/null 2>/dev/null | grep -m 1 '^GLES:' | sed 's/^GLES:[[:space:]]*//' | tr -d '\r')"
  load_hw_specs
  detect_zygote_egl
  detect_home_pkg

  PENDING_REBOOT=0
  if { [ "$ZYGOTE_EGL" = "angle" ] || [ "$ZYGOTE_EGL" = "native" ]; } && [ "$ZYGOTE_EGL" != "$EGL_NOW" ]; then
    PENDING_REBOOT=1
  fi

  ANGLE_CNT=0
  NATIVE_CNT=0
  while IFS='=' read -r p v; do
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    [ "$v" = "angle" ] && ANGLE_CNT=$((ANGLE_CNT + 1))
    [ "$v" = "native" ] && NATIVE_CNT=$((NATIVE_CNT + 1))
  done < "$RULES_FILE"

  printf 'GLOBAL_EGL=%s\n' "$EGL_NOW"
  printf 'GLOBAL_POLICY=%s\n' "$POLICY"
  printf 'ZYGOTE_EGL=%s\n' "$ZYGOTE_EGL"
  printf 'PENDING_REBOOT=%s\n' "$PENDING_REBOOT"
  printf 'HOME_PKG=%s\n' "$HOME_PKG"
  printf 'MAIN_MOD=%s\n' "$MAIN_MOD"
  printf 'MAIN_VER=%s\n' "$MAIN_VER"
  printf 'SYS_ANGLE_SO=%s\n' "$SYS_SO"
  printf 'ACTIVE_GLES=%s\n' "$ACTIVE_GLES"
  printf 'GPU_NAME=%s\n' "${GPU_NAME:-未知 GPU}"
  printf 'SYS_GLES_VER=%s\n' "${SYS_GLES_VER:-3.2}"
  printf 'SYS_VK_VER=%s\n' "${SYS_VK_VER:-未知}"
  printf 'LOADER_VK_VER=%s\n' "${LOADER_VK_VER:-}"
  printf 'VK_DRV_INFO=%s\n' "${VK_DRV_INFO:-}"
  printf 'ANGLE_CNT=%s\n' "$ANGLE_CNT"
  printf 'NATIVE_CNT=%s\n' "$NATIVE_CNT"
}

cmd_list_rules() {
  ensure_rules_file
  cat "$RULES_FILE"
}

dump_installed_pkgs() {
  OUT_FILE="$1"
  # Never expose /data/adb file descriptors directly to Binder commands (SELinux denies system_server access to adb_data_file)
  pm list packages </dev/null 2>/dev/null | sed 's/^package://' | tr -d '\r' > "$OUT_FILE"
  if [ ! -s "$OUT_FILE" ] && [ -r "/data/system/packages.list" ]; then
    cut -d' ' -f1 /data/system/packages.list | tr -d '\r' > "$OUT_FILE"
  fi
}

pkg_is_installed() {
  PKG_CHK="$1"
  INST_FILE="$2"
  if [ -d "/data/data/$PKG_CHK" ] || [ -d "/data/user/0/$PKG_CHK" ]; then
    return 0
  fi
  # Fail-safe: if package list could not be queried, assume installed so we never false-positive
  if [ ! -s "$INST_FILE" ]; then
    return 0
  fi
  grep -Fxq "$PKG_CHK" "$INST_FILE" 2>/dev/null
}

cmd_list_rules_ext() {
  ensure_rules_file
  TMP_INST="$CFG_DIR/.installed.tmp"
  dump_installed_pkgs "$TMP_INST"
  while IFS='=' read -r p v; do
    p="$(trim_cr "$p")"
    v="$(trim_cr "$v")"
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    if pkg_is_installed "$p" "$TMP_INST"; then
      printf '%s=%s=1\n' "$p" "$v"
    else
      printf '%s=%s=0\n' "$p" "$v"
    fi
  done < "$RULES_FILE"
  rm -f "$TMP_INST"
}

cmd_prune() {
  ensure_rules_file
  TMP_INST="$CFG_DIR/.installed.tmp"
  dump_installed_pkgs "$TMP_INST"
  if [ ! -s "$TMP_INST" ]; then
    rm -f "$TMP_INST"
    echo "ERR: unable to query installed packages" >&2
    return 1
  fi
  TMP_R="$CFG_DIR/.rules.prune.tmp"
  : > "$TMP_R"
  REMOVED=0
  while IFS='=' read -r p v; do
    p="$(trim_cr "$p")"
    v="$(trim_cr "$v")"
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    if pkg_is_installed "$p" "$TMP_INST"; then
      printf '%s=%s\n' "$p" "$v" >> "$TMP_R"
    else
      REMOVED=$((REMOVED + 1))
    fi
  done < "$RULES_FILE"
  rm -f "$TMP_INST"
  mv "$TMP_R" "$RULES_FILE"
  apply_rules
  echo "OK:PRUNED=$REMOVED"
}

cmd_list_apps() {
  SCOPE="${1:-third}"
  if [ "$SCOPE" = "all" ]; then
    pm list packages </dev/null 2>/dev/null | sed 's/^package://' | tr -d '\r' | sort -u
  else
    pm list packages -3 </dev/null 2>/dev/null | sed 's/^package://' | tr -d '\r' | sort -u
  fi
}

cmd_check_app() {
  PKG="$1"
  if ! valid_pkg "$PKG"; then
    echo "ERR: invalid package" >&2
    return 1
  fi

  load_hw_specs
  detect_zygote_egl
  APP_VK_VER="${SYS_VK_VER:-1.1}"

  # 1. Fast path (~15ms): live inspection of /proc/<pid>/maps across main + distinct child processes under same UID
  MAIN_PID=""
  set -- $(pidof "$PKG" 2>/dev/null)
  [ -n "$1" ] && MAIN_PID="$1"

  SCAN_PIDS="$MAIN_PID"
  APP_UID="$(stat -c %u "/data/data/$PKG" 2>/dev/null | tr -d ' \r\n')"
  if [ -n "$APP_UID" ] && [ "$APP_UID" -ge 10000 ] 2>/dev/null; then
    SEEN_COMMS="|"
    CNT=0
    TMP_PS="$CFG_DIR/.ps.tmp"
    ps -u "$APP_UID" -o PID=,COMM= </dev/null 2>/dev/null | cat > "$TMP_PS"
    while read -r upid ucomm; do
      [ -z "$upid" ] && continue
      [ "$upid" = "$MAIN_PID" ] && continue
      case "$SEEN_COMMS" in
        *"|$ucomm|"*) continue ;;
      esac
      SEEN_COMMS="${SEEN_COMMS}${ucomm}|"
      if [ -z "$SCAN_PIDS" ]; then
        SCAN_PIDS="$upid"
      else
        SCAN_PIDS="$SCAN_PIDS $upid"
      fi
      CNT=$((CNT + 1))
      [ "$CNT" -ge 8 ] && break
    done < "$TMP_PS"
    rm -f "$TMP_PS"
  fi

  if [ -n "$SCAN_PIDS" ]; then
    LIVE_DRIVER="NO_GL"
    LIVE_VK="NONE"
    SUBPROC_TURNIP="0"
    MESA_VER=""
    FIRST_ALIVE_PID=""

    for p in $SCAN_PIDS; do
      [ -r "/proc/$p/maps" ] || continue
      [ -z "$FIRST_ALIVE_PID" ] && FIRST_ALIVE_PID="$p"

      if [ "$p" = "$MAIN_PID" ] || [ "$LIVE_DRIVER" = "NO_GL" ]; then
        HAS_ANGLE_EGL=0
        HAS_ANGLE_ANY=0
        HAS_NATIVE_ANY=0
        grep -qE 'libEGL_angle\.so' "/proc/$p/maps" 2>/dev/null && HAS_ANGLE_EGL=1
        if [ "$HAS_ANGLE_EGL" = "1" ] || grep -qE 'libGLESv2_angle\.so' "/proc/$p/maps" 2>/dev/null; then
          HAS_ANGLE_ANY=1
        fi
        grep -qE 'lib(EGL|GLESv2)_(adreno|mali|powervr|mtk|tegra|vivante|samsung)\.so|/vendor/lib(64)?/egl/lib(EGL|GLES)' "/proc/$p/maps" 2>/dev/null && HAS_NATIVE_ANY=1

        if [ "$HAS_ANGLE_ANY" = "1" ] && [ "$HAS_NATIVE_ANY" = "1" ]; then
          # Both appear when Zygote preloaded one driver and the app dynamically switched to the other
          if [ "$ZYGOTE_EGL" = "angle" ]; then
            LIVE_DRIVER="NATIVE"
          elif [ "$ZYGOTE_EGL" = "native" ]; then
            LIVE_DRIVER="ANGLE"
          elif [ "$HAS_ANGLE_EGL" = "1" ]; then
            LIVE_DRIVER="ANGLE"
          else
            LIVE_DRIVER="NATIVE"
          fi
        elif [ "$HAS_ANGLE_ANY" = "1" ]; then
          LIVE_DRIVER="ANGLE"
        elif [ "$HAS_NATIVE_ANY" = "1" ]; then
          LIVE_DRIVER="NATIVE"
        fi
      fi

      TURNIP_LINE="$(grep -m 1 -E 'libvulkan_freedreno\.so|turnip.*\.so' "/proc/$p/maps" 2>/dev/null)"
      if [ -n "$TURNIP_LINE" ]; then
        LIVE_VK="TURNIP"
        [ "$p" != "$MAIN_PID" ] && SUBPROC_TURNIP="1"
        SO_PATH="/${TURNIP_LINE#*/}"
        SO_PATH="$(trim_cr "$SO_PATH")"
        if [ -z "$MESA_VER" ] && [ -r "$SO_PATH" ]; then
          MESA_VER="$(grep -aoE -m 1 'Mesa [0-9]+\.[0-9]+\.[0-9]+' "$SO_PATH" 2>/dev/null | head -n 1)"
        fi
      elif [ "$LIVE_VK" = "NONE" ]; then
        if grep -qE '/vendor/lib(64)?/hw/vulkan\.|libvulkan_.*\.so' "/proc/$p/maps" 2>/dev/null; then
          LIVE_VK="VENDOR"
        fi
      fi
    done

    if [ -n "$FIRST_ALIVE_PID" ]; then
      echo "STATE=OK"
      echo "SOURCE=PROC"
      echo "PID=$FIRST_ALIVE_PID"
      echo "LIVE_DRIVER=$LIVE_DRIVER"
      echo "LIVE_VK=$LIVE_VK"
      echo "SUBPROC_TURNIP=$SUBPROC_TURNIP"
      echo "MESA_VER=$MESA_VER"
      echo "SYS_GLES_VER=${SYS_GLES_VER:-3.2}"
      echo "SYS_VK_VER=${SYS_VK_VER:-1.1}"
      echo "APP_VK_VER=$APP_VK_VER"
      return 0
    fi
  fi

  # 2. Fallback to dumpsys gpu history only when process is not currently running
  FOUND=0
  CAP=0
  AIU=""
  GLES=""
  VK=""
  VK_API_HEX=""
  TMP_GPU="$CFG_DIR/.gpu.tmp"
  dumpsys gpu </dev/null 2>/dev/null | cat > "$TMP_GPU"
  while IFS= read -r line; do
    line="$(trim_cr "$line")"
    case "$line" in
      "appPackageName = $PKG")
        FOUND=1
        CAP=1
        AIU=""
        GLES=""
        VK=""
        VK_API_HEX=""
        ;;
      "appPackageName = "*)
        CAP=0
        ;;
      "angleInUse = "*)
        [ "$CAP" = "1" ] && AIU="${line#angleInUse = }"
        ;;
      "createdGlesContext = "*)
        [ "$CAP" = "1" ] && GLES="${line#createdGlesContext = }"
        ;;
      "createdVulkanDevice = "*)
        [ "$CAP" = "1" ] && VK="${line#createdVulkanDevice = }"
        ;;
      "vulkanApiVersion = "*)
        [ "$CAP" = "1" ] && VK_API_HEX="${line#vulkanApiVersion = }"
        ;;
    esac
  done < "$TMP_GPU"
  rm -f "$TMP_GPU"

  DEC_HEX="$(decode_vk_ver "$VK_API_HEX")"
  [ -n "$DEC_HEX" ] && APP_VK_VER="$DEC_HEX"

  if [ "$FOUND" = "0" ]; then
    echo "STATE=NOT_RUN"
    echo "SOURCE=HISTORY"
    return 0
  fi
  echo "STATE=OK"
  echo "SOURCE=HISTORY"
  echo "ANGLE_IN_USE=${AIU:-0}"
  echo "CREATED_GLES=${GLES:-0}"
  echo "CREATED_VULKAN=${VK:-0}"
  echo "SYS_GLES_VER=${SYS_GLES_VER:-3.2}"
  echo "APP_VK_VER=$APP_VK_VER"
}

cmd_reset() {
  : > "$RULES_FILE"
  apply_rules
  echo "OK:RESET"
}

case "$1" in
  status) cmd_status ;;
  list_rules) cmd_list_rules ;;
  list_rules_ext) cmd_list_rules_ext ;;
  prune) cmd_prune ;;
  list_apps) cmd_list_apps "$2" ;;
  set) set_rule "$2" "$3" "$4" ;;
  set_global) set_global_mode "$2" ;;
  apply) apply_rules ;;
  boot_sync) boot_sync ;;
  import_existing) import_existing; update_mod_prop ;;
  check_app) cmd_check_app "$2" ;;
  reset) cmd_reset ;;
  *)
    echo "Usage: $0 {status|list_rules|list_rules_ext|prune|list_apps [third|all]|set <pkg> <angle|native|default> [0|1]|set_global <angle|native|keep>|apply|boot_sync|check_app <pkg>|reset}" >&2
    exit 1
    ;;
esac
