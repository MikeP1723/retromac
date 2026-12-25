#!/bin/bash
# Runs on a CI emulator: installs RetroTV, opens it, and fails unless the Swift core downloaded every
# console's emulator from libretro.
set -x
out=tv-out; mkdir -p $out
adb install -r tv/app/build/outputs/apk/debug/app-debug.apk
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 75
adb exec-out screencap -p > $out/home.png
adb logcat -d -b all | grep -E "RetroTV|SwiftRuntime|Fatal signal|Abort message" | tail -60 > $out/log.txt
cat $out/log.txt
adb shell run-as com.petersoft.retrotv ls -la files/retrotv/RetroArch/cores | tee $out/cores.txt
grep 'core {' $out/log.txt | tail -1 > $out/last.txt
! grep -q '"installed":false' $out/last.txt && [ "$(grep -o '"installed":true' $out/last.txt | wc -l)" -eq 5 ]
