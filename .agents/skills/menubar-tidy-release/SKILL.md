---
name: menubar-tidy-release
description: Package and publish a stable Menu Bar Tidy release on GitHub with bilingual release notes and a signed Sparkle appcast. Use when asked to release, publish, or replace a released version of this project.
---

# Menu Bar Tidy 正式发布

从项目根目录执行。先读 [发布流程](../../../scripts/UPDATES.md)，复用现有 Sparkle 发布脚本及正式签名配置。

## 确认源码与版本

1. 检查 `git status --short --branch`、当前分支及 GitHub 上游。刷新远端引用后比对 HEAD 与上游，识别未提交改动（包括暂存和未跟踪文件）及已提交但未推送的提交。工作目录干净也要做远端比对。
2. 有未提交改动时，告诉用户准备纳入哪些文件，并询问是否提交并推送。有未推送提交但工作目录干净时，询问是否推送现有提交。若两种情况同时存在，一次询问即可。得到明确确认后才提交或推送。没有确认就暂停发布。上游缺失、远端包含本地尚未纳入的提交或分支已分叉时，先解决具体差异再发布。确认工作目录干净且发布提交已在 GitHub 后，继续打包发布。
3. 使用用户指定的版本。用户未指定时读取 Release 配置中的 `MARKETING_VERSION`，保持项目版本设置。标签采用 `v<版本号>`，例如 `v0.2.1`。核对正式发布仓库和公开更新源，缺失时询问用户。源码仓库与发布仓库可以不同。
4. 打包前检查发布仓库是否已有同版本 Release 或同名 tag，包括草稿、预发行版和没有 Release 的 tag。遇到冲突时询问是否覆盖，指出已有对象及拟替换的内容。如果需要移动现有 tag，明确说明并取得授权。未获确认时暂停。同一版本重新打包仍须分配比当前公开清单和历史发布构建都大的 Sparkle 构建号。

## 打包与发布

1. 根据上一次正式版本以来的实际改动撰写一份 Markdown 发布说明，使用 `## 中文` 和 `## English` 两部分。两部分覆盖相同的用户可见改动、升级步骤和签名状态。使用 ad hoc 签名时，两部分都说明未经 Apple 公证。将这份说明用于 GitHub Release，并将其可读文本传给 Sparkle 清单发布步骤。
2. 使用 `scripts/release-updates.py` 的 `package`、`upload`、`feed` 流程。先上传通用 DMG（文件名采用 `menubar-tidy-<版本号>-universal.dmg`，例如 `menubar-tidy-0.2.1-universal.dmg`），从公开下载地址重新下载并验证 SHA-256，最后发布签名清单。始终发布为 GitHub 正式 Release（`draft=false`、`prerelease=false`），并写入完整的双语正文。
3. 获准覆盖时，使用同一版本标签。先上传并校验新 DMG，待新清单验证通过后再移除获准替换的旧安装包。若现有签名清单已引用同名 DMG，使用新版本号发布新构建，以免缓存中的清单用旧签名校验新文件。已有 tag 所需的变更以用户授权的范围为准。脚本同构建号重试适用于内容相同的清单。
4. 核对远端标签、Release 状态、双语正文、公开 DMG 及应用实际使用的清单地址。最终报告版本、构建号、Release 链接及更新源校验结果。若清单发布或 CDN 校验失败，保留已验证的 DMG，用原参数独立重试 `feed`。
