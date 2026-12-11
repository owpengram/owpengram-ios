<p align="center">
  <img src="media/readme/owpengram_splash.png" alt="OwpenGram" width="440">
</p>

# 📱 OwpenGram for iPhone

**One familiar app. Any server you trust.**

OwpenGram for iPhone is a multi-server messenger built on a fast, familiar
experience. Use the official network, your own private server, or any community
node — each account independent, all in one app. Private by design, comfortable
to use, and free from lock-in.

> 🚧 **Early release** — there is no App Store or TestFlight build yet. Get
> `OwpenGram.ipa` from [Releases](https://github.com/owpengram/owpengram-ios/releases)
> and install it with [Sideloadly](https://sideloadly.io) or
> [AltStore](https://altstore.io) (see [Install the IPA](#-install-the-ipa)),
> or build it yourself on a Mac (see below). Also available:
> [Android](https://github.com/owpengram/owpengram-android-client/releases),
> [Windows, macOS & Linux](https://github.com/owpengram/owpengram-desktop-client/releases)
> and the web client at [web.owpengram.org](https://web.owpengram.org).

> 🔗 Built on **MTProto API layer 233**, on top of Telegram-iOS `13.2`
> (upstream commit `330b81ac89`, the last one on layer 233).

<p align="center">
  <img src="media/readme/ios_hero.png" alt="OwpenGram for iPhone — welcome, server picker and server details" width="820">
</p>

---

## 🚀 Try it without setting up anything

We run a **public OwpenGram server**, and it is already built into this client —
no address to type, no key to paste, no Docker. Tap **Start Messaging**, pick
**OwpenGram** instead of Telegram on the server screen, then sign in as usual.

That account sits alongside your Telegram one, so you can try the project
without leaving anything behind. When you want your own server later, you add
it in the same app and keep both.

## ✨ Why you'll like it

- 🌐 **Multi-server** — add accounts on different servers and switch between them freely.
- 🏠 **Bring your own server** — connect to a server you host and fully control.
- 🔎 **Adding one takes an address** — type `host:port`, the app fetches the server's key, DC and identity itself.
- 🧠 **Familiar & comfortable** — the experience you already know, no learning curve.
- 🔒 **Private** — talk on infrastructure you trust, away from the cloud.
- 🛡️ **Censorship-resistant** — your own server stays reachable when others are blocked.
- 🆓 **Open source** — read it, audit it, build it yourself.

## 🌐 How multi-server works

Every account is tied to a server, and you choose that server when you sign in
or add an account. OwpenGram comes with ready-to-use options:

- **Telegram** — the official network (use your normal Telegram account)
- **OwpenGram** — our public server, live and ready to use, already in the list
- **Custom** — any server you or your community runs

The server list shows each server's icon, name, address and a live ping (green
online, red offline). Tap a server for its details: status, the operator's
description and how many of your accounts are signed in to it.

Add several accounts on different servers and they stay cleanly separated —
different identities, different data, one app. Official Telegram accounts still
count against Telegram's own limit (3, or 4 with Premium); self-hosted ones
aren't subject to that — the only ceiling is the app's own **50 accounts in
total**, across every server combined. The same phone number can be signed in
on two different servers at once.

Delete a custom server and every account on it is logged out with it — no
orphaned logins left behind pointing at a host that no longer exists.

On self-hosted servers you can also **sign in by email** instead of a phone
number (if the server has email sign-in enabled).

Your Telegram `api_id`/`api_hash` are only ever sent to Telegram's own data
centres; a self-hosted server gets a placeholder, so no third-party server can
collect them.

## 🔌 Connect your own server

On the server screen tap **Add Server…** and type the address —
`chat.example.com:2398`, or `203.0.113.10:2398`. The app asks the server who it
is (`/owpengram/server-info` on that same port) and fills in the rest by itself:
RSA public key, data-centre id, and the name, description and icon the server's
operator set (`/owpengram/server-icon`).

Name, description and icon refresh whenever the server list opens, so a rebrand
on the operator's side appears without you re-adding anything. Only those
cosmetics — host, port, key and DC id are never touched after you've saved them.

## 🔗 `owpg://` links

- **`owpg://addserver?host=...&port=...`** opens Add Server pre-filled with the
  address — by design it carries nothing else, no key, name or DC.
- **`owpg://<host>/<path>`** opens a link on the account that lives on `<host>`
  (switching to it first), so an invite or username link from a self-hosted
  server never lands on the wrong network. `owpg://t.me/...` goes to a Telegram
  account.
- `owpg://resolve`, `owpg://join` and the other `tg://` commands work on the
  current account.

Don't have a server yet? Spin one up in one command:
👉 [owpengram-server](https://github.com/owpengram/owpengram-server)

## 📲 Install the IPA

`OwpenGram.ipa` in [Releases](https://github.com/owpengram/owpengram-ios/releases)
is re-signed on install with your own Apple ID, so a free account is enough:

1. Install [Sideloadly](https://sideloadly.io) (Windows or macOS) or
   [AltStore](https://altstore.io), connect the iPhone and sign in with your
   Apple ID there.
2. Open `OwpenGram.ipa` in it and install.
3. On the iPhone turn on *Developer Mode* (Settings → Privacy & Security) and
   trust your Apple ID under Settings → General → VPN & Device Management.

With a free Apple ID the app has to be re-signed every 7 days (AltStore does
it in the background). This build has no app extensions (share, widgets,
notification service) and no push notifications: new messages arrive while
the app is open.

## 🛠️ Build (macOS)

**Requirements:** a Mac with Apple silicon, Xcode `27.1`+ (the pinned version is
in [`versions.json`](versions.json); `--overrideXcodeVersion` accepts a newer
one), Homebrew `git-lfs`, and your own `api_id`/`api_hash` from
[my.telegram.org](https://my.telegram.org/apps).

```sh
git clone --recursive -b dev https://github.com/owpengram/owpengram-ios.git
cd owpengram-ios
cp build-system/owpengram-configuration.json.example build-system/owpengram-configuration.json
# fill in api_id, api_hash and team_id (gitignored, never committed)
```

**Simulator** — no Apple account needed:

```sh
python3 build-system/Make/Make.py --overrideXcodeVersion \
  --cacheDir ~/telegram-bazel-cache \
  build \
  --configurationPath build-system/owpengram-configuration.json \
  --xcodeManagedCodesigning --disableProvisioningProfiles \
  --buildNumber=1 --configuration=release_sim_arm64
```

The app is `bazel-bin/Telegram/Telegram.ipa`; unzip it and
`xcrun simctl install booted Payload/Telegram.app`. The first build takes about
15 minutes.

**Your own iPhone with a free Apple ID** — add the Apple ID in Xcode
(Settings → Accounts), create an *Apple Development* certificate there, and put
your team id (the certificate's *Organizational Unit*) into the configuration.
Then generate an Xcode project with Xcode-managed signing and build it for the
phone:

```sh
python3 build-system/Make/Make.py --overrideXcodeVersion \
  --cacheDir ~/telegram-bazel-cache \
  generateProject \
  --configurationPath build-system/owpengram-configuration.json \
  --xcodeManagedCodesigning
```

Open `Telegram/Telegram.xcodeproj`, pick the `Telegram` scheme and your phone,
and run. Turn on *Developer Mode* on the phone first, and trust the developer
once under Settings → General → VPN & Device Management. A free signature lasts
7 days, and this build has no app extensions (share, widgets, notification
service) and no push notifications.

**A paid Apple Developer account** gives full builds with extensions and push:
use `--codesigningInformationPath <dir>` with your certificate and provisioning
profiles (see `build-system/fake-codesigning` for the layout and the
entitlements each target needs) and `--configuration=release_arm64`.

## 📦 Part of the OwpenGram project

- 🚀 [Server](https://github.com/owpengram/owpengram-server)
- 🤖 [Android client](https://github.com/owpengram/owpengram-android-client)
- 💻 [Desktop client](https://github.com/owpengram/owpengram-desktop-client)
- 🌐 [Web client](https://github.com/owpengram/owpengram-web-client)
- 🎁 [Gift packs](https://github.com/owpengram/owpengram-giftpacks)
- 🏢 [GitHub organization](https://github.com/owpengram)

## 💬 Community

- 📢 Channel: [@owpengram](https://t.me/owpengram)
- 💬 Chat: [Join the discussion](https://t.me/+sVB6Ymv70jEwNTAy)
- 𝕏 X: [@owpengram](https://x.com/owpengram)
- ▶️ YouTube: [@owpengram](https://www.youtube.com/@owpengram)
- 🎵 TikTok: [@owpengram](https://www.tiktok.com/@owpengram)
- 🌍 Website: [owpengram.org](https://owpengram.org)

## 📄 License

Based on [Telegram-iOS](https://github.com/TelegramMessenger/Telegram-iOS),
published by Telegram under the **GNU GPL** (see
[telegram.org/apps](https://telegram.org/apps#source-code)). OwpenGram is not
affiliated with Telegram.

---

⭐ If OwpenGram is useful to you, a star on GitHub helps a lot.
