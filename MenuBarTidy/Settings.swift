import AppKit
import Darwin
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum InterfaceLanguage: String, CaseIterable {
    case system = "System"
    case chinese = "中文"
    case english = "English"

    func text(_ english: String) -> String {
        let usesChinese = self == .chinese ||
            (self == .system && Locale.preferredLanguages.first?.hasPrefix("zh") == true)
        return usesChinese ? Self.chineseStrings[english, default: english] : english
    }

    private static let chineseStrings: [String: String] = [
        "General": "通用",
        "Menu Bar Layout": "菜单栏布局",
        "Permissions": "权限",
        "About": "关于",
        "Divider Icon": "分割图标",
        "Launch at Login": "登录时启动",
        "Approve in System Settings": "在系统设置中批准",
        "Visible": "显示",
        "Hidden": "隐藏",
        "Always Hidden": "始终隐藏",
        "Refresh": "刷新",
        "Enable Accessibility to arrange icons": "启用辅助功能以整理图标",
        "Accessibility": "辅助功能",
        "Screen Recording": "屏幕录制",
        "Move menu bar icons from the layout editor.": "允许在布局编辑器中移动菜单栏图标。",
        "Show live menu bar icons in the layout editor.": "在布局编辑器中显示菜单栏图标预览。",
        "Granted": "已授权",
        "Not Granted": "未授权",
        "Grant Access…": "授权…",
        "New icons appear here": "新图标会显示在这里",
        "New icons appear here · Fixed position": "新图标会显示在这里 · 位置固定",
        "Divider Icon · Fixed position": "分割图标 · 位置固定",
        "Drop icons here": "将图标拖到这里",
        "Fixed by macOS": "由 macOS 固定",
        "Unavailable for dragging": "当前无法拖动",
        "Drag icons to move them between groups or change their order.": "拖动图标可切换分组或调整顺序。",
        "Build time in your local time zone": "构建时间（本地时区）",
        "Chevron": "尖括号",
        "Arrow": "箭头",
        "Dot": "圆点",
        "Ellipsis": "省略号",
        "System": "跟随系统",
        "Language": "语言",
        "Theme": "主题",
        "Light": "浅色",
        "Dark": "深色",
        "Settings…": "设置…",
        "Quit Menu Bar Tidy": "退出 Menu Bar Tidy",
        "Menu Bar Tidy Settings": "Menu Bar Tidy 设置",
        "File": "文件",
        "Close": "关闭",
        "Show hidden menu bar icons": "显示隐藏的菜单栏图标",
        "Hide menu bar icons": "隐藏菜单栏图标",
        "Hold ⌘ and drag icons to the left of this divider to hide them.": "按住 ⌘ 并将图标拖到分隔线左侧以隐藏。",
        "Hidden menu bar items": "隐藏的菜单栏项目",
        "Menu Bar Tidy divider": "Menu Bar Tidy 分隔线",
        "Accessibility access is required to open this item": "打开此项目需要辅助功能权限。",
        "The menu bar layout is unavailable. Keep the menu bar visible and quit any other menu bar manager, then refresh.": "无法读取菜单栏布局。请保持菜单栏可见，退出其他菜单栏管理工具，然后刷新。",
        "macOS couldn’t apply the move. Showing the current layout.": "macOS 未能移动图标，现已显示实际布局。",
        "Tidy simulates a ⌘-drag in the macOS menu bar to apply your layout. Your pointer may briefly shift while macOS processes that drag.": "为了应用布局，Tidy 会在 macOS 菜单栏里模拟一次按住 ⌘ 的拖动。系统处理这个动作时，鼠标指针可能短暂偏移。",
    ]
}

enum InterfaceTheme: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum DividerIcon: String, CaseIterable, Identifiable {
    case chevron = "Chevron"
    case arrow = "Arrow"
    case dot = "Dot"
    case ellipsis = "Ellipsis"

    var id: Self { self }

    static var ellipsisImage: NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 12), flipped: false) { _ in
            NSColor.black.setFill()
            for center in [3.0, 8.0, 13.0] {
                NSBezierPath(ovalIn: NSRect(x: center - 1.8, y: 4.2, width: 3.6, height: 3.6)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    func symbol(collapsed: Bool) -> String {
        switch self {
        case .chevron: collapsed ? "chevron.left" : "chevron.right"
        case .arrow: collapsed ? "arrow.left" : "arrow.right"
        case .dot: "circle.fill"
        case .ellipsis: "ellipsis"
        }
    }
}

enum LayoutGroup: String, CaseIterable {
    case visible = "Visible"
    case hidden = "Hidden"
    case alwaysHidden = "Always Hidden"
}

struct MenuBarIcon: Identifiable {
    let id: CGWindowID
    var name: String
    let frame: CGRect
    var image: NSImage?
    var isMovable = true
    var isSystemFixed = false
    var identity: String?
    var isNew = false
    var isOnScreen = true
    var appName: String?

    var displayName: String { appName ?? name }
}

struct NativeStatusItemPreview: View {
    let item: MenuBarIcon
    let image: NSImage

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: item.frame.width, height: item.frame.height)
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    private static let dividerIconKey = "DividerIcon"
    @Published var dividerIcon = UserDefaults.standard.string(forKey: dividerIconKey)
        .flatMap(DividerIcon.init(rawValue:)) ?? .chevron {
        didSet {
            UserDefaults.standard.set(dividerIcon.rawValue, forKey: Self.dividerIconKey)
            controller?.updateLayout()
        }
    }
    @Published var language = UserDefaults.standard.string(forKey: "InterfaceLanguage")
        .flatMap(InterfaceLanguage.init(rawValue:)) ?? .system {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "InterfaceLanguage")
            controller?.updateInterfaceLanguage()
        }
    }
    @Published var theme = UserDefaults.standard.string(forKey: "InterfaceTheme")
        .flatMap(InterfaceTheme.init(rawValue:)) ?? .system {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "InterfaceTheme")
            NSApp.appearance = theme.appearance
        }
    }

    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var accessibility = AXIsProcessTrusted()
    @Published private(set) var screenRecording = CGPreflightScreenCaptureAccess()
    @Published private(set) var groups: [LayoutGroup: [MenuBarIcon]] = [:]
    @Published private(set) var working = false
    @Published private(set) var layoutMessage: String?
    @Published private(set) var loginError: String?

    private weak var controller: MenuBarController?
    private static let placementsKey = "MenuBarIconPlacements"
    private var placements: [String: String]?
    private var activeIcons: Set<CGWindowID> = []
    private var hasLoadedLayout = false
    private var lastObservedWindows: [CGWindowID]?
    private var placementAttempts: [CGWindowID: Int] = [:]
    private var newIconDeadlines: [String: Date] = [:]
    private var layoutOpen = false
    private typealias Move = (id: CGWindowID, group: LayoutGroup, anchor: CGWindowID?)
    private var pendingMoves: [Move] = []
    private var syncingMoves = false
    var canDrag: Bool { accessibility && (!working || syncingMoves) }

    private let dragPrefix = UUID().uuidString + ":"

    init(controller: MenuBarController) {
        self.controller = controller
        placements = UserDefaults.standard.dictionary(forKey: Self.placementsKey) as? [String: String]
    }

    func refreshStatus() {
        loginStatus = SMAppService.mainApp.status
        accessibility = AXIsProcessTrusted()
        screenRecording = CGPreflightScreenCaptureAccess()
    }

    func setLogin(_ enabled: Bool) {
        loginError = nil
        defer { refreshStatus() }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
    }

    func openLoginSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func requestAccessibility() {
        let prompt = "AXTrustedCheckOptionPrompt"
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        openPrivacyPane("Accessibility")
    }

    func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openPrivacyPane("ScreenCapture")
    }

    private func openPrivacyPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
        refreshStatus()
    }

    func dragToken(for icon: MenuBarIcon) -> String {
        dragPrefix + String(icon.id)
    }

    func acceptDrop(_ tokens: [String], in group: LayoutGroup, before anchor: CGWindowID?) -> Bool {
        guard canDrag, let token = tokens.first, token.hasPrefix(dragPrefix),
              let id = CGWindowID(token.dropFirst(dragPrefix.count)), id != anchor,
              groups.values.joined().contains(where: { $0.id == id && $0.isMovable }) else { return false }
        guard let source = groups.first(where: { $0.value.contains { $0.id == id } })?.key,
              let oldIndex = groups[source]?.firstIndex(where: { $0.id == id }) else { return false }
        var reordered = groups
        let icon = reordered[source]!.remove(at: oldIndex)
        var destination = reordered[group, default: []]
        let index = anchor.flatMap { target in destination.firstIndex { $0.id == target } }
            ?? destination.lastIndex(where: \.isMovable).map { $0 + 1 } ?? 0
        destination.insert(icon, at: index)
        reordered[group] = destination
        groups = reordered
        // Keep intervening moves in order because they may depend on this anchor.
        if pendingMoves.last?.id == id { pendingMoves.removeLast() }
        pendingMoves.append((id, group, anchor))
        if !working { inspectLayout() }
        return true
    }

    func setLayoutOpen(_ open: Bool) {
        layoutOpen = open
        if open { refreshLayout() }
    }

    var menuBarCheckInterval: Duration { layoutOpen ? .milliseconds(400) : .seconds(2) }

    func checkForMenuBarChanges() {
        guard !working, layoutOpen || AXIsProcessTrusted(), let controller,
              ![CGMouseButton.left, .right, .center].contains(where: {
                  CGEventSource.buttonState(.combinedSessionState, button: $0)
              }),
              let windows = menuBarWindows(),
              let divider = controlWindow(MenuBarController.hiddenName, in: windows, controller: controller)
        else { return }

        let observed = trackedWindows(in: windows, layer: divider.layer)
        let observedIDs = Set(observed)
        let retryPending = placementAttempts.contains { observedIDs.contains($0.key) && $0.value < 2 }
        guard lastObservedWindows != observed || retryPending else { return }
        let onlyOrderChanged = lastObservedWindows.map { Set($0) == observedIDs } ?? false
        lastObservedWindows = observed
        inspectLayout(reuseIconDetails: onlyOrderChanged)
    }

    func prepareStartupLayout() {
        guard !hasLoadedLayout, AXIsProcessTrusted() else { return }
        inspectLayout()
    }

    func refreshLayout() {
        guard !working else { return }
        placementAttempts.removeAll()
        inspectLayout()
    }

    private func inspectLayout(reuseIconDetails: Bool = false) {
        guard !working, let controller else { return }
        refreshStatus()
        syncingMoves = !pendingMoves.isEmpty
        working = true
        layoutMessage = nil
        Task {
            // Some apps report a hidden item's position only in the collapsed menu bar.
            var appNames: [CGWindowID: String] = [:]
            if layoutOpen, !syncingMoves, !reuseIconDetails, accessibility,
               let windows = menuBarWindows(),
               let divider = controlWindow(MenuBarController.hiddenName, in: windows, controller: controller) {
                let entries = accessibleItemNames().filter { $0.appName != nil }
                for window in windows where window.layer == divider.layer {
                    let matches = entries.filter { $0.position.distance(to: window.icon.frame.center) < 5 }
                    if matches.count == 1 { appNames[window.icon.id] = matches[0].appName }
                }
            }
            controller.revealLayoutForInspection(true)
            defer {
                syncingMoves = false
                working = false
                if !pendingMoves.isEmpty { inspectLayout() }
            }
            await waitForDivider(controller, expanded: true)
            let cachedNames = syncingMoves || reuseIconDetails
                ? Dictionary(uniqueKeysWithValues: groups.values.joined().map { ($0.id, $0) })
                : nil
            guard var snapshot = readLayout(controller, cachedNames: cachedNames) else {
                controller.revealLayoutForInspection(false)
                pendingMoves.removeAll()
                groups = [:]
                layoutMessage = "The menu bar layout is unavailable. Keep the menu bar visible and quit any other menu bar manager, then refresh."
                return
            }

            if syncingMoves {
                while !pendingMoves.isEmpty {
                    let move = pendingMoves.removeFirst()
                    for _ in 0..<2 {
                        let before = snapshot.observedWindows
                        let sent = await moveIcon(move.id, to: move.group, before: move.anchor, using: snapshot)
                        guard let updated = readLayout(controller, cachedNames: cachedNames) else { break }
                        snapshot = updated
                        // Retry only an ignored drag, never overwrite a concurrent layout change.
                        if !sent || before != updated.observedWindows ||
                            updated.containsMove(move.id, to: move.group, before: move.anchor) { break }
                    }
                    guard snapshot.containsMove(move.id, to: move.group, before: move.anchor) else {
                        pendingMoves.removeAll()
                        layoutMessage = "macOS couldn’t apply the move. Showing the current layout."
                        break
                    }
                    placementAttempts.removeValue(forKey: move.id)
                    if let identity = snapshot.iconsByID[move.id]?.identity {
                        newIconDeadlines.removeValue(forKey: identity)
                    }
                }
            } else {
                snapshot = await placeArrivals(in: snapshot, controller: controller)
            }
            hasLoadedLayout = true
            recordLayout(snapshot)
            let previews = screenRecording
                ? Dictionary(uniqueKeysWithValues: groups.values.joined().compactMap { icon in
                    icon.image.map { (icon.id, $0) }
                })
                : [:]
            groups = snapshot.groups.mapValues { icons in
                let icons = icons.map { icon in
                    var icon = icon
                    icon.appName = icon.appName ?? appNames[icon.id]
                        ?? groups.values.joined().first(where: { $0.id == icon.id })?.appName
                    icon.image = previews[icon.id]
                    icon.isNew = icon.identity.flatMap { newIconDeadlines[$0] } != nil
                    return icon
                }
                return layoutOpen && screenRecording
                    ? withNativePreviews(icons, refresh: cachedNames == nil) : icons
            }
            controller.revealLayoutForInspection(false)
            // Rebase onto the actual collapsed geometry so our own expansion
            // does not look like a new reorder on the next observation.
            await waitForDivider(controller, expanded: false)
            if let windows = menuBarWindows(),
               let divider = controlWindow(MenuBarController.hiddenName, in: windows, controller: controller) {
                lastObservedWindows = trackedWindows(in: windows, layer: divider.layer)
            }
        }
    }

    private func waitForDivider(_ controller: MenuBarController, expanded: Bool) async {
        let deadline = ContinuousClock.now + .milliseconds(300)
        var previous: [CGRect] = []
        repeat {
            try? await Task.sleep(for: .milliseconds(20))
            guard let windows = menuBarWindows(),
                  let divider = controlWindow(MenuBarController.hiddenName, in: windows, controller: controller),
                  let alwaysHidden = controlWindow(MenuBarController.alwaysHiddenName, in: windows, controller: controller),
                  (divider.icon.frame.width < 100) == expanded,
                  (alwaysHidden.icon.frame.width < 100) == expanded else { continue }
            // AppKit updates the divider before WindowServer finishes moving its neighbors.
            let frames = windows.filter { $0.layer == divider.layer }.map { $0.icon.frame }
            if frames == previous { return }
            previous = frames
        } while ContinuousClock.now < deadline
    }

    private func placeArrivals(in initial: LayoutSnapshot, controller: MenuBarController) async -> LayoutSnapshot {
        guard accessibility, let placements else { return initial }
        var snapshot = initial
        let arrivals = LayoutGroup.allCases.flatMap { initial.groups[$0, default: []] }.filter {
            $0.identity != nil && !activeIcons.contains($0.id) && placementAttempts[$0.id, default: 0] < 2
        }
        for icon in arrivals {
            guard let identity = icon.identity else { continue }
            let previous = placements[identity].flatMap(LayoutGroup.init(rawValue:))
            let destination = previous ?? .visible
            if previous != nil && snapshot.groups[destination, default: []].contains(where: { $0.id == icon.id }) {
                continue
            }
            let anchor = destination == .visible
                ? snapshot.groups[.visible, default: []].first { $0.isMovable && $0.id != icon.id }?.id
                : nil
            if !snapshot.containsMove(icon.id, to: destination, before: anchor) {
                if !CGEventSource.buttonState(.combinedSessionState, button: .left) {
                    _ = await moveIcon(icon.id, to: destination, before: anchor, using: snapshot)
                    if let refreshed = readLayout(controller, cachedNames: snapshot.iconsByID) {
                        snapshot = refreshed
                    }
                }
            }
            guard snapshot.groups[destination, default: []].contains(where: { $0.id == icon.id }) else {
                placementAttempts[icon.id, default: 0] += 1
                continue
            }
            placementAttempts.removeValue(forKey: icon.id)
            if previous == nil { newIconDeadlines[identity] = .now.addingTimeInterval(120) }
        }
        return snapshot
    }

    private func recordLayout(_ snapshot: LayoutSnapshot) {
        var updated = placements ?? [:]
        let observedIDs = Set(snapshot.observedWindows)
        placementAttempts = placementAttempts.filter { observedIDs.contains($0.key) }
        for (group, icons) in snapshot.groups {
            for icon in icons {
                if let identity = icon.identity, placementAttempts[icon.id] == nil {
                    if let previous = updated[identity], previous != group.rawValue {
                        newIconDeadlines.removeValue(forKey: identity)
                    }
                    updated[identity] = group.rawValue
                }
            }
        }
        if accessibility, updated != placements, !updated.isEmpty {
            placements = updated
            UserDefaults.standard.set(updated, forKey: Self.placementsKey)
        }
        activeIcons = Set(snapshot.groups.values.joined().filter {
            $0.identity != nil && placementAttempts[$0.id] == nil
        }.map(\.id))
        lastObservedWindows = snapshot.observedWindows
        expireNewBadges()
    }

    func expireNewBadges() {
        let expired = Set(newIconDeadlines.filter { $0.value <= .now }.map(\.key))
        guard !expired.isEmpty else { return }
        for identity in expired { newIconDeadlines.removeValue(forKey: identity) }
        groups = groups.mapValues { icons in
            icons.map { icon in
                var icon = icon
                if let identity = icon.identity, expired.contains(identity) { icon.isNew = false }
                return icon
            }
        }
    }

    private func moveIcon(_ id: CGWindowID, to group: LayoutGroup, before anchor: CGWindowID?,
                          using snapshot: LayoutSnapshot) async -> Bool {
        if snapshot.containsMove(id, to: group, before: anchor) { return true }
        guard let icon = snapshot.groups.values.joined().first(where: { $0.id == id && $0.isMovable }),
              let target = snapshot.destination(in: group, before: anchor),
              snapshot.display.contains(icon.frame.center), snapshot.display.contains(target),
              CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .hidSystemState) else { return false }

        let idleDeadline = ContinuousClock.now + .seconds(2)
        while [CGMouseButton.left, .right, .center].contains(where: {
            CGEventSource.buttonState(.combinedSessionState, button: $0)
        }) || CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 0.045 {
            guard ContinuousClock.now < idleDeadline else { return false }
            try? await Task.sleep(for: .milliseconds(15))
        }
        let tag = Int64.random(in: 1...Int64.max)
        let start = icon.frame.center
        let windows = snapshot.groups.values.joined().map { $0 } + [snapshot.hidden, snapshot.alwaysHidden]
        guard let targetWindow = windows.first(where: { $0.frame.contains(target) }) else { return false }
        func event(_ type: CGEventType, at point: CGPoint, window: CGWindowID) -> CGEvent? {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: point, mouseButton: .left) else { return nil }
            event.setIntegerValueField(.eventSourceUserData, value: tag)
            event.flags = .maskCommand
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window))
            return event
        }
        let middle = CGPoint(x: (start.x + target.x) / 2, y: target.y)
        guard let down = event(.leftMouseDown, at: start, window: id),
              let beginDrag = event(.leftMouseDragged, at: middle, window: id),
              let drag = event(.leftMouseDragged, at: target, window: id),
              let up = event(.leftMouseUp, at: target, window: targetWindow.id),
              let cursor = MenuBarMoveCursor(tag: tag) else { return false }

        source.localEventsSuppressionInterval = 0
        do {
            defer { cursor.restore() }
            down.post(tap: .cgSessionEventTap)
            try? await Task.sleep(for: .milliseconds(12))
            beginDrag.post(tap: .cgSessionEventTap)
            try? await Task.sleep(for: .milliseconds(12))
            drag.post(tap: .cgSessionEventTap)
            try? await Task.sleep(for: .milliseconds(12))
            up.post(tap: .cgSessionEventTap)
            let deadline = ContinuousClock.now + .milliseconds(40)
            while !cursor.receivedUp && ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(2))
            }
        }
        guard let controller else { return false }
        let deadline = ContinuousClock.now + .milliseconds(450)
        let cached = snapshot.iconsByID
        var matched = false
        repeat {
            try? await Task.sleep(for: .milliseconds(25))
            guard let current = readLayout(controller, cachedNames: cached) else { continue }
            let placed = current.containsMove(id, to: group, before: anchor)
            if placed && matched { return true }
            matched = placed
        } while ContinuousClock.now < deadline
        // The event was delivered. The caller verifies the final position against a fresh layout.
        return true
    }

    func hasCompactDivider(named name: String) -> Bool {
        guard let controller, let windows = menuBarWindows() else { return false }
        return controlWindow(name, in: windows, controller: controller) != nil
    }

    var cachedHiddenItems: [MenuBarIcon] { groups[.hidden, default: []] }

    func hiddenItems(on screen: NSScreen, checkingFit: Bool) -> (items: [MenuBarIcon], fits: Bool)? {
        let cached = Dictionary(uniqueKeysWithValues: groups.values.joined().map { ($0.id, $0) })
        guard let controller, let display = screen.displayID,
              let snapshot = readLayout(controller, cachedNames: cached, displayID: display) else { return nil }
        let items = snapshot.groups[.hidden, default: []].map { icon in
            var icon = icon
            icon.image = cached[icon.id]?.image
            return icon
        }
        let area = screen.menuBarStatusArea
        let menuEnd = checkingFit ? applicationMenuEnd(in: snapshot.display) : nil
        let hasToggleOnDisplay = menuBarWindows(displayID: display)?.contains {
            $0.icon.name == "MenuBarTidy.Toggle" && area.contains($0.icon.frame.center)
        } ?? false
        let fits = (hasToggleOnDisplay || display == CGMainDisplayID()) && items.allSatisfy { icon in
            icon.isOnScreen && MenuBarFit.contains(icon.frame, in: area, after: menuEnd)
        }
        return (items, fits)
    }

    func hiddenItemsExceedAvailableWidth(_ items: [MenuBarIcon], on screen: NSScreen) -> Bool {
        guard !items.isEmpty, let displayID = screen.displayID,
              let toggle = menuBarWindows(displayID: displayID)?.first(where: {
                  $0.icon.name == "MenuBarTidy.Toggle" && $0.icon.isOnScreen &&
                      screen.menuBarStatusArea.contains($0.icon.frame.center)
              })?.icon else { return false }

        let display = CGDisplayBounds(displayID)
        let leftEdge = max(screen.menuBarStatusArea.minX, applicationMenuEnd(in: display) ?? display.minX)
        let iconWidths = items.reduce(CGFloat.zero) { $0 + $1.frame.width }
        return iconWidths > max(0, toggle.frame.minX - leftEdge)
    }

    func withNativePreviews(_ items: [MenuBarIcon], refresh: Bool = true) -> [MenuBarIcon] {
        guard CGPreflightScreenCaptureAccess() else { return items }
        return items.map { icon in
            var icon = icon
            if (refresh || icon.image == nil), let image = StatusItemImage.capture(icon.id) {
                icon.image = image
            }
            return icon
        }
    }

    func pressOverflowItem(_ item: MenuBarIcon, on screen: NSScreen) -> String? {
        guard AXIsProcessTrusted() else { return "Accessibility access is required to open this item" }
        guard let displayID = screen.displayID,
              let current = menuBarWindows(displayID: displayID)?.first(where: { $0.icon.id == item.id })?.icon
        else { return "Couldn’t find \(item.name) in the menu bar" }
        // AXPress targets the status item directly, including items covered by
        // application menus or the camera housing after the divider expands.
        let entries = accessibleItemNames()
        let match = entries.first { $0.position.distance(to: current.frame.center) < 6 }
            ?? item.identity.flatMap { identity in entries.first { $0.identity == identity } }
        guard let match, AXUIElementPerformAction(match.element, kAXPressAction as CFString) == .success else {
            return "Couldn’t open \(item.name)"
        }
        return nil
    }

}

private final class MenuBarMoveCursor {
    private var restorePoint: CGPoint
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private let tag: Int64
    private(set) var receivedUp = false

    init?(tag: Int64) {
        self.tag = tag
        guard let point = CGEvent(source: nil)?.location else { return nil }
        restorePoint = point
        let mask = [CGEventType.leftMouseUp, .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                if let context, type != .tapDisabledByTimeout, type != .tapDisabledByUserInput {
                    let cursor = Unmanaged<MenuBarMoveCursor>.fromOpaque(context).takeUnretainedValue()
                    if event.getIntegerValueField(.eventSourceUserData) == cursor.tag {
                        if type == .leftMouseUp { cursor.receivedUp = true }
                        return Unmanaged.passUnretained(event)
                    }
                    if type == .leftMouseUp { return Unmanaged.passUnretained(event) }
                    cursor.restorePoint.x += event.getDoubleValueField(.mouseEventDeltaX)
                    cursor.restorePoint.y += event.getDoubleValueField(.mouseEventDeltaY)
                    // Apply this delta at restoration; delivering it mid-drag would move the item.
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return nil }
        guard CGDisplayHideCursor(CGMainDisplayID()) == .success else {
            CFMachPortInvalidate(tap)
            return nil
        }
        self.tap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func restore() {
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if CGWarpMouseCursorPosition(restorePoint) != .success {
            CGWarpMouseCursorPosition(restorePoint)
        }
        CGDisplayShowCursor(CGMainDisplayID())
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

private struct LayoutSnapshot {
    let groups: [LayoutGroup: [MenuBarIcon]]
    let hidden: MenuBarIcon
    let alwaysHidden: MenuBarIcon
    let display: CGRect
    let observedWindows: [CGWindowID]

    var iconsByID: [CGWindowID: MenuBarIcon] {
        Dictionary(uniqueKeysWithValues: groups.values.joined().map { ($0.id, $0) })
    }

    func containsMove(_ id: CGWindowID, to group: LayoutGroup, before anchor: CGWindowID?) -> Bool {
        let icons = groups[group, default: []]
        guard let index = icons.firstIndex(where: { $0.id == id }) else { return false }
        let next = icons.dropFirst(index + 1).first(where: \.isMovable)
        return next?.id == anchor
    }

    func destination(in group: LayoutGroup, before anchor: CGWindowID?) -> CGPoint? {
        let icons = groups[group, default: []]
        if let anchor {
            guard let frame = icons.first(where: { $0.id == anchor })?.frame else { return nil }
            return CGPoint(x: frame.minX + frame.width * 0.25, y: frame.midY)
        }
        if group != .visible {
            let frame = group == .hidden ? hidden.frame : alwaysHidden.frame
            return CGPoint(x: frame.minX + frame.width * 0.25, y: frame.midY)
        }
        if let frame = icons.last(where: \.isMovable)?.frame {
            return CGPoint(x: frame.maxX - frame.width * 0.25, y: frame.midY)
        }
        if let frame = icons.first?.frame, display.contains(frame.center) {
            return CGPoint(x: frame.minX + frame.width * 0.25, y: frame.midY)
        }
        return CGPoint(x: hidden.frame.maxX - hidden.frame.width * 0.25, y: hidden.frame.midY)
    }
}

private typealias MenuBarWindow = (icon: MenuBarIcon, layer: Int, owner: pid_t)

private func menuBarWindows(displayID: CGDirectDisplayID = CGMainDisplayID()) -> [MenuBarWindow]? {
    guard let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else { return nil }
    let display = CGDisplayBounds(displayID)
    return windows.compactMap { window in
        guard let id = window[kCGWindowNumber as String] as? CGWindowID,
              let layer = window[kCGWindowLayer as String] as? Int,
              let owner = window[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              abs(frame.minY - display.minY) < 2,
              frame.height >= 18, frame.height <= 50, frame.width > 1 else { return nil }
        let title = window[kCGWindowName as String] as? String
        let ownerName = window[kCGWindowOwnerName as String] as? String
        let name = title.flatMap { $0.isEmpty || $0.hasPrefix("Item-") ? nil : $0 }
            ?? (ownerName == "Control Center" ? nil : ownerName) ?? "Menu bar item"
        let fixed = ["Clock", "BentoBox", "AudioVideoModule", "StatusIndicator"]
        let isSystemFixed = fixed.contains { name.hasPrefix($0) }
        return (MenuBarIcon(id: id, name: name, frame: frame,
                            isMovable: !isSystemFixed, isSystemFixed: isSystemFixed,
                            isOnScreen: window[kCGWindowIsOnscreen as String] as? Bool ?? false), layer, owner)
    }
}

@MainActor
private func controlWindow(_ name: String, in windows: [MenuBarWindow],
                           controller: MenuBarController) -> MenuBarWindow? {
    if let named = windows.first(where: { $0.icon.name == name }) { return named }
    guard let frame = controller.statusItemPosition(named: name) else { return nil }
    // Tahoe exports third-party status item windows under Control Center's PID.
    let statusOwner = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.processIdentifier
    return windows.first {
        ($0.owner == ProcessInfo.processInfo.processIdentifier || $0.owner == statusOwner)
            && abs($0.icon.frame.midX - frame.midX) < 2
            && abs($0.icon.frame.width - frame.width) < 18
    }
}

@MainActor
private func readLayout(_ controller: MenuBarController, cachedNames: [CGWindowID: MenuBarIcon]?,
                        displayID: CGDirectDisplayID = CGMainDisplayID()) -> LayoutSnapshot? {
    guard let windows = menuBarWindows(displayID: displayID),
          let hiddenWindow = controlWindow(MenuBarController.hiddenName, in: windows, controller: controller),
          let alwaysHiddenWindow = controlWindow(MenuBarController.alwaysHiddenName, in: windows, controller: controller),
          alwaysHiddenWindow.icon.frame.minX < hiddenWindow.icon.frame.minX
    else { return nil }

    let hidden = hiddenWindow.icon
    let display = CGDisplayBounds(displayID)
    let candidates = windows.filter { $0.layer == hiddenWindow.layer }.map(\.icon)
    let toggle = controlWindow("MenuBarTidy.Toggle", in: windows, controller: controller)?.icon
    let alwaysHidden = alwaysHiddenWindow.icon
    let excluded = Set([hidden.id, alwaysHidden.id, toggle?.id].compactMap { $0 })
    var groups: [LayoutGroup: [MenuBarIcon]] = [:]
    let owners = Dictionary(uniqueKeysWithValues: windows.map { ($0.icon.id, $0.owner) })
    let names = cachedNames == nil && AXIsProcessTrusted() ? accessibleItemNames() : []
    for (index, candidate) in candidates
        .filter({ !excluded.contains($0.id) && !$0.name.hasPrefix("AudioVideoModule")
            && !$0.name.hasPrefix("StatusIndicator") })
        .sorted(by: { $0.frame.minX < $1.frame.minX }).enumerated() {
        var icon = candidate
        let accessible = names.first {
            abs($0.position.x - icon.frame.midX) < 5 && abs($0.position.y - icon.frame.midY) < 5
        }
        if icon.name == "Menu bar item" {
            icon.name = cachedNames?[icon.id]?.name ?? accessible?.name ?? "Menu bar item \(index + 1)"
        }
        let owner = owners[icon.id].flatMap { NSRunningApplication(processIdentifier: $0) }
        icon.appName = accessible?.appName ?? cachedNames?[icon.id]?.appName
        if icon.appName == nil, let owner, let bundle = owner.bundleIdentifier,
           !bundle.hasPrefix("com.apple.") {
            icon.appName = owner.localizedName
        }
        if icon.isMovable {
            icon.identity = cachedNames?[icon.id]?.identity ?? accessible?.identity
            // On macOS versions that expose the originating process, use it when AX has no match.
            if icon.identity == nil, let pid = owners[icon.id],
               let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
               !bundle.hasPrefix("com.apple."), pid != ProcessInfo.processInfo.processIdentifier,
               icon.name != "Menu bar item \(index + 1)" {
                icon.identity = bundle
            }
        }
        let group: LayoutGroup
        if !icon.isMovable || icon.frame.minX >= hidden.frame.minX {
            group = .visible
        } else if icon.frame.minX < alwaysHidden.frame.minX {
            group = .alwaysHidden
        } else {
            group = .hidden
        }
        if !display.contains(icon.frame.center) { icon.isMovable = false }
        groups[group, default: []].append(icon)
    }
    let identities = groups.values.joined().compactMap(\.identity)
    let duplicates = Set(Dictionary(grouping: identities, by: { $0 }).filter { $0.value.count > 1 }.keys)
    if !duplicates.isEmpty {
        groups = groups.mapValues { icons in
            icons.map { icon in
                var icon = icon
                if let identity = icon.identity, duplicates.contains(identity) { icon.identity = nil }
                return icon
            }
        }
    }
    return LayoutSnapshot(groups: groups, hidden: hidden, alwaysHidden: alwaysHidden, display: display,
                          observedWindows: trackedWindows(in: windows, layer: hiddenWindow.layer))
}

private func trackedWindows(in windows: [MenuBarWindow], layer: Int) -> [CGWindowID] {
    // Include divider IDs so crossing a divider also changes the observed order.
    windows.filter { $0.layer == layer && $0.icon.isMovable }
        .sorted {
            if $0.icon.frame.minX == $1.icon.frame.minX { return $0.icon.id < $1.icon.id }
            return $0.icon.frame.minX < $1.icon.frame.minX
        }
        .map(\.icon.id)
}

@MainActor
private func accessibleItemNames() -> [(position: CGPoint, name: String, identity: String?, element: AXUIElement, appName: String?)] {
    func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }

    return NSWorkspace.shared.runningApplications.flatMap { app -> [(CGPoint, String, String?, AXUIElement, String?)] in
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return [] }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.07)
        guard let bar = attribute(element, "AXExtrasMenuBar"),
              CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let children = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return children.compactMap { child in
            guard let position = attribute(child, kAXPositionAttribute),
                  let size = attribute(child, kAXSizeAttribute),
                  CFGetTypeID(position) == AXValueGetTypeID(),
                  CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero
            var extent = CGSize.zero
            guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
                  AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
            let name = [kAXDescriptionAttribute, kAXTitleAttribute]
                .compactMap { attribute(child, $0) as? String }.first { !$0.isEmpty }
                ?? (app.bundleIdentifier == "com.apple.controlcenter" ? nil : app.localizedName)
            guard let name else { return nil }
            let bundle = app.bundleIdentifier
            let identifier = attribute(child, kAXIdentifierAttribute) as? String
            let title = attribute(child, kAXTitleAttribute) as? String
            let identity = bundle.flatMap { bundle -> String? in
                guard !bundle.hasPrefix("com.apple.") else { return nil }
                if children.count == 1 { return bundle }
                return [identifier, title].compactMap { $0 }.first { !$0.isEmpty }.map { bundle + ":" + $0 }
            }
            let appName = bundle.flatMap { $0.hasPrefix("com.apple.") ? nil : app.localizedName }
            return (CGPoint(x: point.x + extent.width / 2, y: point.y + extent.height / 2), name, identity, child, appName)
        }
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}

@MainActor
private enum StatusItemImage {
    private typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?

    // ScreenCaptureKit cannot capture these windows when WindowServer places
    // them off screen. Look up the legacy window-only API at runtime.
    private static let captureWindow: Capture? = {
        guard let framework = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let symbol = dlsym(framework, "CGWindowListCreateImageFromArray") else { return nil }
        return unsafeBitCast(symbol, to: Capture.self)
    }()

    static func capture(_ id: CGWindowID) -> NSImage? {
        var window = UnsafeRawPointer(bitPattern: UInt(id))
        guard let captureWindow, let ids = CFArrayCreate(nil, &window, 1, nil),
              let image = captureWindow(.null, ids, CGWindowImageOption.boundsIgnoreFraming.rawValue)?
                .takeRetainedValue(), image.width > 1, image.height > 1 else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

enum MenuBarFit {
    static func contains(_ frame: CGRect, in safeArea: CGRect, after menuEnd: CGFloat?) -> Bool {
        frame.minX >= max(safeArea.minX, menuEnd ?? safeArea.minX)
            && frame.maxX <= safeArea.maxX
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var menuBarHeight: CGFloat {
        let reservedHeight = frame.maxY - visibleFrame.maxY
        if reservedHeight > 0 { return reservedHeight }
        return auxiliaryTopRightArea?.height ?? NSStatusBar.system.thickness
    }

    var menuBarStatusArea: CGRect {
        guard let displayID else { return .zero }
        let display = CGDisplayBounds(displayID)
        guard safeAreaInsets.top > 0, let right = auxiliaryTopRightArea else { return display }
        return CGRect(x: display.minX + right.minX - frame.minX, y: display.minY,
                      width: right.width, height: right.height)
    }
}

@MainActor
private func applicationMenuEnd(in display: CGRect) -> CGFloat? {
    guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
          pid != ProcessInfo.processInfo.processIdentifier else { return nil }
    let application = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(application, 0.07)
    func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &result)
        return result
    }
    guard let bar = value(application, kAXMenuBarAttribute),
          CFGetTypeID(bar) == AXUIElementGetTypeID(),
          let items = value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    return items.compactMap { item -> CGFloat? in
        guard let position = value(item, kAXPositionAttribute),
              let size = value(item, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(),
              CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent),
              extent.width > 0, abs(origin.y - display.minY) < 5,
              origin.x >= display.minX, origin.x < display.maxX else { return nil }
        return origin.x + extent.width
    }.max()
}

private enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case layout = "Menu Bar Layout"
    case permissions = "Permissions"
    case about = "About"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .layout: "rectangle.topthird.inset.filled"
        case .permissions: "lock.shield"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var selection: SettingsPage? = .general

    private static let buildTimestamp: String? = {
        guard let url = Bundle.main.url(forResource: "BuildTimestamp", withExtension: "txt"),
              let contents = try? String(contentsOf: url, encoding: .utf8),
              let date = ISO8601DateFormatter().date(from: contents.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }()

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: $selection) { page in
                Label(model.language.text(page.rawValue), systemImage: page.symbol).tag(page)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 175, ideal: 195)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(model.language.text((selection ?? .general).rawValue))
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)

                        if (selection ?? .general) == .general, let timestamp = Self.buildTimestamp {
                            Text(timestamp)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .help(model.language.text("Build time in your local time zone"))
                                .accessibilityLabel("Built \(timestamp)")
                        }
                    }

                    switch selection ?? .general {
                    case .general: general
                    case .layout: layout
                    case .permissions: permissions
                    case .about: about
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(28)
            }
        }
        .onAppear { model.refreshStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshStatus()
            if selection == .layout { model.refreshLayout() }
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(model.language.text("Language"), selection: $model.language) {
                ForEach(InterfaceLanguage.allCases, id: \.self) { language in
                    Text(model.language.text(language.rawValue)).tag(language)
                }
            }
            .pickerStyle(.menu)

            Picker(model.language.text("Theme"), selection: $model.theme) {
                ForEach(InterfaceTheme.allCases, id: \.self) { theme in
                    Text(model.language.text(theme.rawValue)).tag(theme)
                }
            }
            .pickerStyle(.menu)

            Picker(model.language.text("Divider Icon"), selection: $model.dividerIcon) {
                ForEach(DividerIcon.allCases) { icon in
                    Label {
                        Text(model.language.text(icon.rawValue))
                    } icon: {
                        if icon == .ellipsis {
                            Image(nsImage: DividerIcon.ellipsisImage)
                        } else {
                            Image(systemName: icon.symbol(collapsed: true))
                        }
                    }
                    .tag(icon)
                }
            }
            .pickerStyle(.menu)

            Toggle(model.language.text("Launch at Login"), isOn: Binding(
                get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                set: { model.setLogin($0) }
            ))
            .toggleStyle(.switch)

            if model.loginStatus == .requiresApproval {
                Button(model.language.text("Approve in System Settings"), action: model.openLoginSettings)
            }
            if let error = model.loginError {
                Text(error).foregroundStyle(.red)
            }
        }
    }

    private var layout: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(model.language.text("Drag icons to move them between groups or change their order."))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.working { ProgressView().controlSize(.small) }
                Button(model.language.text("Refresh"), systemImage: "arrow.clockwise", action: model.refreshLayout)
                    .disabled(model.working)
            }

            Label(model.language.text("Tidy simulates a ⌘-drag in the macOS menu bar to apply your layout. Your pointer may briefly shift while macOS processes that drag."),
                  systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !model.accessibility {
                Button(model.language.text("Enable Accessibility to arrange icons")) { selection = .permissions }
            }
            if let message = model.layoutMessage {
                Text(model.language.text(message)).foregroundStyle(.secondary)
            }
            ForEach(LayoutGroup.allCases, id: \.self) { group in
                LayoutStrip(
                    group: group,
                    icons: model.groups[group, default: []],
                    model: model
                )
            }
        }
        .onAppear { model.setLayoutOpen(true) }
        .onDisappear { model.setLayoutOpen(false) }
    }

    private var permissions: some View {
        VStack(spacing: 16) {
            permission(model.language.text("Accessibility"), detail: model.language.text("Move menu bar icons from the layout editor."),
                       granted: model.accessibility, request: model.requestAccessibility)
            Divider()
            permission(model.language.text("Screen Recording"), detail: model.language.text("Show live menu bar icons in the layout editor."),
                       granted: model.screenRecording, request: model.requestScreenRecording)
        }
    }

    private func permission(_ name: String, detail: String, granted: Bool,
                            request: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                Text(detail).foregroundStyle(.secondary)
                Label(model.language.text(granted ? "Granted" : "Not Granted"),
                      systemImage: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(granted ? Color.green : Color.orange)
            }
            Spacer()
            if !granted { Button(model.language.text("Grant Access…"), action: request) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Menu Bar Tidy").font(.largeTitle.bold())
            Text("Powered by Stone Wang").foregroundStyle(.secondary)
        }
    }
}

private struct LayoutStrip: View {
    let group: LayoutGroup
    let icons: [MenuBarIcon]
    @ObservedObject var model: SettingsModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [CGWindowID: CGRect] = [:]
    @State private var insertion: LayoutInsertion?
    @State private var hoveredIconID: CGWindowID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.language.text(group.rawValue)).font(.headline).accessibilityAddTraits(.isHeader)
            GeometryReader { geometry in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        if group == .visible {
                            Label(model.language.text("New icons appear here"), systemImage: "plus")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.87))
                                .padding(.leading, 6)
                                .padding(.trailing, 16)
                                .frame(minHeight: 36)
                                .overlay(alignment: .topTrailing) { lockBadge }
                                .help(model.language.text("New icons appear here · Fixed position"))
                            (model.dividerIcon == .ellipsis
                                ? Image(nsImage: DividerIcon.ellipsisImage)
                                : Image(systemName: model.dividerIcon.symbol(collapsed: true)))
                                .font(.system(size: model.dividerIcon == .dot ? 7 : 13,
                                              weight: model.dividerIcon == .ellipsis ? .semibold : .regular))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 36)
                                .overlay(alignment: .topTrailing) { lockBadge }
                                .accessibilityLabel("Divider Icon, \(model.dividerIcon.rawValue)")
                                .help(model.language.text("Divider Icon · Fixed position"))
                        }
                        ForEach(icons) { icon in
                            tile(icon)
                                .onHover { hovering in
                                    if hovering {
                                        hoveredIconID = icon.id
                                    } else if hoveredIconID == icon.id {
                                        hoveredIconID = nil
                                    }
                                }
                                .offset(x: shift(for: icon))
                                .anchorPreference(key: HoverIconAnchor.self, value: .bounds) {
                                    icon.id == hoveredIconID ? $0 : nil
                                }
                                .transition(.scale(scale: 0.85).combined(with: .opacity))
                                .background {
                                    GeometryReader { tile in
                                        Color.clear.preference(
                                            key: LayoutTileFrames.self,
                                            value: [icon.id: tile.frame(in: .named(group))]
                                        )
                                    }
                                }
                        }
                        if icons.isEmpty && group != .visible {
                            Text(model.language.text("Drop icons here"))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.87))
                                .padding(.horizontal, 5)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: icons.map(\.id))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: insertion?.anchor)
                    .padding(.horizontal, 14)
                    .frame(minWidth: geometry.size.width, minHeight: 54)
                    .coordinateSpace(name: group)
                    .contentShape(Rectangle())
                    .overlay(alignment: .leading) {
                        if let insertion {
                            Capsule()
                                .fill(.white)
                                .frame(width: 3, height: 30)
                                .offset(x: insertion.x - 1.5)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .onPreferenceChange(LayoutTileFrames.self) { frames = $0 }
                    .onDrop(of: [LayoutDrop.type], delegate: LayoutDrop(
                        isEnabled: model.canDrag,
                        findInsertion: { insertion(at: $0, viewportWidth: geometry.size.width) },
                        showInsertion: { if insertion != $0 { insertion = $0 } },
                        accept: { token, anchor in model.acceptDrop([token], in: group, before: anchor) }
                    ))
                }
                .defaultScrollAnchor(.trailing, for: .initialOffset)
                .scrollIndicators(.automatic)
            }
            .onChange(of: model.working) { if model.working { insertion = nil } }
            .task(id: insertion != nil) {
                // AppKit can end a drag outside this destination without sending dropExited.
                guard insertion != nil else { return }
                while !Task.isCancelled {
                    if !CGEventSource.buttonState(.combinedSessionState, button: .left) {
                        insertion = nil
                        return
                    }
                    do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
                }
            }
            .frame(height: 54)
            .background(
                colorScheme == .dark
                    ? Color(red: 0.25, green: 0.20, blue: 0.51)
                    : Color(red: 0.40, green: 0.32, blue: 0.72),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlayPreferenceValue(HoverIconAnchor.self) { anchor in
                GeometryReader { geometry in
                    if let anchor, let icon = icons.first(where: { $0.id == hoveredIconID }),
                       insertion == nil {
                        let frame = geometry[anchor]
                        if frame.maxX > 0, frame.minX < geometry.size.width {
                            HoverLabelLayout(iconCenter: frame.midX, iconTop: frame.minY) {
                                Text(hoverLabel(for: icon))
                                    .font(.caption)
                                    .lineLimit(1)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    // Visual offsets keep insertion hit targets stable while the pointer moves.
    private func shift(for icon: MenuBarIcon) -> CGFloat {
        guard let insertion, icon.isMovable, let frame = frames[icon.id] else { return 0 }
        return frame.midX < insertion.x ? -6 : 6
    }

    private func insertion(at x: CGFloat, viewportWidth: CGFloat) -> LayoutInsertion {
        let movable = icons.filter(\.isMovable).compactMap { icon in
            frames[icon.id].map { (icon.id, $0) }
        }
        if let (id, frame) = movable.first(where: { x < $0.1.midX }) {
            return LayoutInsertion(anchor: id, x: frame.minX - 4)
        }
        let end = movable.last?.1.maxX ?? frames.values.map(\.maxX).max() ?? (viewportWidth - 16)
        return LayoutInsertion(anchor: nil, x: end + 4)
    }

    private var lockBadge: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(3)
            .background(.black.opacity(0.3), in: Circle())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func hoverLabel(for icon: MenuBarIcon) -> String {
        if icon.isSystemFixed { return "\(icon.displayName) · \(model.language.text("Fixed by macOS"))" }
        if !icon.isMovable { return "\(icon.displayName) · \(model.language.text("Unavailable for dragging"))" }
        return icon.displayName
    }

    @ViewBuilder private func tile(_ icon: MenuBarIcon) -> some View {
        let content = Group {
            if let image = icon.image {
                NativeStatusItemPreview(item: icon, image: image)
            } else {
                Label(icon.displayName, systemImage: "app.dashed")
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(6)
            }
        }
        .frame(minHeight: 36)
        .overlay(alignment: .topTrailing) {
            if icon.isSystemFixed {
                lockBadge
            } else if icon.isNew {
                Text("NEW")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(.blue, in: Capsule())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(icon.isNew ? "\(icon.displayName), new" : icon.displayName)
        .accessibilityHint(icon.isSystemFixed ? model.language.text("Fixed by macOS") : "")
        .contentShape(Rectangle())

        if icon.isMovable && model.canDrag {
            let token = model.dragToken(for: icon)
            content.onDrag { LayoutDrop.provider(for: token) }
        } else {
            content
        }
    }
}

private struct HoverIconAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

private struct HoverLabelLayout: Layout {
    let iconCenter: CGFloat
    let iconTop: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let label = subviews.first else { return }
        let width = min(label.sizeThatFits(.unspecified).width, bounds.width)
        let x = min(max(iconCenter - width / 2, 0), bounds.width - width)
        label.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + iconTop - 3),
                    anchor: .bottomLeading, proposal: ProposedViewSize(width: width, height: nil))
    }
}

private struct LayoutTileFrames: PreferenceKey {
    static let defaultValue: [CGWindowID: CGRect] = [:]

    static func reduce(value: inout [CGWindowID: CGRect], nextValue: () -> [CGWindowID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct LayoutInsertion: Equatable {
    let anchor: CGWindowID?
    let x: CGFloat
}

private struct LayoutDrop: DropDelegate {
    nonisolated static let type = UTType.plainText.identifier

    let isEnabled: Bool
    let findInsertion: @MainActor (CGFloat) -> LayoutInsertion
    let showInsertion: @MainActor (LayoutInsertion?) -> Void
    let accept: @MainActor @Sendable (String, CGWindowID?) -> Bool

    nonisolated static func provider(for token: String) -> NSItemProvider {
        NSItemProvider(object: token as NSString)
    }

    func validateDrop(info: DropInfo) -> Bool {
        isEnabled && info.hasItemsConforming(to: [Self.type])
    }

    func dropEntered(info: DropInfo) {
        showInsertion(findInsertion(info.location.x))
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        showInsertion(findInsertion(info.location.x))
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        showInsertion(nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        showInsertion(nil)
        guard isEnabled, let provider = info.itemProviders(for: [Self.type]).first else { return false }
        let anchor = findInsertion(info.location.x).anchor
        let accept = accept
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let token = object as? String else { return }
            Task { @MainActor in _ = accept(token, anchor) }
        }
        return true
    }
}
