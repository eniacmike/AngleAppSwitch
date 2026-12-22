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

valid_pkg() {
  case "$1" in
    ""|*[!A-Za-z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}

trim_cr() {
  printf '%s' "$1" | tr -d '\r'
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

update_mod_prop() {
  [ -f "$MOD_PROP" ] || return 0
  ensure_rules_file
  EGL_NOW="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
  ANGLE_CNT=0
  NATIVE_CNT=0
  while IFS='=' read -r p v; do
    [ -z "$p" ] && continue
    case "$p" in \#*) continue ;; esac
    [ "$v" = "angle" ] && ANGLE_CNT=$((ANGLE_CNT + 1))
    [ "$v" = "native" ] && NATIVE_CNT=$((NATIVE_CNT + 1))
  done < "$RULES_FILE"

  if [ "$EGL_NOW" = "angle" ]; then
    TAG="[✅ 全局ANGLE | 强制原生:${NATIVE_CNT} 强制ANGLE:${ANGLE_CNT}]"
  else
    TAG="[✅ 全局原生 | 强制ANGLE:${ANGLE_CNT} 强制原生:${NATIVE_CNT}]"
  fi

  TMP_PROP="$CFG_DIR/.module.prop.tmp"
  while IFS= read -r line; do
    case "$line" in
      description=*)
        printf 'description=%s 通过 KSU WebUI 逐应用单独切换 ANGLE / 原生 OpenGL ES 驱动，免重启即时生效，兼容系统内置 ANGLE 库或第三方 ANGLE 库模块。\n' "$TAG"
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
    am force-stop "$PKG" </dev/null >/dev/null 2>&1
  fi
  echo "OK:$PKG=$MODE"
}

set_global_mode() {
  POLICY="$1"
  case "$POLICY" in
    angle)
      echo "angle" > "$GLOBAL_FILE"
      setprop persist.graphics.egl angle
      ;;
    native)
      echo "native" > "$GLOBAL_FILE"
      if command -v resetprop >/dev/null 2>&1; then
        resetprop -pd persist.graphics.egl >/dev/null 2>&1
      else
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
  if [ -f "$GLOBAL_FILE" ]; then
    POLICY="$(cat "$GLOBAL_FILE" 2>/dev/null | tr -d '\r\n')"
    if [ "$POLICY" = "native" ]; then
      if command -v resetprop >/dev/null 2>&1; then
        resetprop -pd persist.graphics.egl >/dev/null 2>&1
      else
        setprop persist.graphics.egl ""
      fi
      sync_ext_angle_mod
    elif [ "$POLICY" = "angle" ]; then
      setprop persist.graphics.egl angle
      sync_ext_angle_mod
    fi
  fi
  apply_rules
}

cmd_status() {
  ensure_rules_file
  EGL_NOW="$(getprop persist.graphics.egl 2>/dev/null | tr -d '\r\n')"
  [ "$EGL_NOW" = "angle" ] || EGL_NOW="native"

  POLICY="keep"
  [ -f "$GLOBAL_FILE" ] && POLICY="$(cat "$GLOBAL_FILE" 2>/dev/null | tr -d '\r\n')"
  [ -z "$POLICY" ] && POLICY="keep"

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
  printf 'MAIN_MOD=%s\n' "$MAIN_MOD"
  printf 'MAIN_VER=%s\n' "$MAIN_VER"
  printf 'SYS_ANGLE_SO=%s\n' "$SYS_SO"
  printf 'ACTIVE_GLES=%s\n' "$ACTIVE_GLES"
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
  FOUND=0
  CAP=0
  AIU=""
  GLES=""
  VK=""
  TMP_GPU="$CFG_DIR/.gpu.tmp"
  # Pipe through cat so dumpsys receives a pipe FD instead of an adb_data_file FD (blocked by SELinux)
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
    esac
  done < "$TMP_GPU"
  rm -f "$TMP_GPU"

  if [ "$FOUND" = "0" ]; then
    echo "STATE=NOT_RUN"
    return 0
  fi
  echo "STATE=OK"
  echo "ANGLE_IN_USE=${AIU:-0}"
  echo "CREATED_GLES=${GLES:-0}"
  echo "CREATED_VULKAN=${VK:-0}"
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
