<div align="center">

<h1>WinLab</h1>

<p><strong>Portal chat on your iPhone, with notifications and calls that ring.</strong></p>

[![CI](https://img.shields.io/github/actions/workflow/status/NYCU-WinLab/ios/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/NYCU-WinLab/ios/actions)
[![License](https://img.shields.io/github/license/NYCU-WinLab/ios?style=flat-square)](LICENSE)

**English** | [繁體中文](README.zh-TW.md)

</div>

<p align="center"><img src="docs/chat.png" width="320" alt="A direct message in the app: a reply, a reaction and a photo"></p>

WinLab members chat on portal.winlab.tw. This app puts the same channels and direct messages on the iPhone, and it tells you about a message or a call when the app is closed.

## Features

- **Reads and sends chat**: channels and direct messages, replies, reactions, photos and unread counts, updated live.
- **Notifies you**: direct messages and mentions arrive as notifications, by your notify setting for each channel.
- **Rings for calls**: a direct-message call rings through CallKit, and you can start a voice or video call.
- **Signs in with the lab account**: the lab's Keycloak in the system sheet, so a passkey works.

## Quick start

The app is not on TestFlight yet. Build it on a Mac with Xcode 26 or later:

```sh
brew install xcodegen
git clone https://github.com/NYCU-WinLab/ios && cd ios
WINLAB_TEAM=<team id> scripts/dev.sh
```

The app opens in the booted simulator on the sign-in screen.

## How it works

```mermaid
flowchart LR
  A[WinLab app] -- "sign in (PKCE, client portal-app)" --> K[auth.winlab.tw]
  A -- "POST /api/actions/name, Bearer token" --> P[portal.winlab.tw]
  A -- "GET /api/events" --> P
  P -- "alert and VoIP push" --> N[APNs] --> A
  A -- "WebRTC" --> L[LiveKit]
```

The app has no server of its own. It calls the portal's actions with the member's Keycloak access token, the same actions the website and MCP use. The portal sends notifications through APNs to the tokens the app registers with `add_app_device`. A call is a portal call: the app asks `get_call_token` and joins the LiveKit room.

## For AI agents

Facts for coding agents and LLM tools. The rules for changing the code are in [AGENTS.md](AGENTS.md).

- **Summary**: The iPhone app for Portal chat of NYCU WinLab: chat, push notifications and calls.
- **Type**: app
- **Interfaces**: HTTP client of `https://portal.winlab.tw/api/actions` and `/api/events`; Keycloak client `portal-app`
- **Install**: none yet (TestFlight later)
- **Run**: `WINLAB_TEAM=<team id> scripts/dev.sh`
- **Verify**: CI builds for the simulator; walk the flows in AGENTS.md on a simulator
- **Config**: debug builds read the `portal` user default (a test portal URL) and `Documents/debug-refresh-token`
- **Secrets**: the refresh token, in the device keychain; the APNs key lives in the portal's environment, never here
- **Limits**: iOS 26 or later, iPhone only; CallKit rings only on a device, the simulator shows the app's own ringing screen

## Development

```sh
xcodegen generate
open WinLab.xcodeproj
```

CI builds the app for the simulator without signing.

## License

[MIT](LICENSE)
