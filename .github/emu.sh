#!/bin/bash
# usage: emu.sh <apk> <package>
set -x
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules
sudo udevadm control --reload-rules; sudo udevadm trigger --name-match=kvm
export ANDROID_AVD_HOME=$HOME/.android/avd; mkdir -p $ANDROID_AVD_HOME
T=$ANDROID_HOME/cmdline-tools/latest/bin; I="system-images;android-34;default;x86_64"
$T/sdkmanager --install emulator platform-tools "$I" > /dev/null
echo no | $T/avdmanager create avd -n t -k "$I" -d pixel_6
export PATH=$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH
(emulator -avd t -no-window -no-audio -no-snapshot -no-boot-anim -gpu swiftshader_indirect -memory 3072 > /tmp/emu.log 2>&1 &)
timeout 300 adb wait-for-device shell 'while [ -z "$(getprop sys.boot_completed)" ]; do sleep 2; done' || { tail -50 /tmp/emu.log; exit 1; }
sleep 15; adb root; sleep 5
adb install "$1" || exit 1
mkdir -p out; start(){ adb shell monkey -p $2 -c android.intent.category.LAUNCHER 1; }
open(){ adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1; }
PKG=$2
open; sleep 60; A=$(adb shell pidof "$PKG"); adb exec-out screencap -p > out/1-open.png
adb shell input keyevent HOME; sleep 5; open; sleep 15; adb exec-out screencap -p > out/2-back.png
adb logcat -d -s AndroidRuntime:E flutter:* > out/log.txt; tail -40 out/log.txt
[ -n "$A" ] && [ "$A" = "$(adb shell pidof "$PKG")" ] || { echo "APP STOPPED"; exit 1; }
