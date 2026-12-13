# Menu Bar Tidy

[English](README.en.md)

Menu Bar Tidy 是一款 macOS 菜单栏整理工具，适用于 macOS 15 及以上版本。

- 在 **菜单栏布局** 中拖动图标，可在 **显示**、**隐藏** 和 **始终隐藏** 之间移动图标，也可以调整顺序。
- 点击菜单栏分割图标可查看普通隐藏项。始终隐藏的图标可在设置中拖回其他分组。
- 在 **通用** 中可以设置语言、主题、分割图标和登录时启动。

## 本地运行

用 Xcode 打开 `MenuBarTidy.xcodeproj`，选择 **MenuBarTidy** scheme 后运行。若本机没有项目指定的签名团队，请在 **Signing & Capabilities** 里选择自己的团队。

本地签名配置就绪后，可以运行 `./scripts/install-dev.sh`，将开发版安装到 `/Applications/Menu Bar Tidy Dev.app`。

在应用的 **权限** 页可授予辅助功能权限以移动图标，也可以授予屏幕录制权限以显示图标预览。应用通过模拟 ⌘ 拖动来更新 macOS 菜单栏，指针可能短暂偏移。

## 应用内更新

支持更新的发行版可从应用菜单选择 **检查更新…**，也可从设置的 **关于** 页立即检查或关闭自动检查。早期版本需要先从 GitHub Releases 下载支持更新的版本并覆盖安装一次。发布维护步骤见 [应用内更新发布说明](scripts/UPDATES.md)。
