<div align="center">

<img src="assets/app_icon.png" width="84" alt="Venera-V">

<h1>Venera-V</h1>

<strong>漫画与番剧，收进同一个书库</strong><br>
漫画接着上次那一页读，番剧从上次暂停的地方继续播。

简体中文 | [English](README.en.md)

[![最新版本](https://img.shields.io/github/v/release/gallhall/venera-v?label=release&color=485bd8)](https://github.com/gallhall/venera-v/releases/latest)
[![累计下载](https://img.shields.io/github/downloads/gallhall/venera-v/total?color=087970)](https://github.com/gallhall/venera-v/releases)
[![Stars](https://img.shields.io/github/stars/gallhall/venera-v?color=b86a15)](https://github.com/gallhall/venera-v/stargazers)
[![发布构建](https://img.shields.io/github/actions/workflow/status/gallhall/venera-v/main.yml?event=release&label=build)](https://github.com/gallhall/venera-v/actions/workflows/main.yml)
[![GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-7553bd)](LICENSE)

**[下载最新版](https://github.com/gallhall/venera-v/releases/latest)** · [快速上手](#快速上手) · [更新日志](https://github.com/gallhall/venera-v/releases) · [Telegram](https://t.me/VeneraV_Updates)

Android · iOS · Windows · macOS · Linux

<a href="doc/readme/zh-series.png"><img src="doc/readme/zh-series.png" alt="《葬送的芙莉莲》片头曲《勇者》播放画面与动画主题曲列表" width="100%"></a>

</div>

## 主要功能

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="doc/readme/book-open.svg" width="22" height="22" align="top" alt=""> <strong>漫画阅读</strong><br>
      导入本地漫画或连接漫画源。收藏作品、下载章节，稍后从上次阅读的位置继续。
    </td>
    <td width="50%" valign="top">
      <img src="doc/readme/play-circle.svg" width="22" height="24" align="top" alt=""> <strong>番剧与播放</strong><br>
      用 Bangumi 查放送表、同步追番进度。在播放器中选集、切换线路，线路失效时自动换源。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="doc/readme/chat-centered-text.svg" width="22" height="22" align="top" alt=""> <strong>弹幕与字幕</strong><br>
      加载哔哩哔哩或弹弹play 弹幕，查看单集评论，也能为本地视频加载 ASS/SSA 特效字幕。
    </td>
    <td width="50%" valign="top">
      <img src="doc/readme/sparkle.svg" width="22" height="24" align="top" alt=""> <strong>画质与离线</strong><br>
      开启 Anime4K 超分，或按画质下载剧集离线观看。支持 DASH 下载、视频导出和 BT 边下边播。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="doc/readme/cloud.svg" width="22" height="24" align="top" alt=""> <strong>多设备同步</strong><br>
      通过 WebDAV 合并多台设备的记录。查看同步日志，处理冲突，管理恢复点。
    </td>
    <td width="50%" valign="top">
      <img src="doc/readme/chart-bar.svg" width="22" height="24" align="top" alt=""> <strong>记录与统计</strong><br>
      用标题或 ID 查找历史记录。分开查看漫画和番剧的时长、趋势与排行。
    </td>
  </tr>
</table>

<details>
<summary>更多播放与书库功能</summary>

- **追番与稍后看**　从 Bangumi 收藏和放送表找番。加入「稍后看」的作品会在开始阅读或播放后自动移出。
- **播放与缓存**　支持全屏手势、锁定、快进快退和网页视频探测。缓存可按番剧或单集管理。
- **RSS 订阅**　可从蜜柑计划、Nyaa 等来源获取 BT 资源，按字幕组、分辨率和字幕偏好筛选。
- **显示效果**　各平台内置中日韩字体。手机使用 Anime4K 时，发热或掉帧会触发自动降档。

</details>

## 界面预览

在 Windows 首页接着读《堀与宫村》，或从历史记录回到上次读过的作品。点击截图可查看原图。

<a href="doc/readme/zh-home.png"><img src="doc/readme/zh-home.png" alt="Windows 首页与最近阅读" width="100%"></a>

从左到右依次为 Android 书库、Windows 窄窗口阅读器和 Android 阅读统计。

<p align="center">
  <a href="doc/readme/zh-books.png"><img src="doc/readme/zh-books.png" alt="Android 本地书库" width="32.4%"></a>
  <a href="doc/readme/zh-page.png"><img src="doc/readme/zh-page.png" alt="《堀与宫村》彩色四格原稿" width="31.4%"></a>
  <a href="doc/readme/zh-time.png"><img src="doc/readme/zh-time.png" alt="每周阅读时长与作品排行" width="32.4%"></a>
</p>

<details>
<summary>查看发现页、视频播放与外观设置</summary>

<a href="doc/readme/zh-discover.png"><img src="doc/readme/zh-discover.png" alt="发现页中的网络漫画" width="100%"></a>

<a href="doc/readme/zh-spy.png"><img src="doc/readme/zh-spy.png" alt="《间谍过家家》片头曲《Mixed Nuts》与播放控制栏" width="100%"></a>

<a href="doc/readme/zh-theme.png"><img src="doc/readme/zh-theme.png" alt="Windows 深色模式与主题配色" width="100%"></a>

</details>

截图来自 Windows 客户端和 Android 模拟器。漫画内页取自 HERO 的[《堀与宫村》](https://dka-hero.me/hm001_030/pict_com_004.html)，播放器展示[《葬送的芙莉莲》](https://frieren-anime.jp/)和[《间谍过家家》](https://spy-family.net/)的片头。书目、播放列表、弹幕和阅读记录均为演示数据，不随应用提供。

## 下载与安装

[下载最新版](https://github.com/gallhall/venera-v/releases/latest) 或查看[历史版本](https://github.com/gallhall/venera-v/releases)。

| 平台 | 文件 |
|---|---|
| Android | `.apk`，不确定设备架构时选择通用版 |
| iOS | `.ipa`，需自行签名安装 |
| Windows | `.exe` 安装包或 `.zip` 压缩包 |
| macOS | `.dmg` |
| Linux | `.deb`（x64、arm64）或 Arch 的 `.pkg.tar.zst` |

Android 包名为 `com.github.gallhall.venerav`，可以和原版 Venera 同时安装。

## 快速上手

第一次打开时没有内置作品。你可以先导入本地文件，也可以在「漫画源」中添加自己的来源。

### 导入本地作品
在首页的本地卡片或「本地」页面点击「导入」。即使还没有作品，工具栏也会显示导入按钮。旁边的下载按钮直接打开下载管理。

| 分类 | 导入方式 |
|---|---|
| 漫画 | 单部漫画、多部漫画、单个压缩包、多个压缩包 |
| 视频 | 视频文件、视频文件夹 |
| 其他导入 | EhViewer 下载、恢复本地下载 |

### 添加在线来源

在「漫画源」里安装 JavaScript 源、[Kazumi 规则](doc/kazumi_rules.md) 或 [Animeko 订阅](https://github.com/creamycake-anime/animeko-subs)。支持的登录、评论和评分功能取决于来源。

### 下载番剧与查找剧集
1. 打开番剧详情，点击「下载」，选择尚未缓存的剧集。
2. 在「数据源」页面选择「BT 资源」或「在线」。在线列表会将匹配的当前播放项置顶并标注「播放中」。加载失败的来源可在列表底部重试。
3. 想换一集时，点击搜索框下方的集数按钮。选项达到 12 个时，可以在弹出的列表里输入集数或名称。清空搜索会回到原选项。

<details>
<summary>桌面快捷键</summary>

在桌面端，按 `Ctrl + F`（macOS 上也可按 `Command + F`）可重新聚焦列表的搜索框。只有一个匹配项时，按回车即可选中。在右键菜单中，可用 ↑ / ↓ 移动、Home / End 跳到首尾、Enter 确认、Esc 关闭。

</details>

### 使用 WebDAV 同步多台设备
在各设备上打开「设置 → 应用 → 数据同步」，填写同一个 WebDAV 同步目录的连接信息。进入「双向同步」后点击「立即同步」，可查看同步状态和上次同步时间。开启「自动同步」后，应用在前台时会定期同步。

需要处理冲突、确认疑似删除的记录或查看同步日志时，打开「高级管理」。这里也可以管理设备、同步存档和恢复点。

> **恢复完整备份会替换本机数据。** 日常合并多台设备的记录请使用「双向同步」。

## 与原版 Venera 的区别

Venera-V 基于已停止维护的 [Venera](https://github.com/venera-app/venera)。

| 使用场景 | [原版 Venera](https://github.com/venera-app/venera#features) | Venera-V |
|---|---|---|
| 阅读漫画 | 本地和在线阅读、收藏、下载 | 保留这些功能，增加阅读时长统计 |
| 观看番剧 | 未列出 | 播放器、弹幕、字幕、Anime4K |
| 追番与下载 | 未列出 | Bangumi 进度同步、RSS 订阅、BT 边下边播 |

## 开发与文档

[默认源列表](https://github.com/gallhall/venerav-configs) · [本地导入](doc/import_comic.md) · [JavaScript API](doc/js_api.md) · [Headless](doc/headless_doc.md)

<details>
<summary>从源码构建与编写自定义源</summary>

### 从源码构建
1. 克隆本仓库
2. 安装 Flutter，见 [flutter.dev](https://flutter.dev/docs/get-started/install)
3. 安装 Rust，见 [rustup.rs](https://rustup.rs/)
4. 构建对应平台，例如 `flutter build apk`

在 GitHub 上发布 Release 会运行 `Build ALL` 工作流，构建所有平台并把安装包上传到这个 Release。

### 编写漫画源
见 [Comic Source](doc/comic_source.md)

### 编写视频源
视频源使用 `mediaType = "video"`，通过 `video.loadPlayInfo` 提供播放地址。见 [Video Source](doc/video_source.md)。[demo_video.js](doc/demo_video.js) 是一个完整的示例，播放的是公开的测试视频流。

</details>

<details>
<summary>致谢与开源项目</summary>

### venera
本项目基于 [wgh136](https://github.com/wgh136) 及其贡献者的 [venera](https://github.com/venera-app/venera)。

### 标签翻译
[EhTagTranslation](https://github.com/EhTagTranslation/Database)

漫画标签的中文翻译来自这个项目。

### Kazumi
[Kazumi](https://github.com/Predidit/Kazumi) 和 [KazumiRules](https://github.com/Predidit/KazumiRules)

venera-v 支持 Kazumi 的动漫规则格式。

### Animeko
[Animeko](https://github.com/open-ani/animeko) 和 [animeko-subs](https://github.com/creamycake-anime/animeko-subs)

venera-v 支持 Animeko 的订阅源，BT 和 RSS 播放参考了 Animeko 的做法。

### 其他
- [Bangumi](https://bgm.tv)：条目、剧集、收藏和评论
- [弹弹play](https://www.dandanplay.com) 和哔哩哔哩：弹幕
- [Anime4K](https://github.com/bloc97/Anime4K)：超分着色器
- [media_kit](https://github.com/media-kit/media-kit)：播放
- [dtorrent_task_v2](https://github.com/atlet99/dtorrent_task_v2)、[rhttp](https://codeberg.org/Tienisto/rhttp)、[tray_manager](https://github.com/leanflutter/tray_manager) 和 [connectivity_plus](https://github.com/fluttercommunity/plus_plugins)：修改后放在 `packages/` 中
- [Phosphor Icons](https://github.com/phosphor-icons/core) · [MIT](doc/readme/Phosphor-LICENSE.txt)

</details>

## 免责声明
- venera-v 是免费、开源的客户端，仅供学习和个人使用。本项目不托管、也不提供任何漫画、视频、种子、字幕或其他内容。
- 应用中显示的所有内容都来自用户自行添加或选择的来源（漫画源、视频源、规则、RSS 订阅、BT 网络）以及第三方服务，其版权归原权利人所有。venera-v 不对这些内容进行审核、背书，也不承担任何责任。
- 用户应对自己访问、下载和分享的内容负责，并遵守所在国家或地区的法律以及所用服务的条款。BT 下载在进行时也会向其他用户上传数据。
- venera-v 与 Bangumi、弹弹play、哔哩哔哩、Kazumi、Animeko 及其可使用的任何来源均无关联。
- 本软件按"原样"提供，不附带任何形式的担保，依据 [GPL-3.0 许可证](LICENSE) 发布。作者不对因使用本软件造成的任何损失或损害负责。
