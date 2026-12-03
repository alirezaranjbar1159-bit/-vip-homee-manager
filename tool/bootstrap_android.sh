#!/usr/bin/env bash
# Generates the Android platform project (not stored in the repo) and applies the
# few required patches. Linux / macOS-with-GNU-sed / WSL / Git Bash / GitHub Actions.
set -euo pipefail
cd "$(dirname "$0")/../app"

if [ ! -d android ]; then
  cp pubspec.yaml /tmp/vipb_pubspec.yaml
  flutter create --platforms=android --org com.viphomee --project-name vip_homee_manager .
  cp /tmp/vipb_pubspec.yaml pubspec.yaml      # keep OUR pubspec
  rm -f test/widget_test.dart                  # generated sample test does not match this app
fi

M=android/app/src/main/AndroidManifest.xml

# Release builds need INTERNET (flutter create only adds it to debug/profile manifests).
grep -q 'android.permission.INTERNET' "$M" || \
  sed -i '0,/<application/s//<uses-permission android:name="android.permission.INTERNET"\/>\n    <application/' "$M"

# App name on the launcher.
sed -i 's/android:label="[^"]*"/android:label="VIP HOMEE Manager"/' "$M"

# Encrypted secure storage must not be restored from backups.
grep -q 'android:allowBackup' "$M" || \
  sed -i '0,/<application/s//<application android:allowBackup="false"/' "$M"

echo "Android project ready. Manifest:"; grep -nE 'INTERNET|android:label|allowBackup' "$M"
