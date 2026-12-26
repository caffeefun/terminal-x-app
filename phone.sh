#!/bin/bash
# A phone with Android V (15 or 11) on one of GitHub's Linux computers; when it is ready, DIR/look.sh runs with it (adb is set up for it there).   phone.sh V DIR
# Leaves DIR/phone.txt: "ready after N s", then "look: EXIT". Without the second line the phone, not the app, was the trouble.
set -euo pipefail
V=$1; DIR=$(realpath "$2"); SDK=${ANDROID_HOME:?}; HOMES=$HOME/phone; LOG=$HOMES/emulator.log; t0=$SECONDS; mkdir -p "$HOMES"; cd "$DIR"; : > phone.txt
case $V in
	15) IMG='system-images;android-35;google_apis;x86_64' ANIM=1 ;;
	11) IMG='system-images;android-30;aosp_atd;x86_64' ANIM=0 ;; # (Its lean image has no keyboard on the screen.)
	*) echo "Android 15 or 11"; exit 64 ;;
esac
export PATH="$SDK/emulator:$SDK/platform-tools:$SDK/cmdline-tools/latest/bin:$PATH" ANDROID_AVD_HOME=$HOMES/avd ANDROID_SERIAL=emulator-5554; mkdir -p "$ANDROID_AVD_HOME"
say() { echo "$((SECONDS - t0)) s: $*"; }
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm.rules > /dev/null
sudo udevadm control --reload-rules; sudo udevadm trigger --name-match=kvm; sudo udevadm settle; test -w /dev/kvm || sudo chmod 666 /dev/kvm
for again in 1 2 3; do
	(set +o pipefail; yes | sdkmanager --install emulator platform-tools "$IMG" > "$HOMES/sdk.log" 2>&1) && break
	tail -n 3 "$HOMES/sdk.log"; [ $again -lt 3 ] || exit 2; sleep 10
done
say "Android $V is here"
avdmanager create avd -n tx -k "$IMG" -d pixel_5 <<< no > "$LOG" 2>&1 || { tail -n 5 "$LOG"; exit 2; }
sed -i -e 's/^hw.lcd.width=.*/hw.lcd.width=720/' -e 's/^hw.lcd.height=.*/hw.lcd.height=1280/' -e 's/^hw.lcd.density=.*/hw.lcd.density=280/' "$ANDROID_AVD_HOME/tx.avd/config.ini"
adb start-server > /dev/null 2>&1
emulator -avd tx -port 5554 -no-window -no-audio -no-boot-anim -no-metrics -no-snapshot -gpu swiftshader_indirect -memory 3000 -cores 4 -camera-back none -camera-front none >> "$LOG" 2>&1 & phone=$!
for n in $(seq 1 240); do
	kill -0 $phone 2>/dev/null || { tail -n 12 "$LOG"; echo "the phone went off"; exit 2; }
	[ "$(timeout 5 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
	[ "$n" -lt 240 ] || { tail -n 12 "$LOG"; echo "the phone did not start"; exit 2; }; sleep 1
done
say "it is on"
adb shell input keyevent 82
for m in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $m $ANIM; done
# Off: a slow phone's own boxes ("Pixel Launcher isn't responding") take the focus from every test after them.
adb shell settings put global hide_error_dialogs 1; adb logcat -G 16M
online() { adb shell 'printf "HEAD / HTTP/1.0\r\nHost: dl-cdn.alpinelinux.org\r\n\r\n" | nc -w 5 dl-cdn.alpinelinux.org 80' 2>/dev/null | grep -q '^HTTP/'; }
for n in $(seq 1 40); do online && break; [ "$n" -lt 40 ] || { echo "NO INTERNET on this phone: nothing was tested"; exit 2; }; sleep 2; done
# Until its own first work is done.
q=0; for n in $(seq 1 50); do l=$(adb shell cat /proc/loadavg | cut -d. -f1 | tr -d '\r'); if [ "${l:-9}" -lt 3 ]; then q=$((q + 1)); else q=0; fi; [ $q -ge 2 ] && break; sleep 3; done
say "ready (load ${l:-?})"; echo "ready after $((SECONDS - t0)) s" >> phone.txt
rc=0; timeout 2700 bash ./look.sh > look.log 2>&1 || rc=$?
echo "look: $rc" >> phone.txt; tail -n 4 look.log; say "looked at, exit $rc"
timeout 10 adb emu kill > /dev/null 2>&1 || true
exit $rc
