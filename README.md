<p align="center">
  <img src="assets/images/logo.svg" alt="NullPeer" width="120">
</p>

<h1 align="center">NullPeer</h1>

<p align="center">🌐 <b>English</b> · <a href="README.pt-BR.md">Português</a> · <a href="README.es.md">Español</a></p>

<p align="center">
  <b>Private messaging, calls and communities that travel straight between devices.</b><br>
  A mix of WhatsApp and Discord, where no server ever sees your messages.
</p>

<p align="center">
  <a href="https://buymeacoffee.com/llocus"><img alt="Buy me a coffee" src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black"></a>
</p>

<p align="center">
  <a href="https://nullpeer.com">Website</a> ·
  <a href="https://nullpeer.com/downloads">Downloads</a> ·
  <a href="https://web.nullpeer.com">Open in the browser</a>
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white">
  <img alt="WebRTC" src="https://img.shields.io/badge/WebRTC-333333?logo=webrtc&logoColor=white">
  <img alt="Platforms" src="https://img.shields.io/badge/Android%20%C2%B7%20Windows%20%C2%B7%20Linux%20%C2%B7%20macOS%20%C2%B7%20Web-0f1523">
  <img alt="CI" src="https://github.com/Llocus/nullpeer/actions/workflows/release.yml/badge.svg">
  <a href="LICENSE.md"><img alt="License: PolyForm Shield 1.0.0" src="https://img.shields.io/badge/license-PolyForm%20Shield%201.0.0-00e5ff"></a>
</p>

> [!NOTE]
> **NullPeer is a portfolio project.** I built it to learn and to show what I can do with Flutter, real-time networking and applied cryptography. It runs for real at [nullpeer.com](https://nullpeer.com), but it is offered as is, with no warranty and no commercial goals. It is not affiliated with, endorsed by or connected to WhatsApp, Meta, Discord or any other company; those names only describe the kind of app it is.

## See it in action

<p align="center">
  <img src="docs/media/trailer.gif" alt="NullPeer trailer" width="720">
</p>

### Make it yours

17 themes, any accent color you want, 9 fonts, more than 20 chat backgrounds, and different looks for voice notes, photos and the video player. Your choices follow you to your other devices.

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/media/themes.png" alt="Themes and accent colors"><br><sub>Themes and accent colors</sub></td>
    <td align="center" width="50%"><img src="docs/media/media-looks.png" alt="Looks for voice notes and photos"><br><sub>Looks for voice notes and photos</sub></td>
  </tr>
</table>

## Support the project

NullPeer is free and has no ads, no tracking and no paid plans. If you like it, or found something in this code useful, you can [buy me a coffee](https://buymeacoffee.com/llocus). It helps keep the server running. ☕

## What it is

NullPeer puts the everyday chat of WhatsApp and the communities of Discord into one app, built so that **your conversations live on your devices and nowhere else**.

* **Chats** with friends and groups: photos, videos, files, voice notes with voice effects, stickers, GIFs, replies, forwards, view-once media and disappearing messages.
* **Voice and video calls**, one-on-one or in groups, with screen sharing and a soundboard everyone in the call hears, including your own sounds.
* **Servers** with text, voice and media channels, roles, permissions, invites and member profiles.
* **Stories** that disappear after 24 hours, with their own privacy settings.
* **Activities inside a chat**: chess, checkers, sudoku and a word game to play with friends.
* **All your devices in sync**: chats, saved messages and your profile pass directly between your own phone and computers.
* **No phone number.** Create an anonymous identity or sign in with email.
* **English, Portuguese and Spanish**, following the device language.

There is more: on-device transcription of voice notes, an assistant that carries out plain-language requests, casting media to TVs (Chromecast and DLNA), a library of everything shared in your chats, app lock, two-factor authentication, safety numbers to verify contacts, importing WhatsApp chat exports and in-app updates on every platform.

## How it works

Most messengers send your message to a company server, which stores it and hands it to the other person later. **NullPeer doesn't.** Your device talks **directly** to the other person's device:

```
 ┌──────────────┐    direct, end-to-end encrypted connection    ┌──────────────┐
 │  Your phone  │ ◄───────────────────────────────────────────► │ Friend's PC  │
 └──────┬───────┘                                               └──────┬───────┘
        │                                                              │
        └──────────────►   NullPeer server: only helps the  ◄──────────┘
                           two devices find each other
```

1. **The server is only a matchmaker.** It knows who you are, who your friends are and whether they are online, and it passes along the short, sealed messages two devices need to open a connection (WebRTC signaling). It never receives the content of a message, a photo, a file or a call.
2. **The conversation itself goes peer to peer.** Once the devices find each other, messages, files and calls travel over a direct WebRTC connection, encrypted by your device before they leave it.
3. **When a direct path is impossible** (some mobile or corporate networks block it), the traffic goes through a relay (TURN). The relay just forwards bytes it cannot read.

### Both people need to be online at the same time

Because nothing is stored on a server, **a message can only be delivered while both devices are online**. This is the price of not keeping your messages anywhere else, and the app handles it for you:

* A message to someone who is offline stays on **your** device, marked as pending.
* The server only records a small hint that something is waiting, with no content, so the other device knows to connect when it comes back.
* As soon as both devices are online, the app delivers everything that was waiting. It keeps retrying by itself, also in the background where the operating system allows it, so you don't have to resend anything.
* Files are sent the same way: the other device downloads them straight from yours.

Your own devices work the same way: your phone and your computer sync chats, saved messages and your profile with each other whenever both are online.

## Why it is private

* **Your password never leaves your device.** It is stretched with Argon2id into two keys: one to prove who you are and one to unlock your account vault. The server only keeps a hash of the first and the vault in encrypted form, so it cannot read your keys or recover your password.
* **Every device has its own keys** (Ed25519 for signatures, X25519 for encryption), vouched for by your account's master key. Your contacts remember your master key and are warned if it ever changes, and safety numbers let you check a contact in person.
* **Every message is end-to-end encrypted** for each of the recipient's devices with X25519, HKDF-SHA256 and AES-256-GCM, and signed by the device that sent it, so nobody can read or forge it along the way, not even the relay.
* **Files are encrypted on your device** with a fresh AES-256-GCM key for each file. The receiver checks the file's SHA-256 before opening it. Photos are re-encoded to strip EXIF data such as location.
* **Nothing is kept on a server.** Chat history, saved messages, profile, stickers and contacts live on your devices, encrypted with a key held in the operating system's secure storage (Keychain, Keystore, Credential Manager or Secret Service).
* **No phone number, no contact upload.** You choose a name, and you decide who can find you and who can message you.
* **GIFs** are searched through NullPeer, which holds the GIPHY key, and are then sent to your friend as an encrypted attachment, so GIPHY never learns who you are talking to.
* **Account recovery** needs your recovery code or a code sent to your email, and creates a new identity, so a stolen email alone does not reveal your past conversations.
* **Updates are signed.** The app checks an Ed25519 signature, the size and the SHA-256 of every update before installing it, so a compromised download server cannot push a fake version.

## Running it

You need [Flutter](https://docs.flutter.dev/get-started/install). By default the app connects to the public server at `https://nullpeer.com`.

```bash
flutter pub get
flutter run -d linux
```

Swap `linux` for `windows`, `macos`, `chrome` or an Android device. Release builds:

```bash
flutter build apk --split-per-abi
flutter build linux
flutter build windows
flutter build macos
flutter build web
```

<details>
<summary>Build options</summary>

Pass them with `--dart-define=NAME=value`, and use the same values for every build of a release.

| Define | Meaning |
|--------|---------|
| `SERVER_URL` | Server address (default: `https://nullpeer.com`) |
| `RELEASE_PUBLIC_KEY` | Ed25519 key every update must be signed with |
| `BUILD_TAG` | Optional label shown next to the version |
| `MAP_TILE_URL`, `MAP_TILE_ATTRIBUTION`, `MAP_TILE_DARKEN` | Map tiles used for location sharing |

</details>

<details>
<summary>Platform notes</summary>

* **Windows** builds need Visual Studio 2022 (or its Build Tools) with the "Desktop development with C++" workload and the "C++ ATL" component.
* **Linux** voice recording uses `parecord` and `ffmpeg`, and playback uses GStreamer (`gst-plugins-good`).
* **Android** updates over an installed APK need the same signing key. Put `storeFile`, `storePassword`, `keyAlias` and `keyPassword` in `android/key.properties` (ignored by git); without it, release builds use the debug key.

</details>

## Tests

```bash
flutter analyze
flutter test
```

More than 640 tests cover encryption, peer-to-peer delivery, device sync, servers, calls, updates and the UI. An end-to-end suite (`flutter test --run-skipped --tags e2e`) runs the app against a real NullPeer server.

## Updates

NullPeer updates itself on every platform, without app stores:

* **Small fixes** on Android and Linux replace only the app's compiled code. They download in the background and apply on the next start; if a fix fails to start twice, the app throws it away and keeps running the previous version.
* **Full updates** install a new APK on Android, swap the app folder on Linux, run the installer on Windows and macOS, and reload the page on the web.

Every change merged into `main` is tested, built and shipped on its own. The pipeline looks at what changed and picks a small fix or a full update. See [RELEASING.md](RELEASING.md).

## Contributing

Ideas, bug reports, translations and pull requests are very welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before you start: open an issue to talk about bigger changes, keep the tests green, and remember that NullPeer never stores conversations on a server.

## License

The code is open to read, learn from and improve, but it is **source-available, not a free-for-all**. It is published under the [PolyForm Shield License 1.0.0](LICENSE.md).

| ✅ You can | ❌ You can't |
|-----------|-------------|
| Read and study the code | Use it to build or run a competing messenger, chat, calling or community app or service, paid or free |
| Run it and change it for yourself | Publish a clone or a rebranded copy of NullPeer |
| Use parts of it in projects that don't compete with NullPeer | Use the NullPeer name, logo or icon for your own version |
| Fork it to send pull requests and help the project grow | Remove the copyright and license notices |

The NullPeer name and logo are covered separately in [TRADEMARKS.md](TRADEMARKS.md). If you're unsure whether your use is allowed, open an issue and ask.

## Support

If NullPeer was useful or fun to explore, [a coffee](https://buymeacoffee.com/llocus) is always appreciated. Thanks! ☕
