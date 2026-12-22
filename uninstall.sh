#!/system/bin/sh
# Remove companion module config directory on uninstall.
# Existing Android Settings.Global entries are left untouched unless reset in WebUI first.
rm -rf /data/adb/angle_app_switch
