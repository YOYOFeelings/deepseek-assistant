# Deepseek KRY (Unofficial)

[![License: AGPL v3](https://img.shields.io/badge/license-AGPL--3.0-blue.svg)](LICENSE)
[![Status: updated occasionally](https://img.shields.io/badge/status-updated%20occasionally-orange.svg)](#license)
[![Platform: Android](https://img.shields.io/badge/platform-Android-3DDC84.svg)](#)

English | [简体中文](README.md) | [Contributing](CONTRIBUTING.md)

> [!IMPORTANT]
> **Project status: personal project, updated occasionally**
>
> The author drops by every now and then to adapt to DeepSeek frontend changes, fix bugs and add the odd small feature. There is no schedule and no custom work — chasing for updates usually won't help.
>
> Issues and pull requests are welcome, and forking is always fine. Every published build stays in Releases permanently; older versions are never removed.

An Android client built with Flutter and Material Design 3 for viewing **real** account data on the DeepSeek open platform: balance, usage, API keys, and top-up history.

App name **Deepseek KRY**, package `io.github.deepseek.kry`. The new package id means it installs alongside older builds instead of overwriting them.

> This is an unofficial third-party client, not affiliated with DeepSeek. It talks to the internal endpoints used by the platform.deepseek.com web console, not the public API. Use it for personal learning only and follow DeepSeek's terms of service.

## Download

Don't want to build it yourself? Download the APK directly — available on both platforms:

- **CNB (recommended in China)**: [v2.0.5 APK direct link](https://cnb.cool/YOYOFeelings/deepseek-assistant/-/releases/download/v2.0.5/Deepseek-KRY-v2.0.5.apk) | [Releases](https://cnb.cool/YOYOFeelings/deepseek-assistant/-/releases)
- **GitHub**: [Releases](https://github.com/YOYOFeelings/deepseek-assistant/releases/latest)

**Release-signed starting v2.0.5**; uninstall the old version before installing (signatures differ). Allow installation from unknown sources. Supports arm64-v8a, armeabi-v7a and x86_64 on Android 6.0 and above.

## Features

- **Overview**: balance card, granted / consumed totals; usage filtered by a preset range or a custom start/end date, and by a single API key; **each model gets its own row**, so flash and pro report tokens, requests and cost separately; chart touch targets are enlarged so a tap anywhere in a column shows the value
- **ASR / TTS usage**: grouped by model name; numbers appear only when the account actually used a speech model
- **Top up**: preset or custom amount (mutually exclusive), WeChat QR code / Alipay checkout
- **API keys**: list, create and delete; the full key is shown only once
- **Billing history**: payments and granted credits merged into one timeline, **cached so the list shows immediately**
- **Profile**: avatar, account info, real-name status, login device management, built-in terms and privacy policy, runtime logs, settings, sign out
- **Three ways to sign in**: SMS code (native input + small verification window), password, WeChat QR
- **Login devices**: name, OS and sign-in time; revoke one or all; odd OS values are normalised into readable names
- **Local cache**: overview, API keys, billing history, account info and devices are encrypted and cached per account, so pages no longer flash a skeleton every time
- **Runtime logs**: empty responses, non-JSON responses and risk-control blocks are recorded and can be copied from Profile → Runtime logs
- **Auto update**: checks GitHub Releases, ships 12 mirror routes, speed-tests them, resumes downloads, runs in the background with a notification, draws a wave progress bar and launches the system installer
- **Session expiry**: a 401 from platform-domain APIs clears local state and returns to the sign-in page; a 401 from chat-domain login-device APIs (list/revoke/logout-all) only shows an error without clearing the session, so the current device is not signed out by mistake. Gateway codes 40002/40003 follow the same domain rule.
- **Dark mode**: follows the system, with a manual switch in settings

## UI reference

| Location | Control | What it does |
| --- | --- | --- |
| Overview, top right | Refresh icon | Reload balance, usage and profile; this is the only refresh button on the page |
| Overview, top right | Circular spinner | Background refresh in progress; cached data stays visible |
| Balance card | White round arrow | Refresh balance only |
| Overview, bottom right | "Add" | Open the API key page to create a key |
| Overview, usage section | Time range | Outlined MD3 select: today / 7 days / 30 days / this month / last month / custom dates |
| Overview, usage section | Custom dates | Opens a date range picker; both ends are yours to pick and the end day is included |
| Overview, usage section | Key filter | Lists every API key on the account, defaults to "All keys"; picking one narrows all numbers and curves |
| Overview charts | Tap a bar / curve | Shows the exact value for that point and hides on release |
| Overview, usage section | Model tags | Each key lists every model it used, so flash and pro both show up |
| Billing history | Opening the page | Summary card and list skeleton first, then the real records |
| Any long list | Scroll up / down | The floating button collapses / expands |
| API key page | "+" | Create a key; the name field is outlined and its label floats to the top-left on focus |
| API key card | Trash icon | Delete the key after confirmation |
| Top-up page | Preset / custom amount | Only one input mode is shown at a time |
| Profile | Account card | The whole card is tappable; opens account details with username, email, phone and real name |
| Profile | Terms & privacy | Official texts bundled in the app, read in place with no browser hop |
| Profile | Login devices & security | See every signed-in device, revoke one or sign out everywhere |
| Profile | About & license | Opens the about page: repository link, repo stats, contributors, maintenance status, license |
| Profile | Sign out | Also clears the local credential, the cached data and the embedded web view's cookies / localStorage |

## Sign in

Three tabs, matching the three paths the official site actually offers.

### SMS code (default)

1. Enter an 11-digit phone number.
2. Tap **Get code** next to the field.
3. A **small window** (not a full screen) opens the official human-verification page with the number pre-filled.
4. Finish the slider, tap send, then tap **I've sent it** to close the window.
5. Type the SMS code into the native field and sign in.

Human verification has to be done by a person. This app does not and will not bypass it.

### Password

Phone number or email plus password, sent to `/auth-api/v0/users/login`. The official console now leads with SMS and WeChat, so password sign-in only works on accounts that still have it enabled; if it is not enabled you get a clear message instead of a fake success.

### WeChat QR

The tab loads the official QR code. Scan and confirm with WeChat; the app polls the web session and signs in automatically.

### Fallback

**Sign in with the full web page** opens the complete official page. **Paste a credential manually** accepts the value of `JSON.parse(localStorage.userToken).value` from a desktop browser.

## Account security and terms

Profile → Login devices & security lists every session on the account: device name, OS and sign-in time, with the current phone tagged. Any other device has a Revoke action that invalidates its login; Sign out everywhere at the bottom drops all sessions including this phone.

Terms & privacy holds three official documents: terms of use, privacy policy and the open platform agreement. The text was pulled from the official CDN, converted to plain text and bundled with the app, so it opens instantly, works offline and needs no browser. A link to the official page sits at the bottom if you want to check for updates.

## Updates and download routes

**Profile → Check for updates** reads the latest GitHub Release and compares versions. When there is a newer build, a card appears with:

- **Route**: 12 built-in GitHub mirrors (gh-proxy, ghfast, ghproxy.net, gh.llkk.cc, moeyy and others). Pick one manually or tap **Auto speed test** — it fetches the first 256KB of each route concurrently and sorts them by real throughput
- **Download**: handed to Android DownloadManager, so it continues in the background and shows progress in the notification shade
- **Progress**: a wave progress bar with real byte counts (done / total / live speed), not an estimate
- **Install**: the system installer is launched when you tap Install; if the "install unknown apps" permission is missing, the app opens the right settings page

A silent check runs at startup and can be turned off in settings.

## Build

Requirements: Flutter 3.35+, Android SDK, JDK 17+.

```bash
cd deepseek_app
flutter pub get
flutter build apk --release
```

The APK is written to `deepseek_app/build/app/outputs/flutter-apk/app-release.apk`.

## Maintaining the endpoints

Every endpoint and network setting lives in the `ApiConfig` class at the top of **`deepseek_app/lib/api/deepseek_api.dart`**. When DeepSeek ships a frontend update, you usually only need to edit this one class:

```dart
class ApiConfig {
  static const String baseUrl = 'https://platform.deepseek.com';
  static const String currentUser = '/auth-api/v0/users/current';
  static const String userSummary = '/api/v0/users/get_user_summary';
  static const String usageByKeyAmount = '/api/v0/usage/by_api_key/amount';
  static const String usageByKeyCost = '/api/v0/usage/by_api_key/cost';
  // ...
}
```

All requests go through `_send()`, which adds headers, checks the HTTP status and unwraps the `{code,msg,data:{biz_code,biz_msg,biz_data}}` envelope. Business methods only care about field mapping.

## FAQ

**"Login credential invalid or expired"?**
Your web session expired. Sign in again.

**"Network blocked / rate limited"?**
DeepSeek throttles frequent requests. Wait a few minutes or switch networks, and avoid hammering refresh.

**Balance and usage stay at 0?**
Make sure the account actually has usage. The chart covers the last 7 days; if there were no API calls in that window, it is empty.

**Why is data sometimes from cache?**
The cache only powers the first frame. A silent refresh runs right after the page opens and updates the UI on success. Pull to refresh or tap the refresh icon to force it.

**Will cache leak across accounts?**
No. The cache is keyed by the tail of the login credential and cleared on sign-out.

**Why do I have to sign in again on the web after signing out?**
By design. DeepSeek keeps the session in `localStorage.userToken` and cookies. If only the app's own token were deleted, the leftover web token would be picked up the moment the sign-in page opens, and you would be logged straight back in. Signing out therefore calls `WebSession.clear()`, which wipes cookies, WebStorage (localStorage / IndexedDB) and form data through a platform channel, and the sign-in page performs one more cleanup pass before loading.

**The contributor list keeps spinning or shows an error?**
Unauthenticated GitHub requests are limited to 60 per hour, and a 403 is returned beyond that. Wait a bit and hit refresh. Repo data is cached in memory, so reopening the page does not burn quota.

**Where is my new API key?**
The full key is shown only once at creation; the platform stores a hash. If you close the dialog, delete and recreate it.

**Can it solve CAPTCHAs automatically?**
No, and it never will. Verification must be done by a human.

**Why not use the official public API?**
The public API only exposes model inference. Balance, billing and key management are console-only features, which is what this app targets.

## Disclaimer

- For learning and personal use only. You are responsible for how you use it.
- Do not use it for bulk registration, abusing credits or reselling quotas.
- Endpoints may break when the official frontend changes. The paths and field mappings in `ApiConfig` get updated when possible; if you cannot wait, everything you need is in that one class.

## Copyright

Copyright (C) 2026 **YOYOFeelings**. Released under AGPL-3.0; see [LICENSE](LICENSE) for the full text.

## License

[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0)

```
Copyright (C) 2026 YOYOFeelings
```

This is an OSI-approved open source license. Read the obligations below before you use it.

What it means for you:

- Use, modify and redistribute freely, including commercially
- **If you distribute a modified version, it must be released under AGPL-3.0** with the copyright notice kept intact
- **Even without distributing a binary, if you run it as a network service for others, you must publish the source** — that is the extra clause AGPL adds on top of GPL
- No warranty of any kind

If you just use it yourself without modifying it, there is nothing you need to do.
