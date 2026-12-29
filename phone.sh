#!/bin/bash
# Phones with Android V (15, 11, 26 for Android 8, or "new" for the newest there is) on GitHub's Linux computers.
#   phone.sh V make      a phone that has been switched on, has done its own first work and says nothing on its screen: kept asleep in ~/phone (the workflow stores that)
#   phone.sh V DIR       wakes it up and runs DIR/look.sh with it (adb is set up for it there). DIR/look.log: what that said. DIR/phone.txt: "ready after N s", then
#                        "look: EXIT"; without the second line the phone was the trouble, not the app
set -euo pipefail
V=$1; what=$2; SDK=${ANDROID_HOME:?}; t0=$SECONDS; say() { echo "$((SECONDS - t0)) s: $*"; }
# The newest finished Android there is an image of (a beta has "-beta" in its name).
newest() { "$SDK/cmdline-tools/latest/bin/sdkmanager" --list 2>/dev/null | grep -oE 'system-images[;/]android-[0-9]+(\.[0-9]+)?[;/]google_apis[;/]x86_64' | tr / ';' | sort -V | tail -n 1; }
case $V in
	15) IMG='system-images;android-35;google_apis;x86_64' ANIM=1 ;;
	11) IMG='system-images;android-30;aosp_atd;x86_64' ANIM=0 ;; # (Its lean image has no keyboard on the screen.)
	26) IMG='system-images;android-26;google_apis;x86_64' ANIM=1 ;; # (Android 8, the oldest the app promises.)
	# (The newest Android fills the 6 GB a phone is given by itself, to the last byte: nothing could be installed, 29 December 2026.)
	new) IMG=$(newest); ANIM=1; DATA=12G; [ -n "$IMG" ] || { echo "no newest Android image found"; exit 2; } ;;
	*) echo "Android 15, 11, 26 or new"; exit 64 ;;
esac
[ "$what" = make ] || { DIR=$(realpath "$what"); : > "$DIR/phone.txt"; }
DATA=${DATA:-}
# Everything of the phone lies in one folder, its keys for adb too.
P=$HOME/phone; mkdir -p "$P/.android/avd"; LOG=$P/emulator.log
export HOME=$P ANDROID_USER_HOME=$P/.android ANDROID_AVD_HOME=$P/.android/avd ANDROID_EMULATOR_HOME=$P/.android ANDROID_SERIAL=emulator-5554
# (The tools on GitHub's computers, version 12, write no Android version for one with a point in its name, "37.2": the phone's screen system then crashes
# every few seconds and nothing can be installed, 29 December 2026. Version 22 writes it.)
TOOLS=$SDK/cmdline-tools/latest/bin
if [ "$V" = new ]; then
	[ -x "$SDK/cmdline-tools/22.0/bin/avdmanager" ] || (set +o pipefail; yes | "$TOOLS/sdkmanager" --install 'cmdline-tools;22.0' > "$P/tools.log" 2>&1) || { tail -n 3 "$P/tools.log"; exit 2; }
	TOOLS=$SDK/cmdline-tools/22.0/bin
fi
export PATH="$SDK/emulator:$SDK/platform-tools:$TOOLS:$PATH"
if [ ! -d "$SDK/emulator" ] || [ ! -d "$SDK/$(tr ';' '/' <<< "$IMG")" ]; then
	echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm.rules > /dev/null
	sudo udevadm control --reload-rules; sudo udevadm trigger --name-match=kvm; sudo udevadm settle; test -w /dev/kvm || sudo chmod 666 /dev/kvm
	for again in 1 2 3; do
		(set +o pipefail; yes | sdkmanager --install emulator platform-tools "$IMG" > "$P/sdk.log" 2>&1) && break
		tail -n 3 "$P/sdk.log"; [ $again -lt 3 ] || exit 2; sleep 10
	done
	say "Android $V is here"
fi
phone=""
start() { emulator -avd tx -port 5554 -no-window -no-audio -no-boot-anim -no-metrics -gpu swiftshader_indirect -memory 3000 -cores 4 -camera-back none -camera-front none "$@" >> "$LOG" 2>&1 & phone=$!; }
booted() {
	local n; for n in $(seq 1 240); do
		kill -0 $phone 2>/dev/null || { tail -n 12 "$LOG"; echo "the phone went off"; exit 2; }
		[ "$(timeout 5 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && return 0; sleep 1
	done; tail -n 12 "$LOG"; echo "the phone did not start"; exit 2
}
stop() { timeout 10 adb emu kill > /dev/null 2>&1 || true; for _ in $(seq 1 30); do kill -0 "$phone" 2>/dev/null || return 0; sleep 1; done; kill -9 "$phone" 2>/dev/null || true; }
# (By a page, not by ping: that does not get out of these computers.)
online() { local n; for n in $(seq 1 "$1"); do adb shell 'printf "HEAD / HTTP/1.0\r\nHost: dl-cdn.alpinelinux.org\r\n\r\n" | nc -w 5 dl-cdn.alpinelinux.org 80' 2>/dev/null | grep -q '^HTTP/' && return 0; sleep 2; done; return 1; }
quiet() { local q=0 l=9 n; for n in $(seq 1 "$1"); do l=$(adb shell cat /proc/loadavg | cut -d. -f1 | tr -d '\r'); if [ "${l:-9}" -lt "$2" ]; then q=$((q + 1)); else q=0; fi; [ $q -ge 3 ] && break; sleep 3; done; echo "load $l"; }
# Android's own "... isn't responding" from its busy start lies over everything and takes every tap: 20 tests failed by that alone (26 December 2026). It goes with its program.
boxes() { local n p; for n in 1 2 3 4 5 6; do p=$(adb shell dumpsys window windows | tr -d '\r' | sed -n 's/.*Application Not Responding: \([A-Za-z0-9_.]*\).*/\1/p' | sort -u); [ -n "$p" ] || return 0; for p in $p; do adb shell am force-stop "$p"; done; sleep 3; done; echo "a box stays on the screen"; return 1; }
make() {
	rm -rf "$P/.android/avd/tx.avd" "$P/.android/avd/tx.ini"
	avdmanager create avd -n tx -k "$IMG" -d pixel_5 <<< no > "$LOG" 2>&1 || { tail -n 5 "$LOG"; exit 2; }
	! grep -qx 'target=android-0' "$ANDROID_AVD_HOME/tx.ini" || { echo "the tools wrote no Android version for this phone"; exit 2; }
	sed -i -e 's/^hw.lcd.width=.*/hw.lcd.width=720/' -e 's/^hw.lcd.height=.*/hw.lcd.height=1280/' -e 's/^hw.lcd.density=.*/hw.lcd.density=280/' "$ANDROID_AVD_HOME/tx.avd/config.ini"
	[ -z "$DATA" ] || { sed -i '/^disk\.dataPartition\.size *=/d' "$ANDROID_AVD_HOME/tx.avd/config.ini"; echo "disk.dataPartition.size=$DATA" >> "$ANDROID_AVD_HOME/tx.avd/config.ini"; }
	start -no-snapshot; booted; say "it is on"
	say "room left, on this computer $(df -h --output=avail "$P" | tail -n 1 | tr -d ' '), on the phone: $(adb shell df -h /data | tail -n 1 | tr -d '\r' | awk '{print $4" of "$2}')"
	adb shell settings put global hide_error_dialogs 1; adb shell input keyevent 82
	for m in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $m $ANIM; done
	adb logcat -G 16M; online 40 || { echo "NO INTERNET: this phone is not kept"; exit 2; }
	quiet 80 2; boxes || exit 2; adb shell am kill-all; adb shell input keyevent 3; sleep 4; quiet 20 2; boxes || exit 2
}
adb start-server > /dev/null 2>&1
# (Also made anew when the image is another: a newer "new" than the one that was kept.)
if [ ! -s "$P/ready" ] || [ "$(cat "$P/image" 2>/dev/null || echo "$IMG")" != "$IMG" ]; then
	make; adb emu avd snapshot save ready | tr -d '\r'; stop; sleep 1; date -u +%FT%TZ > "$P/ready"; echo "$IMG" > "$P/image"; say "a phone is ready, asleep ($(du -sh "$P" | cut -f1))"
fi
[ "$what" != make ] || exit 0
start -snapshot ready -no-snapshot-save; booted; online 15 || { echo "NO INTERNET on this phone: nothing was tested"; exit 2; }; boxes || exit 2
adb shell cat /proc/uptime | cut -d' ' -f1 | sed 's/^/its own clock says it is on for (s): /'
say "ready"; echo "ready after $((SECONDS - t0)) s" >> "$DIR/phone.txt"
cd "$DIR"; rc=0; timeout 2700 bash ./look.sh > look.log 2>&1 || rc=$?
echo "look: $rc" >> phone.txt; tail -n 4 look.log; say "looked at, exit $rc"; stop
exit $rc
