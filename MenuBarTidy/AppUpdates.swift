import AppKit
import Combine
import Sparkle

@MainActor
final class AppUpdates: NSObject, ObservableObject, SPUUserDriver, SPUUpdaterDelegate {
    @Published private(set) var available = false
    @Published private(set) var automatic = true

    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                          userDriver: self, delegate: self)
    private var manualCheckPending = false
    private var panel: NSPanel?
    private var progress: NSProgressIndicator?
    private var receivedBytes: UInt64 = 0
    private var expectedBytes: UInt64 = 0
    private var actionHandlers: [() -> Void] = []
    var language: InterfaceLanguage = .system
    var hasOpenWindow: Bool { panel?.isVisible == true }

    func start() {
        guard let address = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: address), let host = url.host,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else { return }
        #if DEBUG
        guard (url.scheme == "http" || url.scheme == "https"), host == "127.0.0.1" else { return }
        #else
        guard url.scheme == "https", !host.isEmpty else { return }
        #endif
        do {
            try updater.start()
            automatic = updater.automaticallyChecksForUpdates
            available = true
        } catch {
            NSLog("Could not start Sparkle: %@", error.localizedDescription)
        }
    }

    func setAutomatic(_ enabled: Bool) {
        guard available else { return }
        updater.automaticallyChecksForUpdates = enabled
        automatic = updater.automaticallyChecksForUpdates
    }

    func check() {
        guard available else {
            message("Check for Updates…", detail: localized("The update feed is not configured."))
            return
        }
        if updater.canCheckForUpdates {
            updater.checkForUpdates()
        } else if panel != nil {
            showUpdateInFocus()
        } else {
            manualCheckPending = true
            show("Checking for Updates…", showsProgress: true, actions: [("Cancel", { [weak self] in
                self?.manualCheckPending = false
                self?.dismissUpdateInstallation()
            })])
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
                 error: (any Error)?) {
        guard manualCheckPending else { return }
        manualCheckPending = false
        updater.checkForUpdates()
    }

    func show(_ request: SPUUpdatePermissionRequest,
                                     reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: automatic, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        show("Checking for Updates…", showsProgress: true, actions: [("Cancel", cancellation)])
    }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        manualCheckPending = false
        let checkbox = NSButton(checkboxWithTitle: localized("Stop checking for updates automatically"),
                                target: nil, action: nil)
        let hint = label(localized("You can turn automatic checks back on in About."))
        hint.textColor = .secondaryLabelColor
        let description = item.itemDescription ?? localized("No release notes are available.")
        let notes = NSTextView()
        notes.isEditable = false
        notes.font = .systemFont(ofSize: NSFont.systemFontSize)
        notes.string = description
        notes.isVerticallyResizable = true
        notes.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = notes
        scroll.heightAnchor.constraint(equalToConstant: 160).isActive = true

        func respond(_ choice: SPUUserUpdateChoice) {
            if checkbox.state == .on { setAutomatic(false) }
            reply(choice)
        }

        let actions: [(String, () -> Void)] = [
            ("Skip This Version", { respond(.skip) }),
            ("Later", { respond(.dismiss) })
        ]
        if item.isInformationOnlyUpdate {
            show("Update Available", detail: item.displayVersionString, extra: [scroll, checkbox, hint],
                 actions: actions)
        } else {
            show("Update Available", detail: item.displayVersionString, extra: [scroll, checkbox, hint],
                 actions: actions + [("Install Update", { respond(.install) })])
        }
    }

    // The release script embeds plain text in the signed appcast.
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        let updateError = error as NSError
        let reason = updateError.userInfo[SPUNoUpdateFoundReasonKey] as? Int ?? -1
        let latest = updateError.userInfo[SPULatestAppcastItemFoundKey] as? SUAppcastItem
        if reason == SPUNoUpdateFoundReason.systemIsTooOld.rawValue {
            let required = latest?.minimumSystemVersion ?? "?"
            message("This Update Requires a Newer macOS", detail: "macOS \(required)",
                    acknowledgement: acknowledgement)
        } else if reason == SPUNoUpdateFoundReason.systemIsTooNew.rawValue ||
                    reason == SPUNoUpdateFoundReason.hardwareDoesNotSupportARM64.rawValue {
            message("This Update Is Incompatible", detail: updateError.localizedRecoverySuggestion,
                    acknowledgement: acknowledgement)
        } else {
            message("You’re Up to Date", acknowledgement: acknowledgement)
        }
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        message("Update Failed", detail: error.localizedDescription, acknowledgement: acknowledgement)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        receivedBytes = 0
        expectedBytes = 0
        show("Downloading Update…", showsProgress: true, actions: [("Cancel", cancellation)])
    }

    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) {
        expectedBytes = length
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedBytes += length
        guard expectedBytes > 0 else { return }
        setProgress(Double(receivedBytes) / Double(expectedBytes))
    }

    func showDownloadDidStartExtractingUpdate() {
        show("Verifying and Preparing Update…", showsProgress: true)
    }

    func showExtractionReceivedProgress(_ value: Double) {
        setProgress(value)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        show("Update Ready to Install", actions: [
            ("Later", { reply(.skip) }),
            ("Install and Restart", { reply(.install) })
        ])
    }

    func showInstallingUpdate(withApplicationTerminated terminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {
        show("Installing Update…", showsProgress: true,
             actions: terminated ? [] : [("Retry", retryTerminatingApplication)])
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        panel?.orderOut(nil)
        panel = nil
        progress = nil
        actionHandlers.removeAll()
    }

    func showUpdateInFocus() {
        guard let panel else { return }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        if !NSApp.isActive { panel.orderFrontRegardless() }
    }

    private func message(_ title: String, detail: String? = nil, acknowledgement: (() -> Void)? = nil) {
        show(title, detail: detail, actions: [("OK", { [weak self] in
            self?.dismissUpdateInstallation()
            acknowledgement?()
        })])
    }

    private func setProgress(_ value: Double) {
        guard let progress else { return }
        if progress.isIndeterminate {
            progress.stopAnimation(nil)
            progress.isIndeterminate = false
        }
        progress.doubleValue = min(1, max(0, value))
    }

    private func localized(_ text: String) -> String { language.text(text) }

    private func label(_ title: String) -> NSTextField {
        NSTextField(wrappingLabelWithString: title)
    }

    private func show(_ title: String, detail: String? = nil, extra: [NSView] = [],
                      showsProgress: Bool = false, actions: [(String, () -> Void)] = []) {
        let window = panel ?? NSPanel(contentRect: .zero, styleMask: [.titled],
                                      backing: .buffered, defer: false)
        window.title = localized("Software Update")
        window.isFloatingPanel = true
        window.collectionBehavior = [.moveToActiveSpace]
        let heading = label(localized(title))
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        var rows: [NSView] = [heading]
        if let detail { rows.append(label(detail)) }
        rows.append(contentsOf: extra)
        progress = nil
        if showsProgress {
            let indicator = NSProgressIndicator()
            indicator.maxValue = 1
            indicator.isIndeterminate = true
            indicator.startAnimation(nil)
            progress = indicator
            rows.append(indicator)
        }
        actionHandlers = actions.map(\.1)
        if !actions.isEmpty {
            let buttons = NSStackView()
            buttons.spacing = 8
            for (index, action) in actions.enumerated() {
                let button = NSButton(title: localized(action.0), target: self, action: #selector(performAction))
                button.bezelStyle = .rounded
                button.tag = index
                if index == actions.count - 1 { button.keyEquivalent = "\r" }
                buttons.addArrangedSubview(button)
            }
            rows.append(buttons)
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: 470)
        ])
        for row in rows where !(row is NSButton) && !(row is NSStackView) {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }
        window.contentView = content
        window.setContentSize(content.fittingSize)
        if panel == nil { window.center() }
        panel = window
        showUpdateInFocus()
    }

    @objc private func performAction(_ button: NSButton) {
        guard actionHandlers.indices.contains(button.tag) else { return }
        let action = actionHandlers[button.tag]
        actionHandlers.removeAll()
        action()
    }
}
