<!-- Translates README.md as first committed. -->
<div align="center">

<h1>WinLab</h1>

<p><strong>iPhone 上的 Portal 聊天，有通知，來電會響。</strong></p>

[English](README.md) | **繁體中文**

</div>

<p align="center"><img src="docs/chat.png" width="320" alt="app 裡的私訊：回覆、表情和照片"></p>

WinLab 成員在 portal.winlab.tw 聊天。這個 app 把同樣的頻道和私訊放到 iPhone 上，app 關著也會通知新訊息和來電。

## 功能

- **聊天**：頻道與私訊、回覆、表情、照片、未讀數，即時更新。
- **通知**：私訊和提及會跳通知，照你每個頻道的通知設定。
- **來電**：私訊通話用 CallKit 響鈴，也能發起語音或視訊通話。
- **實驗室帳號登入**：用系統的登入畫面登入實驗室 Keycloak，passkey 可用。

## 開始

還沒上 TestFlight。在裝了 Xcode 26 以上的 Mac 上建置：

```sh
brew install xcodegen
git clone https://github.com/NYCU-WinLab/ios && cd ios
WINLAB_TEAM=<team id> scripts/dev.sh
```

app 會在開著的模擬器裡打開登入畫面。

給 AI agent 的資訊在英文版的 [For AI agents](README.md#for-ai-agents)。
