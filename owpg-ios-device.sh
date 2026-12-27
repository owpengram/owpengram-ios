#!/bin/zsh
# Free-Apple-ID device build + install on the test iPhone: Xcode-managed signing
# (Personal Team). Run it in the GUI login session (launchd gui/<uid>), because
# the login keychain is locked over SSH. Needs owpg-ios-genproject.sh first.
# The iPhone UDID comes from owpg-ios.local.sh (OWPG_IOS_DEVICE).
source "${0:A:h}/owpg-ios-env.sh"
owpg_require_device
cd "$OWPG_IOS_REPO" || exit 1
echo "START $(date) $(git rev-parse --short HEAD)"
DD=~/Projects/owpengram/owpg-ios-device-dd
caffeinate -i xcodebuild -project Telegram/Telegram.xcodeproj -scheme Telegram \
  -destination "id=$OWPG_IOS_DEVICE" -derivedDataPath "$DD" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
code=$?
if [ $code -eq 0 ]; then
  APP=$(find "$DD/Build/Products" -maxdepth 8 -name "Telegram.app" -path "*iphoneos*" -type d | head -1)
  echo "APP $APP"
  xcrun devicectl device install app --device "$OWPG_IOS_DEVICE" "$APP"
  code=$?
fi
echo "END $(date)"
echo "EXIT $code"
