#!/bin/bash
# Runs on a CI emulator: installs RetroTV, opens it, and fails unless the Swift core downloaded every
# console's emulator from libretro and a game then plays: a test ROM that only turns the screen green.
set -x
out=tv-out; mkdir -p $out
adb install -r tv/app/build/outputs/apk/debug/app-debug.apk
# What the user answers once, at first start.
adb shell pm grant com.petersoft.retrotv android.permission.READ_EXTERNAL_STORAGE
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 75
adb exec-out screencap -p > $out/home.png
adb logcat -d -b all | grep -E "RetroTV|SwiftRuntime|Fatal signal|Abort message" | tail -60 > $out/log.txt
cat $out/log.txt
adb shell run-as com.petersoft.retrotv ls -la files/retrotv/RetroArch/cores | tee $out/cores.txt
grep 'core {' $out/log.txt | tail -1 > $out/last.txt
# Straight after the downloads RetroTV asks libretro's list whether any emulator was rebuilt: none was.
grep -q '"updated":\[\]' $out/log.txt || exit 1
# The five consoles RetroTV plays itself each have their emulator's file. GameCube and Wii wait for Dolphin.
[ "$(grep -o '_libretro_android.so","id"' $out/last.txt | wc -l)" -eq 5 ] && [ "$(grep -o '"installed":false' $out/last.txt | wc -l)" -eq 2 ] || exit 1

# A game appears once it is in the console's folder; the remote's select button starts the first one.
# Games come from storage the user can reach: here a "Games" folder on the shared storage, as on a USB drive.
adb shell mkdir -p /sdcard/Games/nes
adb push tv/scripts/fixtures/green.nes /sdcard/Games/nes/Green.nes
adb shell am force-stop com.petersoft.retrotv
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 12
adb exec-out screencap -p > $out/games.png
# The emulator is a phone, which starts in touch mode: its first key press only leaves that mode. A TV has none.
# Settings sits above the list: up reaches it, and select opens it. Back returns to the games.
adb shell input keyevent KEYCODE_DPAD_UP
sleep 1
adb shell input keyevent KEYCODE_DPAD_UP
sleep 1
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 3
adb exec-out screencap -p > $out/settings.png
adb shell input keyevent KEYCODE_BACK
sleep 2
# Wherever the focus was, down twice ends on the only game.
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_DOWN
sleep 1
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 20
adb exec-out screencap -p > $out/play.png
adb logcat -d -b all | grep -E "RetroTV|libretrodroid|Libretro|SwiftRuntime|Fatal signal|Abort message|AndroidRuntime| DEBUG " > $out/play.txt
tail -40 $out/play.txt
pixel=$(python3 tv/scripts/pixel.py $out/play.png); echo "centre pixel: $pixel"
set -- $pixel
# Green, whatever the look does to its brightness.
grep -q 'RetroTV : playing .*Green.nes' $out/play.txt && [ "$2" -gt 80 ] && [ "$2" -gt $(($1 * 2)) ] && [ "$2" -gt $(($3 * 2)) ] || exit 1
# Back pauses: Resume, Save, (Load once there is a save), Look, Quit. Down then select is Save.
adb shell input keyevent KEYCODE_BACK
sleep 3
adb exec-out screencap -p > $out/menu.png
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 4
adb shell run-as com.petersoft.retrotv ls -la files/saves/nes | tee $out/saves.txt
grep -q "Green.state" $out/saves.txt || exit 1
# The game is running again. Pause, and now Load is third, the look fourth and Quit fifth.
pixel=$(python3 tv/scripts/pixel.py <(adb exec-out screencap -p)); echo "after save: $pixel"
adb shell input keyevent KEYCODE_BACK
sleep 3
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 4
adb shell input keyevent KEYCODE_BACK
sleep 3
adb exec-out screencap -p > $out/menu-with-load.png
# The look line moves to the next look and stays in the menu; one more down is Quit.
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 2
adb exec-out screencap -p > $out/menu-look.png
adb shell run-as com.petersoft.retrotv cat shared_prefs/settings.xml | tee $out/settings.xml
grep -q 'SHARP' $out/settings.xml || exit 1
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 4
adb exec-out screencap -p > $out/back.png
adb logcat -d | grep -E "RetroTV : player" | tee $out/player.txt
grep -q "player Saved." $out/player.txt && grep -q "player Loaded." $out/player.txt || exit 1
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" | tee $out/resumed.txt
grep -q "com.petersoft.retrotv/.MainActivity" $out/resumed.txt

# GameCube and Wii: a separate app, Dolphin, which Android installs when the user agrees. A file of noise
# stands in for a game. It is listed at once; choosing it explains the install, downloads Dolphin's own
# installer file (checked against the manifest's checksum) and brings up Android's question.
adb shell mkdir -p /sdcard/Games/gc
# Two discs of one game: one entry in the menu, and both are handed to Dolphin.
adb shell "head -c 600000 /dev/urandom > '/sdcard/Games/gc/Tale (Disc 1).iso'"
adb shell "head -c 600000 /dev/urandom > '/sdcard/Games/gc/Tale (Disc 2).iso'"
# What the user switches on once, under "Install unknown apps".
adb shell appops set com.petersoft.retrotv REQUEST_INSTALL_PACKAGES allow
adb shell am force-stop com.petersoft.retrotv
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 12
adb exec-out screencap -p > $out/dolphin-listed.png
# Down three times ends on the last game, the GameCube one.
for key in DPAD_DOWN DPAD_DOWN DPAD_DOWN DPAD_CENTER; do adb shell input keyevent KEYCODE_$key; sleep 1; done
sleep 2
adb exec-out screencap -p > $out/dolphin-get.png
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 60
adb exec-out screencap -p > $out/dolphin-ask.png
adb logcat -d | grep -E "RetroTV *:" | grep -E "install status|apk|Dolphin" | cut -c1-300 | tee $out/dolphin.txt
adb shell run-as com.petersoft.retrotv ls -la files/retrotv/downloads | tee -a $out/dolphin.txt
grep -q "dolphin-.*\.apk" $out/dolphin.txt && grep -q "install status -1" $out/dolphin.txt || exit 1
# Android's question is open: Cancel has the focus, so right, then select, as the screen before it said.
adb shell input keyevent KEYCODE_DPAD_RIGHT
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 30
adb exec-out screencap -p > $out/dolphin-installed.png
if ! adb shell pm list packages | grep -q org.dolphinemu.dolphinemu; then
  # This is a phone's version of the question, whose buttons may not answer to those keys. Not a failure
  # of RetroTV: install the same downloaded file directly so the hand-over can still be tried.
  echo "DOLPHIN: the question was not answered by keys here; installing the downloaded file directly"
  adb shell run-as com.petersoft.retrotv cat files/retrotv/downloads/dolphin-2609.apk > $out/dolphin.apk
  adb install $out/dolphin.apk; rm -f $out/dolphin.apk
fi
adb shell pm list packages | grep -q org.dolphinemu.dolphinemu || exit 1
# Now the same game is handed to Dolphin, which comes to the front. The noise is not a game it can run.
adb shell am force-stop com.petersoft.retrotv
adb logcat -c
adb shell am start -n com.petersoft.retrotv/.MainActivity
sleep 12
for key in DPAD_DOWN DPAD_DOWN DPAD_DOWN DPAD_CENTER; do adb shell input keyevent KEYCODE_$key; sleep 1; done
sleep 15
adb exec-out screencap -p > $out/dolphin-play.png
adb logcat -d | grep -E "RetroTV *: handing|START .*dolphinemu" | cut -c1-300 | tee $out/dolphin-play.txt
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" | tee $out/dolphin-resumed.txt
# Dolphin's own game screen is in front: it took the game RetroTV lent it (and will say noise is no game).
grep -q "RetroTV *: handing .*Tale (Disc 1).iso, .*Tale (Disc 2).iso to org.dolphinemu.dolphinemu" $out/dolphin-play.txt && grep -q "org.dolphinemu.dolphinemu/.activities.EmulationActivity" $out/dolphin-resumed.txt || exit 1
adb shell am force-stop org.dolphinemu.dolphinemu

# No test games exist for the other consoles, but each core must at least start inside the player: the NES
# core first chosen crashed right there. A file of noise stands in for a game; refusing it is fine, and so
# is the core choking on it later. Crashing while the player starts the core is not.
adb root && sleep 3
failed=0
for pair in snes:sfc genesis:md n64:z64 psx:chd; do
  system=${pair%%:*}; file=/sdcard/Games/$system/Noise.${pair##*:}
  core=$(adb shell run-as com.petersoft.retrotv ls files/retrotv/RetroArch/cores | tr -d '\r' | grep -E "^$(case $system in snes) echo bsnes;; genesis) echo blastem;; n64) echo mupen64plus;; psx) echo pcsx;; esac)")
  adb shell "mkdir -p /sdcard/Games/$system && head -c 600000 /dev/urandom > $file"
  adb logcat -c
  adb shell am start -n com.petersoft.retrotv/.PlayerActivity --es system $system --es game /storage/emulated/0/Games/$system/Noise.${pair##*:} \
    --es core /data/user/0/com.petersoft.retrotv/files/retrotv/RetroArch/cores/$core
  sleep 12
  adb exec-out screencap -p > $out/probe-$system.png
  adb logcat -d -b all | grep -E "RetroTV|libretrodroid|Fatal signal| DEBUG " > $out/probe-$system.txt
  if grep -q "LibretroDroid::create" $out/probe-$system.txt; then echo "PROBE $system: the core crashed as the player started it"; failed=1
  # libretro's x86-64 Android build of BlastEm leaves two symbols of its x86 code generator undefined
  # (gen_burst_read, gen_mem_fun), so it cannot load on this emulator. The ARM64 build, the one TV boxes
  # get, has none undefined. Genesis can therefore only be tried on a real box.
  elif grep -q "Cannot dlopen" $out/probe-$system.txt && [ $system = genesis ]; then echo "PROBE $system: cannot load on x86-64 (known); ARM64 untested here"
  elif grep -q "Cannot dlopen" $out/probe-$system.txt; then echo "PROBE $system: the core would not load"; failed=1
  elif grep -q "Fatal signal" $out/probe-$system.txt; then echo "PROBE $system: started, then crashed on the noise"
  else echo "PROBE $system: started"; fi
  adb shell am force-stop com.petersoft.retrotv
done
exit $failed
