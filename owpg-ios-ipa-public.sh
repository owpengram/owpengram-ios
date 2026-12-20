#!/bin/zsh
# Public copy of a Personal-Team-signed IPA: drops embedded.mobileprovision
# (it lists the test iPhone's UDID) and every code signature (it names the
# developer), then checks that no private string is left.
# Usage: ./owpg-ios-ipa-public.sh [signed.ipa] [out.ipa]
#   defaults: ~/owpg-ipa/OwpenGram.ipa -> ~/owpg-ipa-public/OwpenGram-ios-unsigned.ipa
# Private strings come from owpg-ios.local.sh: OWPG_IOS_TEAM_ID, OWPG_IOS_DEVICE,
# OWPG_PRIVACY_GREP. Exit 1 (and no output file) if any of them is found.
source "${0:A:h}/owpg-ios-env.sh"
IN=${1:-$HOME/owpg-ipa/OwpenGram.ipa}
OUT=${2:-$HOME/owpg-ipa-public/OwpenGram-ios-unsigned.ipa}
[ -f "$IN" ] || { echo "EXIT 1 no input $IN"; exit 1; }
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
(cd "$WORK" && /usr/bin/unzip -q "$IN") || { echo "EXIT 1 unzip"; exit 1; }
find "$WORK/Payload" -name embedded.mobileprovision -delete
# Innermost first: dylibs, frameworks and extensions, then the app itself.
find "$WORK/Payload" \( -name "*.dylib" -o -name "*.framework" -o -name "*.appex" \) -print0 \
  | xargs -0 -n1 codesign --remove-signature 2>/dev/null
find "$WORK/Payload" -maxdepth 1 -name "*.app" -print0 | xargs -0 -n1 codesign --remove-signature
find "$WORK/Payload" -name _CodeSignature -type d -prune -exec rm -rf {} +
LEFT=$(find "$WORK/Payload" -type f -perm +111 -exec codesign -dv {} \; 2>&1 | grep -vc "not signed at all")
echo "signed executables left: $LEFT"
NEEDLES=()
[ -n "${OWPG_IOS_TEAM_ID:-}" ] && NEEDLES+=("$OWPG_IOS_TEAM_ID")
if [ -n "${OWPG_IOS_DEVICE:-}" ]; then NEEDLES+=("$OWPG_IOS_DEVICE" "${OWPG_IOS_DEVICE//-/}"); fi
for s in ${=OWPG_PRIVACY_GREP:-}; do NEEDLES+=("$s"); done
[ ${#NEEDLES} -gt 0 ] || { echo "EXIT 1 nothing to check: fill owpg-ios.local.sh"; exit 1; }
HITS=0
for s in "${NEEDLES[@]}"; do
  n=$(grep -rlaF -- "$s" "$WORK/Payload" | wc -l | tr -d ' ')
  [ "$n" -gt 0 ] && { echo "PRIVATE STRING FOUND in $n file(s) (needle ${#s} chars)"; HITS=$((HITS + n)); }
done
[ $HITS -eq 0 ] || { echo "EXIT 1 private strings left - not writing $OUT"; exit 1; }
mkdir -p "${OUT:h}"; rm -f "$OUT"
(cd "$WORK" && /usr/bin/zip -qry "$OUT" Payload) || { echo "EXIT 1 zip"; exit 1; }
ls -l "$OUT"; shasum -a 256 "$OUT"
echo "EXIT 0"
