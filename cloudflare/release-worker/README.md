# Venera-V Cloudflare Worker 加速下载

用 Cloudflare Worker 给 `gallhall/venera-v` 的 GitHub Release 套一层加速下载链接（`https://github.ggmorning.top`），**无需 R2、无需绑卡、无需本机中转，发版也不用额外上传**。

## 提供的路径

- `GET /releases/download/vX.Y.Z/<文件名>`：反代并缓存 GitHub Release 安装包（自动跟随 302、支持 `Range` 断点续传、忽略查询参数防刷缓存、原生保留 `+` 号）
- `GET /update.json`：直接读取 GitHub 最新正式版的 `update.json` 附件，跳过 Worker 缓存并返回 `Cache-Control: no-store`
- 其他路径（包括 `/`）一律返回 `404`（非 `GET`/`HEAD` 返回 `405`），不会跳转网页，也不会变成通用 GitHub 代理。

## GitHub Actions 变量

在仓库 **Settings → Secrets and variables → Actions → Variables** 添加：

| 名称 | 值 |
|---|---|
| `UPDATE_MIRROR_URL` | `https://github.ggmorning.top` |

> Gitee 镜像只同步纯文本发行说明与 GitHub 仓库下载链接，不再上传安装包。

## 部署 / 更新 Worker

```bash
cd cloudflare/release-worker
npx wrangler deploy
```

或在 Cloudflare 控制台将 [src/index.js](./src/index.js) 内容粘贴到 `venera-v-release-mirror` Worker 并绑定自定义域名 `github.ggmorning.top`。
