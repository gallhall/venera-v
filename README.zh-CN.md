# venera-v
[![flutter](https://img.shields.io/badge/flutter-3.41.4-blue)](https://flutter.dev/)
[![License](https://img.shields.io/github/license/gallhall/venera-v)](https://github.com/gallhall/venera-v/blob/master/LICENSE)
[![Download](https://img.shields.io/github/v/release/gallhall/venera-v)](https://github.com/gallhall/venera-v/releases)

[English](README.md) | 简体中文

跨平台漫画阅读器和视频播放器，支持本地导入、在线阅读与播放、离线下载和 WebDAV 多设备同步。

venera-v 是 [venera](https://github.com/venera-app/venera) 的分支，venera 已停止维护。
venera-v 保留了 venera 的全部功能，并增加了视频播放和番剧管理。

[下载最新版](https://github.com/gallhall/venera-v/releases/latest) · [使用指南](#使用指南) · [从源码构建](#从源码构建)

## 功能
- 阅读本地漫画
- 使用 JavaScript 编写漫画源
- 从网络漫画源阅读漫画
- 管理收藏的漫画
- 下载漫画
- 查看漫画的评论、标签等信息（需漫画源支持）
- 登录后评论、评分等操作（需漫画源支持）

### 视频（venera-v 新增）
- 视频源：`mediaType = "video"` 的漫画源，通过 `video.loadPlayInfo` 提供播放地址
- 把 [Kazumi](https://github.com/Predidit/Kazumi) 的动漫规则和 [Animeko](https://github.com/creamycake-anime/animeko-subs) 的订阅源用作视频源，见 [Kazumi Rules](doc/kazumi_rules.md)
- 视频播放器：选集、全屏、手势、锁定、快进快退，并记住播放设置；在播放器内切换来源和线路，播放失败时自动换源
- 播放历史，从上次的位置继续播放
- 按选择的画质下载剧集（包括 DASH 流），离线播放，并可导出为文件
- 导入本地视频和字幕
- 打开视频网页来查找视频流
- 所有平台均使用 media_kit 播放

### 阅读记录（venera-v 新增）
- 稍后看：把漫画和番剧加入稍后看，开始阅读或播放后自动移出
- 阅读/观看统计：按今天、本周、本月、全部查看时长、图表和排行
- 历史记录搜索：按标题或作品 ID 搜索，可按漫画/番剧筛选

### 看番（venera-v 新增）
- [Bangumi](https://bgm.tv)：按条目找番、放送表、收藏，并同步观看进度
- BT：从蜜柑计划、Nyaa 等 RSS 源边下边播，可设置偏好的字幕组、分辨率和字幕；也可以下载
- 弹幕：B 站弹幕优先，[弹弹play](https://www.dandanplay.com) 备用
- 在播放器里查看 Bangumi 的条目吐槽和单集评论
- [Anime4K](https://github.com/bloc97/Anime4K) 超分，手机有专门的档位，掉帧或发热时自动降档
- ASS/SSA 特效字幕，各平台内置中日韩字体
- 按番剧和剧集管理缓存

## 使用指南

### 导入本地作品
在首页的本地卡片或「本地」页面点击「导入」。即使还没有作品，工具栏也会显示导入按钮。旁边的下载按钮直接打开下载管理。

| 分类 | 导入方式 |
|---|---|
| 漫画 | 单部漫画、多部漫画、单个压缩包、多个压缩包 |
| 视频 | 视频文件、视频文件夹 |
| 其他导入 | EhViewer 下载、恢复本地下载 |

### 下载番剧与查找剧集
1. 打开番剧详情，点击「下载」，选择尚未缓存的剧集。
2. 在「数据源」页面选择「BT 资源」或「在线」。在线列表会将匹配的当前播放项置顶并标注「播放中」。加载失败的来源可在列表底部重试。
3. 想换一集时，点击搜索框下方的集数按钮。选项达到 12 个时，可以在弹出的列表里输入集数或名称。清空搜索会回到原选项。

在桌面端，按 `Ctrl + F`（macOS 上也可按 `Command + F`）可重新聚焦列表的搜索框。只有一个匹配项时，按回车即可选中。在右键菜单中，可用 ↑ / ↓ 移动、Home / End 跳到首尾、Enter 确认、Esc 关闭。

### 使用 WebDAV 同步多台设备
在各设备上打开「设置 → 应用 → 数据同步」，填写同一个 WebDAV 同步目录的连接信息。进入「双向同步」后点击「立即同步」，可查看同步状态和上次同步时间。开启「自动同步」后，应用在前台时会定期同步。

需要处理冲突、确认疑似删除的记录或查看同步日志时，打开「高级管理」。这里也可以管理设备、同步存档和恢复点。

**恢复完整备份会替换本机数据。** 日常合并多台设备的记录请使用「双向同步」。

## 下载
[下载最新版](https://github.com/gallhall/venera-v/releases/latest) 或查看[历史版本](https://github.com/gallhall/venera-v/releases)。

| 平台 | 文件 |
|---|---|
| Android | `.apk`，不确定设备架构时选择通用版 |
| iOS | `.ipa`，需自行签名安装 |
| Windows | `.exe` 安装包或 `.zip` 压缩包 |
| macOS | `.dmg` |
| Linux | `.deb`（x64、arm64）或 Arch 的 `.pkg.tar.zst` |

venera-v 是独立的应用（Android 包名为 `com.github.gallhall.venerav`），可以和 venera 同时安装。

## 相关链接
- [Releases](https://github.com/gallhall/venera-v/releases)：各个版本的安装包
- [venerav-configs](https://github.com/gallhall/venerav-configs)：venera-v 默认使用的漫画源列表
- [Telegram 频道](https://t.me/VeneraV_Updates)：新版本发布通知
- [venera](https://github.com/venera-app/venera)：venera-v 所基于的项目

## 从源码构建
1. 克隆本仓库
2. 安装 flutter，见 [flutter.dev](https://flutter.dev/docs/get-started/install)
3. 安装 rust，见 [rustup.rs](https://rustup.rs/)
4. 构建对应平台，例如 `flutter build apk`

在 GitHub 上发布 Release 会运行 `Build ALL` 工作流，构建所有平台并把安装包上传到这个 Release。

## 编写漫画源
见 [Comic Source](doc/comic_source.md)

## 编写视频源
见 [Video Source](doc/video_source.md)。[demo_video.js](doc/demo_video.js) 是一个完整的示例，播放的是公开的测试视频流。

## 致谢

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

## Headless 模式
见 [Headless Doc](doc/headless_doc.md)

## 免责声明
- venera-v 是免费、开源的客户端，仅供学习和个人使用。本项目不托管、也不提供任何漫画、视频、种子、字幕或其他内容。
- 应用中显示的所有内容都来自用户自行添加或选择的来源（漫画源、视频源、规则、RSS 订阅、BT 网络）以及第三方服务，其版权归原权利人所有。venera-v 不对这些内容进行审核、背书，也不承担任何责任。
- 用户应对自己访问、下载和分享的内容负责，并遵守所在国家或地区的法律以及所用服务的条款。BT 下载在进行时也会向其他用户上传数据。
- venera-v 与 Bangumi、弹弹play、哔哩哔哩、Kazumi、Animeko 及其可使用的任何来源均无关联。
- 本软件按"原样"提供，不附带任何形式的担保，依据 [GPL-3.0 许可证](LICENSE) 发布。作者不对因使用本软件造成的任何损失或损害负责。
