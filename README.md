# venera-v
[![flutter](https://img.shields.io/badge/flutter-3.41.4-blue)](https://flutter.dev/)
[![License](https://img.shields.io/github/license/gallhall/venera-v)](https://github.com/gallhall/venera-v/blob/master/LICENSE)
[![Download](https://img.shields.io/github/v/release/gallhall/venera-v)](https://github.com/gallhall/venera-v/releases)

English | [简体中文](README.zh-CN.md)

A cross-platform comic reader and video player with local imports, online reading and streaming, offline downloads, and WebDAV sync across devices.

venera-v is a fork of [venera](https://github.com/venera-app/venera), which is no longer maintained.
It keeps everything venera does and adds video playback and anime library management.

[Download the latest release](https://github.com/gallhall/venera-v/releases/latest) · [Quick start](#quick-start) · [Build from source](#build-from-source)

## Features
- Read local comics
- Use JavaScript to create comic sources
- Read comics from network sources
- Manage favorite comics
- Download comics
- View comments, tags, and other information of comics if the source supports
- Login to comment, rate, and other operations if the source supports

### Video (venera-v only)
- Video sources: comic sources with `mediaType = "video"`, plus `video.loadPlayInfo` for playback
- Use [Kazumi](https://github.com/Predidit/Kazumi) anime rules and [Animeko](https://github.com/creamycake-anime/animeko-subs) subscriptions as video sources, see [Kazumi Rules](doc/kazumi_rules.md)
- Video player with episodes, fullscreen, gestures, lock, skips and remembered settings; switch sources and lines inside the player, and switch automatically when one fails
- Playback history and resume from the saved position
- Download episodes (including DASH streams) in a chosen quality, play them offline, and export them as files
- Import local videos and subtitles
- Find streams by opening the web page of a video
- Playback with media_kit on every platform

### Reading records (venera-v only)
- Watch later: add comics and anime to a watch-later list; they leave it once you start reading or watching
- Reading and watching statistics: time, charts and rankings for today, this week, this month and all time
- History search: find entries by title or by id, filtered by comics or anime

### Anime (venera-v only)
- [Bangumi](https://bgm.tv): find anime by subject, airing schedule, collections, and sync of watched episodes
- BT: play torrents while they download from RSS sources such as Mikan and Nyaa, with preferred release groups, resolution and subtitles; download them too
- Danmaku: Bilibili first, [DanDanPlay](https://www.dandanplay.com) as fallback
- Bangumi comments of the subject and of each episode, in the player
- [Anime4K](https://github.com/bloc97/Anime4K) upscaling, with presets for phones that step down when frames drop or the device is hot
- Styled ASS/SSA subtitles, and a CJK font on every platform
- Cache management by anime and episode

## Quick start

### Import local media
Choose **Import** on the home screen's Local card or in the **Local** toolbar. The import button stays visible even when the library is empty. The download button next to it opens the download manager.

| Category | Import options |
|---|---|
| Comics | A single comic, multiple comics, one archive, multiple archives |
| Video | Video files, a video folder |
| Other imports | EhViewer downloads, restore local downloads |

### Download anime and find episodes
1. Open an anime's details, choose **Download**, and select an episode that isn't cached yet.
2. On the **Data sources** screen, choose **BT resources** or **Online**. A match for the current playback source and title appears first with a **Playing** badge. Retry failed sources at the bottom of the list.
3. To switch episodes, select the episode number below the search field. Lists with 12 or more options have their own search field. Enter an episode number or title, or clear the field to return to your selection.

On desktop, press `Ctrl + F` or `Command + F` on macOS to focus the list's search field again. Press Enter to select a single match. In context menus, use ↑ / ↓ to move, Home / End to jump to the first or last item, Enter to confirm, and Esc to close.

### Sync devices with WebDAV
Open **Settings → APP → Data Sync** on each device and configure the same WebDAV directory. Open **Two-way Sync** and choose **Sync now**. This screen shows the sync status and the last sync time. Enable **Automatic sync** to sync periodically while the app is in the foreground.

Open **Advanced management** to resolve conflicts, review possible deletions, view logs, or manage devices, sync archives, and restore points.

**Restoring a full backup replaces local data.** Use **Two-way Sync** to merge records across devices.

## Download
[Download the latest release](https://github.com/gallhall/venera-v/releases/latest) or browse [previous releases](https://github.com/gallhall/venera-v/releases).

| Platform | File |
|---|---|
| Android | `.apk` (choose the universal build if unsure of the device architecture) |
| iOS | `.ipa` (requires signing before installation) |
| Windows | `.exe` installer or `.zip` archive |
| macOS | `.dmg` |
| Linux | `.deb` (x64 or arm64) or `.pkg.tar.zst` for Arch Linux |

venera-v installs as its own app (`com.github.gallhall.venerav` on Android), so it can be installed next to venera.

## Links
- [Releases](https://github.com/gallhall/venera-v/releases): installers of every version
- [venerav-configs](https://github.com/gallhall/venerav-configs): the source list venera-v uses by default
- [Telegram channel](https://t.me/VeneraV_Updates): release announcements
- [venera](https://github.com/venera-app/venera): the project venera-v is based on

## Build from source
1. Clone the repository
2. Install flutter, see [flutter.dev](https://flutter.dev/docs/get-started/install)
3. Install rust, see [rustup.rs](https://rustup.rs/)
4. Build for your platform: e.g. `flutter build apk`

Publishing a GitHub Release runs the `Build ALL` workflow, which builds every platform and uploads the installers to that release.

## Create a new comic source
See [Comic Source](doc/comic_source.md)

## Create a new video source
See [Video Source](doc/video_source.md). [demo_video.js](doc/demo_video.js) is a complete example that plays public test streams.

## Thanks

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

## Headless Mode
See [Headless Doc](doc/headless_doc.md)

## Disclaimer
- venera-v is a free, open-source client for learning and personal use. The project does not host or provide any comics, videos, torrents, subtitles or other content.
- Everything shown in the app comes from sources the user adds or chooses (comic and video sources, rules, RSS feeds, BT swarms) and from third-party services. The copyright of that content belongs to its owners. venera-v does not check, endorse or take responsibility for it.
- Users are responsible for what they access, download and share, and for complying with the laws of their country or region and the terms of the services they use. BT downloads also upload to other peers while they run.
- venera-v is not affiliated with Bangumi, DanDanPlay, Bilibili, Kazumi, Animeko or any source it can use.
- The software is provided "as is", without warranty of any kind, under the [GPL-3.0 License](LICENSE). The authors are not liable for any loss or damage arising from its use.
