#!/system/bin/sh
PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:$PATH"
MODDIR="${0%/*}"

CUR_EGL="$(getprop persist.graphics.egl)"
if [ "$CUR_EGL" = "angle" ]; then
  sh "$MODDIR/bin/angle_ctl.sh" set_global native
  echo "已切换为【全局默认原生 + 白名单模式】"
  echo "（提示：SurfaceFlinger 需重启后生效，新启动的 App 立即生效）"
else
  sh "$MODDIR/bin/angle_ctl.sh" set_global angle
  echo "已切换为【全局默认 ANGLE + 黑名单模式】"
  echo "（提示：已设为 native 的应用不受影响）"
fi

echo ""
echo "当前逐应用规则："
sh "$MODDIR/bin/angle_ctl.sh" list_rules
echo ""
echo "提示：点击模块【打开 / WebUI】可图形化单独开关每个应用。"
