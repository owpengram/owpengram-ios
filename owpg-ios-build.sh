#!/bin/zsh
# OwpenGram iOS build of the Telegram-iOS fork (bazel, Make.py build).
#   OWPG_IOS_CONFIGURATION: debug_sim_arm64 (default) | release_sim_arm64 | debug_arm64 | release_arm64
#   OWPG_IOS_CONFIG: configuration json (default: our gitignored build-system/owpengram-configuration.json)
#   OWPG_IOS_CODESIGN: codesigning information path, required for device configurations
# Extra arguments go to `Make.py build` (e.g. --continueOnError).
source "${0:A:h}/owpg-ios-env.sh"
cd "$OWPG_IOS_REPO" || exit 1
CONFIG=${OWPG_IOS_CONFIG:-build-system/owpengram-configuration.json}
CONFIGURATION=${OWPG_IOS_CONFIGURATION:-debug_sim_arm64}
case "$CONFIGURATION" in
  *_sim_*) SIGNING=(--xcodeManagedCodesigning --disableProvisioningProfiles) ;;
  *) SIGNING=(--codesigningInformationPath "${OWPG_IOS_CODESIGN:?set OWPG_IOS_CODESIGN for device builds}") ;;
esac
echo "START $(date) $CONFIGURATION $(git rev-parse --short HEAD)"
caffeinate -i python3 -u build-system/Make/Make.py --overrideXcodeVersion \
  --cacheDir ~/telegram-bazel-cache \
  build \
  --configurationPath "$CONFIG" \
  "${SIGNING[@]}" \
  --buildNumber=1 --configuration="$CONFIGURATION" "$@"
code=$?
echo "END $(date)"
echo "EXIT $code"
