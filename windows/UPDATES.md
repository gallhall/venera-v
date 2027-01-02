# Windows 安装界面

在项目根目录执行 `python windows/build.py`，ARM64 主机使用
`python windows/build_arm64.py`。使用带简体中文语言文件的 Inno Setup 7。
可以通过 `ISCC` 指定编译器路径。

Windows ARM64 使用 Flutter 3.44.0 和原生 ARM64 Dart，其他平台沿用
`pubspec.yaml` 中的版本。打包时校验主程序、DLL 和 Dart AOT 的架构及必要资源。
GitHub 的 Build ALL 工作流会实际安装和解压两种包，等待 Flutter 首帧及窗口响应，
并检查卸载登记与用户文件。PR 和手动测试要求两种架构都通过。正式发布时，
ARM64 失败会跳过该架构的两种附件，其余平台可继续发布。

ARM64 的 PR 测试用同一份 Flutter 源码构建版本号为 3.8.0 的隔离测试包，
验证覆盖安装后仍能沿用原目录、更新登记并保留用户文件。该测试包没有正式发布过。
便携测试从旧版应用首帧调用现有的 `restartPortable`，使用本次构建的 ZIP，
核对重启后的窗口、文件内容和目录。测试入口只编进旧版样本，样本不上传。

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
`python -B windows/test_portable_update.py` 验证两个包。
