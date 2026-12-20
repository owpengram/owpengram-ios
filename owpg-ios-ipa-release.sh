#!/bin/zsh
# Release IPA for sideloading: Xcode-managed signing (Personal Team), no extensions.
# Run it in the GUI login session (launchd gui/<uid>): the login keychain is
# locked over SSH. Needs `owpg-ios-genproject.sh --projectIncludeRelease` first.
# Output: ~/owpg-ipa/OwpenGram.ipa -- SIGNED with the Personal Team: it carries
# the developer's identity, never publish it; make the public copy with
# owpg-ios-ipa-public.sh.
#
# OWPENGRAM_BUILD=N or N.M (as in tag ON / ON.M) sets OwpengramServers.release
# to "ON[.M]" for this build only (the in-app update check compares it with the
# latest GitHub tag); the file is restored afterwards. Unset = committed label.
source "${0:A:h}/owpg-ios-env.sh"
cd "$OWPG_IOS_REPO" || exit 1
echo "START $(date) $(git rev-parse --short HEAD)"
LABEL_FILE=submodules/TelegramCore/Sources/Owpengram/OwpengramServers.swift
LABEL_SET=
restore_label() { [ -n "$LABEL_SET" ] && git checkout -- "$LABEL_FILE" && echo "LABEL restored"; }
trap restore_label EXIT
if [ -n "${OWPENGRAM_BUILD:-}" ]; then
  if [[ ! "$OWPENGRAM_BUILD" =~ '^[0-9]+(\.[0-9]+)?$' ]]; then echo "EXIT 1 bad OWPENGRAM_BUILD '$OWPENGRAM_BUILD'"; exit 1; fi
  grep -q 'public static let release = "' "$LABEL_FILE" || { echo "EXIT 1 release label not found in $LABEL_FILE"; exit 1; }
  sed -i '' -E "s/(public static let release = \")[^\"]*(\")/\1O${OWPENGRAM_BUILD}\2/" "$LABEL_FILE"
  LABEL_SET=1
fi
echo "LABEL $(grep -o 'public static let release = "[^"]*"' "$LABEL_FILE")"
DD=~/owpg-ios-release-dd
caffeinate -i xcodebuild -project Telegram/Telegram.xcodeproj -scheme Telegram -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$DD" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
code=$?
if [ $code -eq 0 ]; then
  APP=$(find "$DD/Build/Products" -maxdepth 8 -name "Telegram.app" -path "*Release-iphoneos*" -type d | head -1)
  echo "APP $APP"
  OUT=~/owpg-ipa; rm -rf "$OUT"; mkdir -p "$OUT/Payload"
  cp -Rp "$APP" "$OUT/Payload/"
  (cd "$OUT" && /usr/bin/zip -qry OwpenGram.ipa Payload)
  ls -l "$OUT/OwpenGram.ipa"
  code=$?
fi
echo "END $(date)"
echo "EXIT $code"
