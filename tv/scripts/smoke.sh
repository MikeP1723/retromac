#!/bin/bash
# Runs on a CI emulator: installs RetroTV, opens it, and fails unless the Swift core answered.
set -x
out=tv-out; mkdir -p $out
adb install -r tv/app/build/outputs/apk/debug/app-debug.apk
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 20
adb exec-out screencap -p > $out/home.png
adb logcat -d -b all | grep -E "RetroTV|SwiftRuntime|Fatal signal|Abort message" | tail -60 > $out/log.txt
cat $out/log.txt
grep -q 'core {.*"ok":true' $out/log.txt
