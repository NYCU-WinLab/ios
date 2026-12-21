# AGENTS.md

## Rules

- **Build and run on a Mac with Xcode** (workbench for Kilo): the sandbox has no Xcode. Do not take the foreground; use one simulator and shut it down after use.
- **The project file is generated.** Edit `project.yml`, run `xcodegen generate`; `WinLab.xcodeproj`, `Info.plist` and the entitlements file are not committed.
- **No API of our own.** Every read and write is a portal action (`Portal.run`). When the app needs something the portal lacks, add the action to the portal for the website, the API and MCP alike.
- **The signing team never goes in the repo.** The scripts read `WINLAB_TEAM`. The APNs key and the App Store Connect key stay in kilo-secrets.
- **The conversation looks like Apple's Messages** (issue 13), with WinLab's primary colour (`Brand`) where Messages is green: bubbles in runs as plain rounded rectangles (no tail), a small round + and a one-line capsule, the picture and name centred at the top. The website's chat says what exists (kinds of message, sections, rules). Chat screens are built from WinLabUI (NYCU-WinLab/ui), the WinLab design system for SwiftUI: its components, colours (`Color.brand`) and tokens (`Space`, `Corner`, `Control`, `ChatSize`). A new look for a part of the chat goes into WinLabUI first; no hint text.
- **A file from a message opens in the app**: a tap downloads it with the member's token from the portal's chat file route (`/chat/files/<id>/full`, the website's own, so the channel is checked each time) and previews it in Quick Look, whose share button saves it to Files. The file's address is never handed to another app.
- **UI copy** is Traditional Chinese. It uses no dash and no middle dot.

## Test against a sandbox portal

1. Run the portal branch on the sandbox (port 3307) and tunnel it: `ssh -fN -L 3307:localhost:3307 sandbox`.
2. `xcrun simctl spawn <sim> defaults write tw.winlab.app portal http://localhost:3307`.
3. Write a `portal-app` refresh token of a `/system` test account to the app's `Documents/debug-refresh-token` (debug builds move it into the keychain).
4. For calls, run `livekit-server` on the Mac (the simulator's WebRTC does not use a VPN interface such as Tailscale), and give the portal the same `ws://127.0.0.1:7880` through `ssh -R 7880:localhost:7880 sandbox`.

## Verify

On a simulator, with two `/system` test accounts: send text, a reply, a reaction and a photo; close the app and receive a notification; start a call from the other account, answer it, see the video, hang up.

## Real iPhone and TestFlight

Both scripts sign with the App Store Connect API key (`ASC_KEY`, or the keychain's `kilo/app-store-connect`). Over ssh the Mac's keychain is locked and codesign fails with `errSecInternalComponent`: run them from a one-off LaunchAgent in the `gui/<uid>` domain.

- `DEVICE=<udid> scripts/device.sh`: debug build on a connected, unlocked iPhone (APNs sandbox).
- `UPLOAD=0 scripts/upload.sh`: release archive exported to `build/export`, to check signing without sending anything.
- `UPLOAD=0 METHOD=release-testing scripts/upload.sh`: an ad hoc release build for the team's registered iPhones, to check production APNs on a real phone before TestFlight. A release build has no `debug-refresh-token`: sign in on the phone.
- `scripts/upload.sh`: the same archive uploaded to TestFlight. Report to home before the first upload.
