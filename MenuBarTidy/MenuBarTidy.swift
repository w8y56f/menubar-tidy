import AppKit
import ScreenCaptureKit
import SwiftUI

@main
@MainActor
private enum MenuBarTidy {
    static func main() {
        let application = NSApplication.shared
        let delegate = MenuBarController()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let expandedDividerWidth: CGFloat = 12
    private var compactDividerWidth: CGFloat = 0
    private lazy var toggle = NSStatusBar.system.statusItem(withLength: 16)
    private lazy var divider = NSStatusBar.system.statusItem(withLength: expandedDividerWidth)
    private lazy var alwaysHiddenDivider = NSStatusBar.system.statusItem(withLength: expandedDividerWidth)
    static let hiddenName = "MenuBarTidy.Divider"
    static let alwaysHiddenName = "MenuBarTidy.AlwaysHidden"
    private lazy var settings = SettingsModel(controller: self)
    private var settingsWindow: NSWindow?
    private var trackingContextMenu = false
    private var settingsRequested = false
    private var settingsAwaitingActivation = false
    private var iconMonitor: Task<Void, Never>?
    private var isEditingLayout = false
    private var overflowPanel: HiddenItemsPanel?
    private var overflowTask: Task<Void, Never>?
    private var overflowScreen: NSScreen?
    private var overflowLocalMonitor: Any?
    private var overflowGlobalMonitor: Any?
    private var activatingOverflowItem = false
    private let contextMenu = NSMenu()
    private var isCollapsed = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS inserts new status items to the left of existing ones.
        toggle.autosaveName = "MenuBarTidy.Toggle"
        divider.autosaveName = Self.hiddenName
        alwaysHiddenDivider.autosaveName = Self.alwaysHiddenName
        toggle.isVisible = true
        divider.isVisible = true
        alwaysHiddenDivider.isVisible = true

        toggle.button?.target = self
        toggle.button?.action = #selector(handleToggle)
        toggle.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
        NSApp.appearance = settings.theme.appearance
        updateInterfaceLanguage()
        iconMonitor = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.settings.menuBarCheckInterval else { return }
                do { try await Task.sleep(for: interval) } catch { return }
                guard let self else { return }
                settings.expireNewBadges()
                if overflowTask == nil, overflowPanel == nil, !activatingOverflowItem {
                    settings.checkForMenuBarChanges()
                }
            }
        }
    }

    private var settingsWindowTitle: String {
        let title = settings.language.text("Menu Bar Tidy Settings")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        return "\(title) (v\(version))"
    }

    func updateInterfaceLanguage() {
        contextMenu.removeAllItems()
        settingsWindow?.title = settingsWindowTitle
        divider.button?.toolTip = settings.language.text("Hold ⌘ and drag icons to the left of this divider to hide them.")

        let preferences = NSMenuItem(title: settings.language.text("Settings…"), action: #selector(requestSettings), keyEquivalent: ",")
        preferences.target = self
        contextMenu.addItem(preferences)
        contextMenu.addItem(.separator())

        let quit = NSMenuItem(
            title: settings.language.text("Quit Menu Bar Tidy"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        contextMenu.addItem(quit)
        installMainMenu()
        updateLayout()
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Menu Bar Tidy")
        let quit = appMenu.addItem(withTitle: settings.language.text("Quit Menu Bar Tidy"),
                                   action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: settings.language.text("File"))
        fileMenu.addItem(withTitle: settings.language.text("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)
        NSApp.mainMenu = mainMenu
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if overflowTask != nil || overflowPanel != nil || activatingOverflowItem {
            dismissOverflow()
        }
        updateLayout()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard settingsAwaitingActivation else { return }
        settingsAwaitingActivation = false
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if sender.activationPolicy() == .regular, let window = settingsWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func windowWillClose(_ notification: Notification) {
        settingsAwaitingActivation = false
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidResignActive(_ notification: Notification) {
        if overflowPanel?.isVisible == true, !activatingOverflowItem {
            dismissOverflow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        iconMonitor?.cancel()
        dismissOverflow()
    }

    @objc private func requestSettings() {
        settingsRequested = true
        if !trackingContextMenu { presentRequestedSettings() }
    }

    private func presentRequestedSettings() {
        guard settingsRequested else { return }
        settingsRequested = false
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        // Leave the status menu's tracking loop before activating and ordering a window.
        DispatchQueue.main.async { [weak self] in
            self?.showSettings(on: screen)
        }
    }

    private func showSettings(on screen: NSScreen?) {
        if overflowPanel != nil || overflowTask != nil { dismissOverflow() }
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: settings))
            let window = NSWindow(contentViewController: hosting)
            window.title = settingsWindowTitle
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            let defaultFrame = NSRect(x: 0, y: 0, width: 1128, height: 606)
            window.setContentSize(window.contentRect(forFrameRect: defaultFrame).size)
            window.minSize = NSSize(width: 640, height: 430)
            window.center()
            settingsWindow = window
        }
        guard let window = settingsWindow else { return }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if let screen, window.screen != screen {
            let visible = screen.visibleFrame
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2,
                                          y: max(visible.minY, visible.midY - size.height / 2)))
        }
        settingsAwaitingActivation = !NSApp.isActive
        window.makeKeyAndOrderFront(nil)
        if settingsAwaitingActivation {
            window.orderFrontRegardless()
            NSApp.activate()
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
        }
    }

    func revealLayoutForInspection(_ reveal: Bool) {
        isEditingLayout = reveal
        updateLayout()
    }

    func statusItemPosition(named name: String) -> CGRect? {
        let item: NSStatusItem
        switch name {
        case Self.hiddenName: item = divider
        case Self.alwaysHiddenName: item = alwaysHiddenDivider
        default: item = toggle
        }
        guard let window = item.button?.window,
              let primary = NSScreen.screens.first else { return nil }
        let frame = window.frame
        return CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY,
                      width: frame.width, height: frame.height)
    }

    @objc private func handleToggle(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if let event, event.type == .rightMouseUp {
            trackingContextMenu = true
            NSMenu.popUpContextMenu(contextMenu, with: event, for: sender)
            trackingContextMenu = false
            presentRequestedSettings()
            return
        }

        // Command-dragging the status item is a system reorder gesture.
        guard event?.modifierFlags.contains(.command) != true else { return }
        if overflowTask != nil || overflowPanel != nil || activatingOverflowItem {
            dismissOverflow()
        } else if !isCollapsed {
            isCollapsed = true
            updateLayout()
        } else {
            let click = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(click) })
                    ?? sender.window?.screen else { return }
            let anchor = sender.window.flatMap { screen.frame.intersects($0.frame) ? $0.frame.midX : nil } ?? click.x
            revealHiddenItems(on: screen, anchor: anchor)
        }
    }

    private func revealHiddenItems(on screen: NSScreen, anchor: CGFloat) {
        overflowTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { overflowTask = nil } }
            settings.prepareStartupLayout()
            while settings.working {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
            }
            let collapsedItems = settings.hiddenItems(on: screen, checkingFit: false)?.items ?? settings.cachedHiddenItems
            if settings.hiddenItemsExceedAvailableWidth(collapsedItems, on: screen) {
                let previews = settings.withNativePreviews(collapsedItems)
                if !Task.isCancelled { showOverflow(previews, on: screen, anchor: anchor) }
                return
            }
            isCollapsed = false
            updateLayout()
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            if compactDividerWidth == 0, !settings.hasCompactDivider(named: Self.hiddenName) {
                compactDividerWidth = 1
                updateLayout()
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            }
            guard let expanded = settings.hiddenItems(on: screen, checkingFit: true) else {
                if !collapsedItems.isEmpty {
                    let previews = settings.withNativePreviews(collapsedItems)
                    if !Task.isCancelled { showOverflow(previews, on: screen, anchor: anchor) }
                }
                return
            }
            let discovered = Set(expanded.items.map(\.id))
            guard !expanded.fits || !collapsedItems.allSatisfy({ discovered.contains($0.id) }) else { return }
            let items = !collapsedItems.allSatisfy({ discovered.contains($0.id) })
                ? collapsedItems.map { original in expanded.items.first { $0.id == original.id } ?? original }
                : expanded.items
            let previews = settings.withNativePreviews(items)
            if !Task.isCancelled { showOverflow(previews, on: screen, anchor: anchor) }
        }
    }

    private func showOverflow(_ items: [MenuBarIcon], on screen: NSScreen, anchor: CGFloat) {
        guard !items.isEmpty else { return }
        isCollapsed = true
        updateLayout()
        let panel = HiddenItemsPanel()
        overflowPanel = panel
        overflowScreen = screen
        let usable = screen.visibleFrame.insetBy(dx: 8, dy: 0)
        let availableAroundAnchor = 2 * min(anchor - usable.minX, usable.maxX - anchor)
        let contentWidth = items.reduce(CGFloat(20)) { width, item in
            width + max(34, item.frame.width + 6) + 6
        }
        let width = min(usable.width, max(120, min(contentWidth, availableAroundAnchor)))
        let height = screen.menuBarHeight
        let frame = NSRect(x: max(usable.minX, min(anchor - width / 2, usable.maxX - width)),
                           y: screen.frame.maxY - 2 * height - 4, width: width, height: height)
        panel.contentView = NSHostingView(rootView: HiddenItemsRow(items: items, model: panel.model) { [weak self] item in
            self?.activateOverflowItem(item)
        })
        panel.setFrame(frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        Task { [weak self, weak panel] in
            guard let colors = await OverflowBarColors.sample(on: screen),
                  let panel, self?.overflowPanel === panel else { return }
            panel.model.colors = colors
        }
        overflowGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.activatingOverflowItem == false { self?.dismissOverflow() }
            }
        }
        overflowLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) {
            [weak self, weak panel] event in
            guard let self, let panel, !activatingOverflowItem else { return event }
            if event.type == .keyDown, event.keyCode == 53 {
                dismissOverflow()
                return nil
            }
            if event.type != .keyDown, event.window != panel, event.window != toggle.button?.window {
                dismissOverflow()
            }
            return event
        }
    }

    private func activateOverflowItem(_ item: MenuBarIcon) {
        guard !activatingOverflowItem, let panel = overflowPanel, let screen = overflowScreen else { return }
        activatingOverflowItem = true
        panel.model.unavailable = nil
        overflowTask = Task { [weak self, weak panel] in
            guard let self, let panel else { return }
            defer {
                activatingOverflowItem = false
                if !Task.isCancelled { overflowTask = nil }
            }
            panel.orderOut(nil)
            isCollapsed = false
            updateLayout()
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }

            let previousMenus = menuWindowIDs()
            if let message = settings.pressOverflowItem(item, on: screen) {
                isCollapsed = true
                updateLayout()
                panel.model.unavailable = message
                panel.makeKeyAndOrderFront(nil)
            } else {
                await waitForNativeMenu(excluding: previousMenus)
                guard !Task.isCancelled else { return }
                dismissOverflow(cancelOperation: false)
            }
        }
    }

    private func waitForNativeMenu(excluding previousMenus: Set<CGWindowID>) async {
        for _ in 0..<5 {
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            if !menuWindowIDs().subtracting(previousMenus).isEmpty {
                while !menuWindowIDs().subtracting(previousMenus).isEmpty {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                }
                return
            }
        }
    }

    private func dismissOverflow(cancelOperation: Bool = true) {
        if cancelOperation { overflowTask?.cancel() }
        overflowTask = nil
        if let monitor = overflowGlobalMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = overflowLocalMonitor { NSEvent.removeMonitor(monitor) }
        overflowGlobalMonitor = nil
        overflowLocalMonitor = nil
        overflowPanel?.orderOut(nil)
        overflowPanel = nil
        overflowScreen = nil
        isCollapsed = true
        updateLayout()
    }

    func updateLayout() {
        let action = settings.language.text(isCollapsed ? "Show hidden menu bar icons" : "Hide menu bar icons")
        let symbol = settings.dividerIcon.symbol(collapsed: isCollapsed)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: action)
        switch settings.dividerIcon {
        case .dot:
            toggle.button?.image = image?.withSymbolConfiguration(.init(pointSize: 7, weight: .regular))
        case .ellipsis:
            toggle.button?.image = DividerIcon.ellipsisImage
        default:
            toggle.button?.image = image
        }
        toggle.button?.setAccessibilityLabel(action)
        toggle.button?.toolTip = action

        let widestDisplay = NSScreen.screens.map(\.frame.width).max() ?? 500
        let collapsedWidth = min(widestDisplay * 2, 10_000)
        updateDivider(divider, expanded: isEditingLayout || !isCollapsed,
                      collapsedWidth: collapsedWidth, symbol: "line.vertical")
        updateDivider(alwaysHiddenDivider, expanded: isEditingLayout,
                      collapsedWidth: collapsedWidth, symbol: "line.vertical")
    }

    private func updateDivider(_ item: NSStatusItem, expanded: Bool,
                               collapsedWidth: CGFloat, symbol: String) {
        if expanded {
            item.length = isEditingLayout ? expandedDividerWidth : compactDividerWidth
        } else {
            item.length = collapsedWidth
        }
        item.button?.image = expanded && isEditingLayout
            ? NSImage(systemSymbolName: symbol, accessibilityDescription: settings.language.text("Menu Bar Tidy divider"))
            : nil
    }
}

@MainActor
private final class HiddenItemsPanel: NSPanel {
    let model = HiddenItemsRowModel()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
}

@MainActor
private final class HiddenItemsRowModel: ObservableObject {
    @Published var unavailable: String?
    @Published var colors: OverflowBarColors?
}

private struct HiddenItemsRow: View {
    let items: [MenuBarIcon]
    @ObservedObject var model: HiddenItemsRowModel
    let activate: (MenuBarIcon) -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(items) { item in
                        Button { activate(item) } label: {
                            itemLabel(item)
                                .padding(.horizontal, 3)
                                .frame(minWidth: 34, minHeight: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(item.name)
                        .help(item.name)
                    }
                }
                .padding(.horizontal, 10)
                .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .trailing)
            }
            .defaultScrollAnchor(.trailing, for: .initialOffset)
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 9)
            if let colors = model.colors {
                shape.fill(LinearGradient(colors: [colors.leading, colors.trailing],
                                          startPoint: .leading, endPoint: .trailing))
            } else {
                shape.fill(.ultraThickMaterial)
            }
        }
        .environment(\.colorScheme, model.colors?.colorScheme ?? .dark)
        .overlay(alignment: .trailing) {
            if let name = model.unavailable {
                Label(name, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .padding(7)
                    .background(.thickMaterial, in: Capsule())
                    .padding(.trailing, 8)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel("Hidden menu bar items")
    }

    @ViewBuilder private func itemLabel(_ item: MenuBarIcon) -> some View {
        if let image = item.image {
            NativeStatusItemPreview(item: item, image: image)
        } else {
            Text(item.name).font(.caption).lineLimit(1).frame(maxWidth: 112)
        }
    }
}

private struct OverflowBarColors {
    let leading: Color
    let trailing: Color
    let colorScheme: ColorScheme

    @MainActor
    static func sample(on screen: NSScreen) async -> Self? {
        guard CGPreflightScreenCaptureAccess(), let displayID = screen.displayID,
              let display = try? await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true
              ).displays.first(where: { $0.displayID == displayID }) else { return nil }

        let area = screen.menuBarStatusArea
        let origin = CGDisplayBounds(displayID).origin
        let menuBarHeight = screen.menuBarHeight
        // Sample the bottom edge of the bar, below the status icons and text.
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = CGRect(x: area.minX - origin.x, y: max(0, menuBarHeight - 5),
                                          width: area.width, height: 3)
        configuration.width = Int(area.width)
        configuration.height = 3
        configuration.showsCursor = false
        let filter = SCContentFilter(display: display, excludingWindows: [])
        guard let image = try? await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: configuration
        ), image.width > 0, image.height > 0 else { return nil }
        let pixels = NSBitmapImageRep(cgImage: image)

        func average(from lower: CGFloat, to upper: CGFloat) -> NSColor? {
            let start = Int(CGFloat(pixels.pixelsWide - 1) * lower)
            let end = Int(CGFloat(pixels.pixelsWide - 1) * upper)
            let samples = stride(from: start, through: end, by: max(1, (end - start) / 12))
                .compactMap { pixels.colorAt(x: $0, y: pixels.pixelsHigh / 2)?.usingColorSpace(.sRGB) }
            guard !samples.isEmpty else { return nil }
            let count = CGFloat(samples.count)
            return NSColor(srgbRed: samples.reduce(0) { $0 + $1.redComponent } / count,
                           green: samples.reduce(0) { $0 + $1.greenComponent } / count,
                           blue: samples.reduce(0) { $0 + $1.blueComponent } / count,
                           alpha: 1)
        }

        guard let left = average(from: 0.08, to: 0.38),
              let right = average(from: 0.62, to: 0.92) else { return nil }
        let luminance = [left, right].reduce(CGFloat.zero) {
            $0 + 0.2126 * $1.redComponent + 0.7152 * $1.greenComponent + 0.0722 * $1.blueComponent
        } / 2
        return Self(leading: Color(nsColor: left), trailing: Color(nsColor: right),
                    colorScheme: luminance > 0.55 ? .light : .dark)
    }
}

private func menuWindowIDs() -> Set<CGWindowID> {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
    return Set(windows.compactMap { window in
        guard window[kCGWindowLayer as String] as? Int == menuLevel else { return nil }
        return window[kCGWindowNumber as String] as? CGWindowID
    })
}
