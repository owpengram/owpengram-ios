#!/bin/zsh
# Unsigned release_arm64 IPA straight from bazel (AltStore/Sideloadly re-sign it).
source "${0:A:h}/owpg-ios-env.sh"
cd "$OWPG_IOS_REPO" || exit 1
echo "START $(date) $(git rev-parse --short HEAD)"
caffeinate -i python3 -u build-system/Make/Make.py --overrideXcodeVersion \
  --cacheDir ~/telegram-bazel-cache \
  build \
  --configurationPath "${OWPG_IOS_CONFIG:-build-system/owpengram-configuration.json}" \
  --xcodeManagedCodesigning --disableProvisioningProfiles \
  --buildNumber=1 --configuration=release_arm64 "$@"
code=$?
echo "END $(date)"
echo "EXIT $code"
