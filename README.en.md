# Menu Bar Tidy

[中文](README.md)

Menu Bar Tidy organizes the macOS menu bar. It requires macOS 15 or later.

- Drag icons between **Visible**, **Hidden**, and **Always Hidden** in **Menu Bar Layout**. Drag within a group to reorder its icons.
- Click the menu bar divider to reveal the **Hidden** group. To reveal an **Always Hidden** item, move it to another group in Settings.
- Use **General** to set the language, theme, divider icon, and launch at login preference.

## Run locally

Open `MenuBarTidy.xcodeproj` in Xcode and run the **MenuBarTidy** scheme. If the configured signing team is unavailable, select your own team under **Signing & Capabilities**.

With local signing configured, run `./scripts/install-dev.sh` to install the development build at `/Applications/Menu Bar Tidy Dev.app`.

In the app's **Permissions** page, grant Accessibility access to move icons and Screen Recording access to see their previews. The app simulates a Command-drag to update the macOS menu bar, so the pointer may briefly shift.

## In-app updates

In releases with an update feed, choose **Check for Updates…** from the app menu or use **About** in Settings to check now or manage automatic checks. To upgrade from an earlier build without an updater, download an updater-enabled release from GitHub and replace the installed app once. See the [release guide](scripts/UPDATES.md) for packaging and publishing.
