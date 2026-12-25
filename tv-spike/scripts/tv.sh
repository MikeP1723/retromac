#!/bin/bash
# SPIKE: runs on an Android TV 11 emulator. Records what the user sees and must press to install an app.
set -x
out=spike-out; mkdir -p $out
app=com.petersoft.retrotvspike
shot() { adb exec-out screencap -p > "$out/$1.png"; adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > "$out/$1.xml"; }
adb install -r tv-spike/app/build/outputs/apk/debug/app-debug.apk
mkdir -p /tmp/serve && cp tv-spike/dummy/build/outputs/apk/debug/dummy-debug.apk /tmp/serve/dummy.apk
(cd /tmp/serve && python3 -m http.server 8000 >/dev/null 2>&1 &)
adb reverse tcp:8000 tcp:8000
adb shell 'getprop ro.build.version.release; getprop ro.product.cpu.abilist; getprop ro.build.characteristics' > $out/device.txt

# On the TV's home row?
adb shell cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER | grep -i retrotv > $out/launcher.txt

adb logcat -c
adb shell am start -n $app/.MainActivity --es mode install
sleep 8
shot 1-first-ask
# What a user would do: allow RetroTV to install apps. Then ask again.
adb shell appops set $app REQUEST_INSTALL_PACKAGES allow
adb shell input keyevent KEYCODE_BACK
sleep 2
adb shell am start -n $app/.MainActivity --es mode install
sleep 12
shot 2-confirm
# The dialog's focused button, then select.
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 10
shot 3-after-select
adb shell pm list packages | grep dummy > $out/installed-after-select.txt
adb shell input keyevent KEYCODE_DPAD_RIGHT
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 8
shot 4-after-right-select
adb shell pm list packages | grep dummy > $out/installed-after-right-select.txt
adb logcat -d -s SPIKE:V AndroidRuntime:E PackageInstaller:V > $out/install-log.txt
exit 0
