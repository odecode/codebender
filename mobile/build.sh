#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
bt=${BT:-"$ANDROID_HOME/build-tools/35.0.0"}
api=${API:-"$ANDROID_HOME/platforms/android-35/android.jar"}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes"
"$bt/aapt" package -f -M AndroidManifest.xml -S res -I "$api" -F "$work/app.apk" -J "$work" --custom-package io.odecode.mobile --generate-dependencies --auto-add-overlay -m
sources=(src/io/odecode/mobile/*.java "$work/io/odecode/mobile/R.java")
if [[ -n ${ECJ:-} ]]; then
    java -jar "$ECJ" -1.8 -proc:none -classpath "$api" -d "$work/classes" "${sources[@]}"
else
    javac --release 8 -classpath "$api" -d "$work/classes" "${sources[@]}"
fi
"$bt/d8" --min-api 26 --lib "$api" --output "$work" "$work"/classes/io/odecode/mobile/*.class
(cd "$work"; zip -q app.apk classes.dex)
"$bt/zipalign" -f 4 "$work/app.apk" "$work/aligned.apk"
key=${KEYSTORE:-"$HOME/.android/codebender-debug.jks"}
export KEY_PASS=${KEY_PASS:-android}
if [[ ! -f $key ]]; then
    mkdir -p "$(dirname "$key")"
    keytool -genkeypair -keystore "$key" -alias androiddebugkey -keyalg RSA -validity 10000 -dname CN=AndroidDebug -storepass:env KEY_PASS
fi
"$bt/apksigner" sign --ks "$key" --ks-pass env:KEY_PASS --out Codebender.apk "$work/aligned.apk"
"$bt/apksigner" verify --verbose Codebender.apk
