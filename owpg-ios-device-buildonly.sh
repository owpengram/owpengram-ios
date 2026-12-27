#!/bin/zsh
# Compile-only check of the device build (same xcodebuild as owpg-ios-device.sh),
# no install on the phone. Log: ~/owpg-ios-device-buildonly.log
source "${0:A:h}/owpg-ios-env.sh"
owpg_require_device
cd "$OWPG_IOS_REPO" || exit 1
{
  echo "START $(date) $(git rev-parse --short HEAD)"
  nice -n 15 caffeinate -i xcodebuild -project Telegram/Telegram.xcodeproj -scheme Telegram \
    -destination "id=$OWPG_IOS_DEVICE" -derivedDataPath ~/Projects/owpengram/owpg-ios-device-dd \
    -allowProvisioningUpdates build
  code=$?
  echo "END $(date)"
  echo "EXIT $code"
} > ~/owpg-ios-device-buildonly.log 2>&1
