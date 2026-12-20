<div align="center">

<img src="assets/app_icon.png" width="84" alt="Venera-V">

<h1>Venera-V</h1>

<strong>Read comics and follow anime in one library</strong><br>
Resume a chapter or an episode right where you left off.

[简体中文](README.md) | English

[![Latest release](https://img.shields.io/github/v/release/gallhall/venera-v?label=release&color=485bd8)](https://github.com/gallhall/venera-v/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/gallhall/venera-v/total?color=087970)](https://github.com/gallhall/venera-v/releases)
[![Stars](https://img.shields.io/github/stars/gallhall/venera-v?color=b86a15)](https://github.com/gallhall/venera-v/stargazers)
[![Release build](https://img.shields.io/github/actions/workflow/status/gallhall/venera-v/main.yml?event=release&label=build)](https://github.com/gallhall/venera-v/actions/workflows/main.yml)
[![GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-7553bd)](LICENSE)

**[Download](https://github.com/gallhall/venera-v/releases/latest)** · [Quick start](#quick-start) · [Releases](https://github.com/gallhall/venera-v/releases) · [Telegram](https://t.me/VeneraV_Updates)

Android · iOS · Windows · macOS · Linux

<a href="doc/readme/en-series.png"><img src="doc/readme/en-series.png" alt="Playing The Brave from Frieren with the anime theme song playlist open" width="100%"></a>

</div>

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="doc/readme/book-open.svg" width="22" height="22" align="top" alt=""> <strong>Read comics</strong><br>
      Import your comics or add a source. Save favorites, download chapters and resume on the last page you read.
    </td>
    <td width="50%" valign="top">
      <img src="doc/readme/play-circle.svg" width="22" height="24" align="top" alt=""> <strong>Follow anime</strong><br>
      Browse the Bangumi calendar, sync watched episodes and switch streams in the player. If a stream fails, the player tries another source.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="doc/readme/chat-centered-text.svg" width="22" height="22" align="top" alt=""> <strong>Danmaku and subtitles</strong><br>
      Load danmaku from Bilibili or DanDanPlay, read episode comments and use styled ASS/SSA subtitles with local videos.
    </td>
    <td width="50%" valign="top">
      <img src="doc/readme/sparkle.svg" width="22" height="24" align="top" alt=""> <strong>Quality and downloads</strong><br>
      Upscale with Anime4K or choose a quality for offline playback. Download DASH streams, export video files or play torrents as they download.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="doc/readme/cloud.svg" width="22" height="24" align="top" alt=""> <strong>Sync across devices</strong><br>
      Merge records across devices with WebDAV. Review sync logs, resolve conflicts and manage restore points.
    </td>
    <td width="50%" valign="top">
      <img src="doc/readme/chart-bar.svg" width="22" height="24" align="top" alt=""> <strong>History and statistics</strong><br>
      Find past titles by name or ID. Compare time, trends and rankings for comics and anime separately.
    </td>
  </tr>
</table>

<details>
<summary>More player and library features</summary>

- **Watch later**　Browse Bangumi collections and airing schedules. Starting a comic or an episode removes it from Watch Later.
- **Playback and cache**　Use fullscreen gestures, lock the controls, skip ahead or back, and detect streams on web pages. Manage the cache by series or episode.
- **RSS feeds**　Filter torrents from Mikan, Nyaa and other feeds by release group, resolution and subtitle preferences.
- **Display**　All platforms include a CJK font. On phones, Anime4K can lower its preset when the device gets hot or drops frames.

</details>

## Screenshots

Continue reading Hori-san and Miyamura-kun from Home on Windows, or pick another title from your history. Select any image to see it at full size.

<a href="doc/readme/en-home.png"><img src="doc/readme/en-home.png" alt="Windows Home and recent titles" width="100%"></a>

From left to right, the Android library, the Windows reader in a narrow window and Android reading statistics.

<p align="center">
  <a href="doc/readme/en-books.png"><img src="doc/readme/en-books.png" alt="Local library on Android" width="32.4%"></a>
  <a href="doc/readme/en-page.png"><img src="doc/readme/en-page.png" alt="A color comic strip from Hori-san and Miyamura-kun" width="31.4%"></a>
  <a href="doc/readme/en-time.png"><img src="doc/readme/en-time.png" alt="Weekly reading time and top titles" width="32.4%"></a>
</p>

<details>
<summary>Explore, video playback and appearance settings</summary>

<a href="doc/readme/en-discover.png"><img src="doc/readme/en-discover.png" alt="Web manga in Explore" width="100%"></a>

<a href="doc/readme/en-spy.png"><img src="doc/readme/en-spy.png" alt="SPY×FAMILY opening theme Mixed Nuts with playback controls" width="100%"></a>

<a href="doc/readme/en-theme.png"><img src="doc/readme/en-theme.png" alt="Dark mode and theme colors on Windows" width="100%"></a>

</details>

Captured on Windows and an Android emulator. The reader shows [Hori-san and Miyamura-kun by HERO](https://dka-hero.me/hm001_030/pict_com_004.html). The player shows the opening sequences of [Frieren: Beyond Journey’s End](https://frieren-anime.jp/) and [SPY×FAMILY](https://spy-family.net/). The library, playlist, danmaku and reading history are examples and are not bundled with the app.

## Download and install

[Download the latest release](https://github.com/gallhall/venera-v/releases/latest) or browse [previous releases](https://github.com/gallhall/venera-v/releases).

| Platform | File |
|---|---|
| Android | `.apk` (choose the universal build if unsure of the device architecture) |
| iOS | `.ipa` (requires signing before installation) |
| Windows | `.exe` installer or `.zip` archive |
| macOS | `.dmg` |
| Linux | `.deb` (x64 or arm64) or `.pkg.tar.zst` for Arch Linux |

Venera-V can be installed alongside Venera. Its Android package name is `com.github.gallhall.venerav`.

## Quick start

Venera-V comes without a content library. Start with your own files or add a source under **Comic Source**.

### Import local media
Choose **Import** on the home screen's Local card or in the **Local** toolbar. The import button stays visible even when the library is empty. The download button next to it opens the download manager.

| Category | Import options |
|---|---|
| Comics | A single comic, multiple comics, one archive, multiple archives |
| Video | Video files, a video folder |
| Other imports | EhViewer downloads, restore local downloads |

### Add an online source

Open **Comic Source** to install a JavaScript source, [Kazumi rules](doc/kazumi_rules.md) or [Animeko subscriptions](https://github.com/creamycake-anime/animeko-subs). Sign-in, comments and ratings depend on the source.

### Download anime and find episodes
1. Open an anime's details, choose **Download**, and select an episode that isn't cached yet.
2. On the **Data sources** screen, choose **BT resources** or **Online**. A match for the current playback source and title appears first with a **Playing** badge. Retry failed sources at the bottom of the list.
3. To switch episodes, select the episode number below the search field. Lists with 12 or more options have their own search field. Enter an episode number or title, or clear the field to return to your selection.

<details>
<summary>Desktop shortcuts</summary>

On desktop, press `Ctrl + F` or `Command + F` on macOS to focus the list's search field again. Press Enter to select a single match. In context menus, use ↑ / ↓ to move, Home / End to jump to the first or last item, Enter to confirm, and Esc to close.

</details>

### Sync devices with WebDAV
Open **Settings → APP → Data Sync** on each device and configure the same WebDAV directory. Open **Two-way Sync** and choose **Sync now**. This screen shows the sync status and the last sync time. Enable **Automatic sync** to sync periodically while the app is in the foreground.

Open **Advanced management** to resolve conflicts, review possible deletions, view logs, or manage devices, sync archives, and restore points.

> **Restoring a full backup replaces local data.** Use **Two-way Sync** to merge records across devices.

## How Venera-V compares with Venera

Venera-V is a fork of [Venera](https://github.com/venera-app/venera), which is no longer maintained.

| Use case | [Original Venera](https://github.com/venera-app/venera#features) | Venera-V |
|---|---|---|
| Comics | Local and online reading, favorites and downloads | All of these plus reading time statistics |
| Video | Not listed | Player, danmaku, subtitles and Anime4K |
| Following series | Not listed | Bangumi progress sync, RSS subscriptions and torrent playback |

## Development and documentation

[Default source list](https://github.com/gallhall/venerav-configs) · [Local imports](doc/import_comic.md) · [JavaScript API](doc/js_api.md) · [Headless](doc/headless_doc.md)

<details>
<summary>Build from source and write custom sources</summary>

### Build from source
1. Clone the repository
2. Install Flutter, see [flutter.dev](https://flutter.dev/docs/get-started/install)
3. Install Rust, see [rustup.rs](https://rustup.rs/)
4. Build for your platform: e.g. `flutter build apk`

Publishing a GitHub Release runs the `Build ALL` workflow, which builds every platform and uploads the installers to that release.

### Create a new comic source
See [Comic Source](doc/comic_source.md)

### Create a new video source
Use `mediaType = "video"` and supply playback URLs through `video.loadPlayInfo`. See [Video Source](doc/video_source.md). [demo_video.js](doc/demo_video.js) is a complete example that plays public test streams.

</details>

<details>
<summary>Credits and open source projects</summary>

### venera
[venera](https://github.com/venera-app/venera) by [wgh136](https://github.com/wgh136) and its contributors, which this project is built on.

### Tags Translation
[EhTagTranslation](https://github.com/EhTagTranslation/Database)

The Chinese translation of the manga tags is from this project.

### Kazumi
[Kazumi](https://github.com/Predidit/Kazumi) and [KazumiRules](https://github.com/Predidit/KazumiRules)

venera-v reads the anime rule format of Kazumi.

### Animeko
[Animeko](https://github.com/open-ani/animeko) and [animeko-subs](https://github.com/creamycake-anime/animeko-subs)

venera-v reads Animeko subscription sources, and its BT and RSS playback follows the way Animeko does it.

### Others
- [Bangumi](https://bgm.tv) for subjects, episodes, collections and comments
- [DanDanPlay](https://www.dandanplay.com) and Bilibili for danmaku
- [Anime4K](https://github.com/bloc97/Anime4K) for the upscaling shaders
- [media_kit](https://github.com/media-kit/media-kit) for playback
- [dtorrent_task_v2](https://github.com/atlet99/dtorrent_task_v2), [rhttp](https://codeberg.org/Tienisto/rhttp), [tray_manager](https://github.com/leanflutter/tray_manager) and [connectivity_plus](https://github.com/fluttercommunity/plus_plugins), included in `packages/` with changes
- [Phosphor Icons](https://github.com/phosphor-icons/core) · [MIT](doc/readme/Phosphor-LICENSE.txt)

</details>

## Disclaimer
- venera-v is a free, open-source client for learning and personal use. The project does not host or provide any comics, videos, torrents, subtitles or other content.
- Everything shown in the app comes from sources the user adds or chooses (comic and video sources, rules, RSS feeds, BT swarms) and from third-party services. The copyright of that content belongs to its owners. venera-v does not check, endorse or take responsibility for it.
- Users are responsible for what they access, download and share, and for complying with the laws of their country or region and the terms of the services they use. BT downloads also upload to other peers while they run.
- venera-v is not affiliated with Bangumi, DanDanPlay, Bilibili, Kazumi, Animeko or any source it can use.
- The software is provided "as is", without warranty of any kind, under the [GPL-3.0 License](LICENSE). The authors are not liable for any loss or damage arising from its use.
