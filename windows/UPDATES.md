# Windows 安装界面

在项目根目录执行 `python windows/build.py`，ARM64 主机使用
`python windows/build_arm64.py`。使用带简体中文语言文件的 Inno Setup 7。
可以通过 `ISCC` 指定编译器路径。

Windows ARM64 使用 Flutter 3.44.0 和原生 ARM64 Dart，其他平台沿用
`pubspec.yaml` 中的版本。打包时校验主程序、DLL 和 Dart AOT 的架构及必要资源。
GitHub 的 Build ALL 工作流会实际安装和解压两种包，等待 Flutter 首帧及窗口响应，
并检查卸载登记与用户文件。Windows ARM64 仅供构建测试，不上传安装包或 ZIP，
不自动提示更新。它使用独立的安装登记、默认目录、快捷方式和应用数据目录
（venera-v-arm64-test）。Windows 正式版只发布 x64 的两种包。

PR 任务校验 3.8.1 正式 x64 安装包和 ZIP 的 SHA-256，验证旧版升级。
ARM64 机器还验证测试版和正式 x64 并存、升级及卸载测试版后原版仍可用，
并检查测试版不会清理 x64 的缓存、待安装任务和页面恢复记录。
当仓库仍为 3.8.1 时，仅在 Windows PR 构建中使用 3.8.2 作为升级目标版本。
PR 的 Windows 安装包和 ZIP 仅在测试机上使用，不上传为构建产物。
便携测试单独启动正式 ZIP，再用当前源码构建的 3.8.1 测试入口调用原有
`restartPortable`，验证重启、文件内容和目录。x64 直接使用正式 ZIP 中的更新助手。
测试入口只编进旧版样本，样本不上传。两种架构都按 3.8.1 的标准目录名
Venera-V-版本号-windows 验证自动改名，其他自定义目录名保持原样。

`build.iss` 定义安装范围、文件、快捷方式和完成后启动。语言和安装范围由 Inno
原生对话框选择。`installer_ui.iss` 使用原生按钮、目录输入框和进度条。
可以用 Tab 切换焦点，空格或回车操作按钮，Esc 取消安装。
首次安装默认勾选两种快捷方式。覆盖安装时，界面读取 Inno 保存的选择。
只有用户在界面中更改选项时才覆盖对应任务。取消勾选不会删除已有快捷方式。
交互安装传入 `/TASKS`、`/MERGETASKS` 或 `/LOADINF` 时，由 Inno 原生任务页
显示并确认实际选项。静默安装沿用 Inno 的参数处理。
文件占用和重启提示使用 Inno 原生页面。

沿用 3.8.1 的目录布局。安装中断后，已经覆盖的文件可能比系统登记的版本新，
请关闭占用程序后重新运行同一安装包。便携 ZIP 单独包含更新助手。
两种包都按构建清单取文件。覆盖更新不会扫描或删除清单外的旧 DLL 和用户文件。

在 Windows 上运行 `python -B windows/test_installer.py` 和
`python -B windows/test_portable_update.py` 验证两个包。交互桌面可设置
`VENERA_TEST_UI=1` 运行前者，测试原生目录选择、快捷方式和取消。
