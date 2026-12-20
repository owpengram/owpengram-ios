#!/bin/zsh
# Xcode project with Xcode-managed signing (free Apple ID / Personal Team, extensions off).
# Pass --projectIncludeRelease before a release IPA (owpg-ios-ipa-release.sh).
source "${0:A:h}/owpg-ios-env.sh"
cd "$OWPG_IOS_REPO" || exit 1
echo "START $(date) $(git rev-parse --short HEAD)"
caffeinate -i python3 -u build-system/Make/Make.py --overrideXcodeVersion \
  --cacheDir ~/telegram-bazel-cache \
  generateProject \
  --configurationPath "${OWPG_IOS_CONFIG:-build-system/owpengram-configuration.json}" \
  --xcodeManagedCodesigning "$@"
code=$?
echo "END $(date)"
echo "EXIT $code"
