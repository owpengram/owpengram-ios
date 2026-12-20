# Sourced by the owpg-ios-*.sh scripts (zsh): Homebrew, the repo root and the
# local, gitignored owpg-ios.local.sh with the device UDID / team id.
eval "$(/opt/homebrew/bin/brew shellenv)"
OWPG_IOS_REPO=${0:A:h}
[ -f "$OWPG_IOS_REPO/owpg-ios.local.sh" ] && source "$OWPG_IOS_REPO/owpg-ios.local.sh"
owpg_require_device() {
  if [ -z "${OWPG_IOS_DEVICE:-}" ] || [[ "$OWPG_IOS_DEVICE" == 00000000-* ]]; then
    echo "EXIT 1 no device: set OWPG_IOS_DEVICE in $OWPG_IOS_REPO/owpg-ios.local.sh (see owpg-ios.local.sh.example)"
    exit 1
  fi
}
