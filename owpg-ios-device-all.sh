#!/bin/zsh
# Renew the free provisioning profile (optional helper project), generate the
# Xcode project, then build and install on the test iPhone. Run it in the GUI
# login session (launchd gui/<uid>). Log: ~/owpg-ios-device.log, ends ALLDONE.
#   OWPG_PROVISION_DIR: a tiny Xcode project whose build makes Xcode renew the
#   Personal Team profile for the device (default ~/Projects/owpengram/owpg-provision; skipped if absent).
source "${0:A:h}/owpg-ios-env.sh"
owpg_require_device
PROVISION_DIR=${OWPG_PROVISION_DIR:-$HOME/Projects/owpengram/owpg-provision}
{
  if [ -d "$PROVISION_DIR" ]; then
    echo "PROVISION START $(date)"
    (cd "$PROVISION_DIR" && xcodebuild -project OwpgProvision.xcodeproj -scheme OwpgProvision \
      -destination "id=$OWPG_IOS_DEVICE" -derivedDataPath "$PROVISION_DIR/dd" \
      -allowProvisioningUpdates -allowProvisioningDeviceRegistration build 2>&1 \
      | grep -E "error|warning: .*[Pp]rovision|BUILD" | head -20)
  fi
  nice -n 15 "$OWPG_IOS_REPO/owpg-ios-genproject.sh" | tail -5
  nice -n 15 "$OWPG_IOS_REPO/owpg-ios-device.sh"
  echo "ALLDONE $?"
} > ~/owpg-ios-device.log 2>&1
