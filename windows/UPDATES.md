# Windows 安装界面

在项目根目录执行 `python windows/build.py`，ARM64 主机使用
`python windows/build_arm64.py`。使用带简体中文语言文件的 Inno Setup 7。
可以通过 `ISCC` 指定编译器路径。

ARM64 需要原生 ARM64 Flutter SDK。打包时检查主程序和随附 DLL 的架构，
避免 ARM64 包混入 x64 插件。旧版更新清单仍可缺少 ARM64 附件。

`build.iss` 定义安装范围、文件、快捷方式和完成后启动。语言和安装范围由 Inno
原生对话框选择。`installer_ui.iss` 使用原生按钮、目录输入框和进度条。
可以用 Tab 切换焦点，空格或回车操作按钮，Esc 取消安装。
首次安装默认勾选两种快捷方式。覆盖安装时，界面读取 Inno 保存的选择。
只有用户在界面中更改选项时才覆盖对应任务。取消勾选不会删除已有快捷方式。
文件占用和重启提示使用 Inno 原生页面。

沿用 3.8.1 的目录布局。安装中断后，已经覆盖的文件可能比系统登记的版本新，
请关闭占用程序后重新运行同一安装包。便携 ZIP 单独包含更新助手。
两种包都按构建清单取文件。覆盖更新不会扫描或删除清单外的旧 DLL 和用户文件。

在 Windows 上运行 `python -B windows/test_installer.py` 和
`python -B windows/test_portable_update.py` 验证两个包。
