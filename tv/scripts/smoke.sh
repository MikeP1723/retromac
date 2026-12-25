#!/bin/bash
# Runs on a CI emulator: installs RetroTV, opens it, and fails unless the Swift core downloaded every
# console's emulator from libretro and a game then plays: a test ROM that only turns the screen green.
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
! grep -q '"installed":false' $out/last.txt && [ "$(grep -o '"installed":true' $out/last.txt | wc -l)" -eq 5 ] || exit 1

# A game appears once it is in the console's folder; the remote's select button starts the first one.
adb push tv/scripts/fixtures/green.nes /sdcard/Android/data/com.petersoft.retrotv/files/Library/nes/Green.nes
adb shell am force-stop com.petersoft.retrotv
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 12
adb exec-out screencap -p > $out/games.png
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 20
adb exec-out screencap -p > $out/play.png
adb logcat -d -b all | grep -E "RetroTV|libretrodroid|Libretro|SwiftRuntime|Fatal signal|Abort message|AndroidRuntime" | tail -80 > $out/play.txt
cat $out/play.txt
pixel=$(python3 tv/scripts/pixel.py $out/play.png); echo "centre pixel: $pixel"
set -- $pixel
grep -q 'RetroTV : playing .*Green.nes' $out/play.txt && [ "$2" -gt 150 ] && [ "$1" -lt 130 ] && [ "$3" -lt 130 ] || exit 1
# Back leaves the game for the list.
adb shell input keyevent KEYCODE_BACK
sleep 4
adb exec-out screencap -p > $out/back.png
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" | tee $out/resumed.txt
grep -q "com.petersoft.retrotv/.MainActivity" $out/resumed.txt
