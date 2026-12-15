# 发布应用内更新

Sparkle 2.10.1 使用 Ed25519 验证清单和 DMG。正式构建保留 `com.stone.menubartidy`，使用 ad hoc 签名，未经 Apple 公证。启动后的更新验证和 Apple 公证是两项独立的检查。

## 正式发布

准备一个公开的 GitHub 发布仓库，并使用其默认分支根目录下的 `appcast.xml`。正式包会内置该文件的固定 raw HTTPS 地址。保留仓库名、分支名和路径，供已经安装的版本持续检查。源码仓库可以保持私有。

使用 [Sparkle 2.10.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.1) 发行包中的 `bin` 工具。为正式版本生成专用钥匙串密钥并安全备份，后续构建使用同一把密钥。测试使用独立密钥。

```bash
"$SPARKLE_BIN/generate_keys" --account menubar-tidy-production
```

将下面的环境变量设置为已经确认的公开仓库、版本、构建号、DMG 路径（文件名为 `menubar-tidy-<版本号>-universal.dmg`）和纯文本更新说明路径。构建号必须比曾发布的构建号大。脚本需要 Python 3.9+、Xcode 和已登录的 GitHub CLI。

```bash
release=(python3 scripts/release-updates.py --tools "$SPARKLE_BIN" --account menubar-tidy-production)
"${release[@]}" package --repo "$RELEASE_REPO" --version "$VERSION" --build "$BUILD" --archive "$DMG"
"${release[@]}" upload --repo "$RELEASE_REPO" --tag "v$VERSION" --archive "$DMG"
"${release[@]}" feed --repo "$RELEASE_REPO" --tag "v$VERSION" --archive "$DMG" --notes "$NOTES"
```

`upload` 先提交 DMG，再从 GitHub 的公开下载地址重新下载并核对 SHA-256。首次创建 Release 时会注明 ad hoc 签名和未经 Apple 公证。已存在的 Release 也必须保留这一说明。

`feed` 在签名并提交清单前再次校验公开 DMG。更新说明包含在签名清单中，清单生成后由脚本等待应用所用的固定 HTTPS 地址返回相同字节。如果发布或 CDN 校验失败，用原 DMG、版本和说明单独重跑 `feed`。同一构建重新发布时，脚本只接受内容相同的清单。

没有更新器的旧版本用户需要从 Releases 下载并打开 DMG，退出旧进程，将应用拖到「应用程序」中覆盖安装一次。保持正式 Bundle Identifier，以便新版本继续读取原有设置。

## 本地验收

使用 Debug 配置和独立的测试密钥。通过 `TIDY_UPDATE_FEED_URL` 和 `TIDY_UPDATE_PUBLIC_KEY` 为开发版传入 loopback 测试源和公钥。默认开发安装在 `/Applications/Menu Bar Tidy Dev.app`。端到端验收可覆盖 Debug 构建参数 `MARKETING_VERSION` 和 `CURRENT_PROJECT_VERSION`，并用专用测试 Bundle Identifier 将测试设置与日常开发设置隔离。通过 `ditto -c -k --keepParent` 将两个已签名的 Debug 应用分别打包。

```bash
python3 scripts/release-updates.py --tools "$SPARKLE_BIN" --account menubar-tidy-dev \
  appcast --archive "$TEST_ZIP" --notes "$NOTES" \
  --download-url "http://127.0.0.1:18764/$(basename "$TEST_ZIP")" \
  --output "$TEST_FEED_DIR/appcast.xml"
python3 -m http.server --bind 127.0.0.1 --directory "$TEST_FEED_DIR" 18764
```

将 ZIP 和清单放在同一测试目录中，启动较旧构建，从「关于」点击「立即检查」。测试进程可通过受保护环境变量 `SPARKLE_ED_PRIVATE_KEY` 为 `appcast` 提供一次性的测试私钥。正式发布命令使用钥匙串。

## 首次本地验收

2026-12-13 在 macOS 26.7.3 上实际将 ad hoc 签名的测试版从 0.2.0（1001）升级到 0.2.1（1002），验证了下载、签名校验、安装并重启，以及原有主题和自动检查偏好的保留。开启自动检查后连续两次冷启动，测试服务器没有收到额外的清单请求。

已验证菜单与「关于」手动检查、稍后与跳过、重新开启自动检查、最新版提示、离线、下载失败、清单与安装包签名错误、系统不兼容、取消下载以及准备完成后稍后安装。正式 GitHub 更新源尚未启用，实际发布和 CDN 刷新待首次正式发布验证。
