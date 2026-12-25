#!/bin/bash
# SPIKE: runs on an Android 11 emulator. Never fails the job; everything it learns goes to spike-out/.
set -x
out=spike-out; mkdir -p $out
app=com.petersoft.retrotvspike
shot() { adb exec-out screencap -p > "$out/$1.png"; }
adb install -r tv-spike/app/build/outputs/apk/debug/app-debug.apk
adb shell 'which unzip tar; getprop ro.build.version.release; getprop ro.product.cpu.abilist' > $out/device.txt 2>&1

echo "== 1. the core as a plain program" | tee -a $out/program.txt
if [ -f swift-out/program/retropc-core ]; then
  adb shell mkdir -p /data/local/tmp/core/home
  adb push swift-out/program/. /data/local/tmp/core/ >/dev/null
  adb shell chmod 755 /data/local/tmp/core/retropc-core
  adb shell 'cd /data/local/tmp/core && ls -la && (echo "{\"id\":1,\"method\":\"state\"}"; sleep 3) | HOME=/data/local/tmp/core/home ./retropc-core --home /data/local/tmp/core/home' >> $out/program.txt 2>&1
fi

echo "== 2. the core inside an app"
adb logcat -c
adb shell am start -n $app/.MainActivity --es mode swift
sleep 25
adb logcat -d -s SPIKE:V AndroidRuntime:E > $out/swift.txt
adb logcat -d -b all | grep -E "SPIKE|DEBUG|libc  |linker|F/|Fatal|SwiftRuntime|swift" | tail -150 > $out/swift-crash.txt
adb shell "run-as $app ls -la lib . files cache" > $out/swift-files.txt 2>&1
unzip -l tv-spike/app/build/outputs/apk/debug/app-debug.apk | grep -E 'lib/|bundle' > $out/apk-libs.txt
shot swift

echo "== 3. a game with a core downloaded at runtime"
adb logcat -c
adb shell am start -n $app/.MainActivity --es mode play
sleep 40
shot play
adb logcat -d > $out/play-full.txt
grep -E "SPIKE|libretrodroid|Libretro|AndroidRuntime|FATAL|dlopen" $out/play-full.txt | tail -80 > $out/play.txt

echo "== 4. can RetroArch be given a core by another app?"
adb install -r RetroArch.apk > $out/retroarch.txt 2>&1
ra=$(adb shell pm list packages | tr -d '\r' | grep -i retroarch | head -1 | sed 's/package://')
echo "package: $ra" >> $out/retroarch.txt
core=fceumm_libretro_android.so
adb shell "run-as $app cat files/cores/$core" > /tmp/$core
adb push /tmp/$core /sdcard/Download/$core
adb push tv-spike/app/src/main/assets/green.nes /sdcard/Download/green.nes
adb shell pm grant $ra android.permission.READ_EXTERNAL_STORAGE
adb shell pm grant $ra android.permission.WRITE_EXTERNAL_STORAGE
adb shell appops set $ra MANAGE_EXTERNAL_STORAGE allow
n=0
for path in /sdcard/Download/$core /data/data/$app/files/cores/$core /data/data/$ra/cores/$core; do
  n=$((n+1))
  adb shell am force-stop $ra
  adb logcat -c
  adb shell am start -n $ra/com.retroarch.browser.retroactivity.RetroActivityFuture \
    -e ROM /sdcard/Download/green.nes -e LIBRETRO $path \
    -e CONFIGFILE /storage/emulated/0/Android/data/$ra/files/retroarch.cfg >> $out/retroarch.txt 2>&1
  sleep 25
  shot retroarch-$n
  echo "=== LIBRETRO=$path" >> $out/retroarch.txt
  adb logcat -d | grep -iE "retroarch|dlopen|libretro" | tail -60 >> $out/retroarch.txt
done
adb shell "run-as $ra ls -la /data/data/$ra /data/data/$ra/cores" >> $out/retroarch.txt 2>&1
exit 0
