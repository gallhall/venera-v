# Venera-V Cloudflare Worker 加速下载

用 Cloudflare Worker 给 `gallhall/venera-v` 的 GitHub Release 套一层加速下载链接（`https://github.ggmorning.top`），**无需 R2、无需绑卡、无需本机中转，发版也不用额外上传**。

## 提供的路径

- `GET /releases/download/vX.Y.Z/<文件名>`：反代并缓存 GitHub Release 安装包（自动跟随 302、支持 `Range` 断点续传、忽略查询参数防刷缓存、原生保留 `+` 号）
- `GET /update.json`：直接读取 GitHub 最新正式版的 `update.json` 附件，跳过 Worker 缓存并返回 `Cache-Control: no-store`
- 其他路径（包括 `/`）一律返回 `404`（非 `GET`/`HEAD` 返回 `405`），不会跳转网页，也不会变成通用 GitHub 代理。

`github.ggmorning.top` 继续使用站点防护并支持应用更新清单和安装包。`workers.dev` 支持应用更新清单和以下源仓库路径，不能下载安装包。

## 源仓库

`sources.ggmorning.top` 仅提供以下路径，GitHub 上游固定为 `gallhall/venerav-configs`。

- `/sources/index.json` 读取 `source-index` 预发布附件，不缓存。源仓库工作流在 main 变更和上游同步后生成索引。
- `/sources/<40 位提交号>/<文件名>.js` 和同目录的 `animeko_bt.json` 按提交号长期缓存。客户端用索引中的 SHA-256 核对脚本。

## GitHub Actions 变量

在仓库 **Settings → Secrets and variables → Actions → Variables** 添加：

| 名称 | 值 |
|---|---|
| `UPDATE_MIRROR_URL` | `https://github.ggmorning.top` |
| `UPDATE_METADATA_URL` | Worker 的 HTTPS 地址（不含路径或末尾斜杠），供客户端并行检查和构建机验证，未配置时构建机验证自定义域名 |

> Gitee 镜像只同步纯文本发行说明与 GitHub 仓库下载链接，不再上传安装包。

正式版需包含 Windows x64 安装包和便携 ZIP。Windows ARM64 通过打包和启动测试后，两个附件一起发布。发布任务按 `.github/scripts/check_release_assets.sh` 检查附件是否齐全，上传后校验包名、下载地址、大小和 SHA-256，再附加只包含安装包的 `update.json`。同标签重跑时复用相同清单，内容不一致时停止，避免覆盖。仓库根目录的副本继续供旧客户端使用。

发布新版本时先使用 `gh release create ... --latest=false` 保留上一版更新入口。工作流回读并核对清单后才将新版本设为最新版，随后推送 `release/metadata-vX.Y.Z` 分支。发布人需为该分支创建并合并到 master 的 PR，内容为版本号和兼容清单。若等待超时，合并后重跑发布清单任务即可。

可在 GitHub Actions 的 Build ALL 中选择 `verify-updates`。该任务从构建机比对最新正式版 API、清单附件和已配置的镜像，不重新打包、上传或刷新缓存。

## 部署 / 更新 Worker

```bash
cd cloudflare/release-worker
npx wrangler deploy
```

或在 Cloudflare 控制台将 [src/index.js](./src/index.js) 内容粘贴到 `venera-v-release-mirror` Worker 并绑定自定义域名 `github.ggmorning.top`。
