#!/bin/sh
# Installs NEW_APK fresh on an emulator, opens ORBTR and fails if it crashes or quits.
# Logs land in smoke-logs/.
set -u
PKG=com.nfccontrol.nfcc_mobile
mkdir -p smoke-logs
fail=0

launch() {
  name=$1
  adb logcat -c
  adb shell am start -W -n $PKG/.MainActivity >"smoke-logs/$name-start.txt" 2>&1
  sleep 25
  adb shell pidof $PKG >"smoke-logs/$name-pid.txt" 2>&1
  adb logcat -d >"smoke-logs/$name-logcat.txt"
  adb logcat -b crash -d >"smoke-logs/$name-crash.txt"
  adb shell dumpsys activity exit-info $PKG 2>/dev/null | head -80 >"smoke-logs/$name-exit-info.txt"
  if [ ! -s "smoke-logs/$name-pid.txt" ] || grep -q "FATAL EXCEPTION\|$PKG.*SIG" "smoke-logs/$name-crash.txt"; then
    echo "::error::ORBTR crashed or quit on open ($name)"
    sed -n '1,120p' "smoke-logs/$name-crash.txt"
    grep -n "AndroidRuntime\|FATAL\|flutter\|ORBTR\|NFCC\|E/" "smoke-logs/$name-logcat.txt" | grep -i "$PKG\|AndroidRuntime\|FATAL\|flutter" | head -80
    fail=1
  else
    echo "$name: still running after 25 s"
  fi
}

adb uninstall $PKG >/dev/null 2>&1
adb install "$NEW_APK" && launch fresh || { echo "::error::install failed"; fail=1; }

exit $fail
