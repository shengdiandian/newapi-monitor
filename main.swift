import Cocoa

struct SiteConfig: Codable, Equatable {
    var id: String
    var name: String
    var url: String
    var token: String
}

struct AppSettings: Codable {
    var sites: [SiteConfig]
    var activeSiteId: String?
    var style: String
    var size: String
    var alwaysOnTop: Bool
    var showOnAllSpaces: Bool

    static let empty = AppSettings(
        sites: [],
        activeSiteId: nil,
        style: "system",
        size: "ultra",
        alwaysOnTop: true,
        showOnAllSpaces: true
    )
}

struct LegacyCredentials: Codable {
    let url: String
    let token: String
}

private struct LegacyCredentialFile: Codable {
    let credentials: LegacyCredentials
}

struct StatData: Codable {
    let rpm: Double
    let tpm: Double
}

struct StatResponse: Codable {
    let success: Bool
    let message: String?
    let data: StatData?
}

func configURL() -> URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/newapi-widget/config.json")
}

func writeSettings(_ settings: AppSettings) {
    let url = configURL()
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    } catch {
        NSLog("NewAPIMonitor: failed to save settings: %@", error.localizedDescription)
    }
}

func siteNameFromURL(_ rawURL: String) -> String {
    if let host = URL(string: rawURL)?.host, !host.isEmpty { return host }
    return "默认站点"
}

func loadSettings() -> AppSettings {
    let url = configURL()
    if let data = try? Data(contentsOf: url) {
        if let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
            return settings
        }
        if let legacy = try? JSONDecoder().decode(LegacyCredentials.self, from: data) {
            let site = SiteConfig(id: UUID().uuidString, name: siteNameFromURL(legacy.url), url: legacy.url, token: legacy.token)
            let settings = AppSettings(
                sites: [site],
                activeSiteId: site.id,
                style: "system",
                size: "ultra",
                alwaysOnTop: true,
                showOnAllSpaces: true
            )
            writeSettings(settings)
            return settings
        }
    }

    let store = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/plugins/store")
    if let files = try? FileManager.default.contentsOfDirectory(at: store, includingPropertiesForKeys: nil) {
        for file in files where file.lastPathComponent.hasPrefix("newapi-admin") && file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let legacy = try? JSONDecoder().decode(LegacyCredentialFile.self, from: data) {
                let site = SiteConfig(id: UUID().uuidString, name: siteNameFromURL(legacy.credentials.url), url: legacy.credentials.url, token: legacy.credentials.token)
                let settings = AppSettings(
                    sites: [site],
                    activeSiteId: site.id,
                    style: "system",
                    size: "ultra",
                    alwaysOnTop: true,
                    showOnAllSpaces: true
                )
                writeSettings(settings)
                return settings
            }
        }
    }
    return .empty
}

func formatNumber(_ raw: Double) -> String {
    let value = max(0, raw.rounded())
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 0
    formatter.groupingSeparator = ","
    formatter.groupingSize = 3
    return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)
}

struct LogItem: Codable {
    let username: String?
    let model_name: String?
    let prompt_tokens: Double?
    let completion_tokens: Double?
}

struct LogPageData: Codable {
    let items: [LogItem]?
    let total: Int?
}

struct LogListResponse: Codable {
    let success: Bool?
    let data: LogPageData?
}

struct RankingRow {
    let name: String
    let value: String
}

struct SizePreset {
    let height: CGFloat
    let minWidth: CGFloat
    let labelFont: CGFloat
    let numberFont: CGFloat
    let spacing: CGFloat
    let padding: CGFloat
    let separatorHeight: CGFloat
}

func sizePreset(_ key: String) -> SizePreset {
    switch key {
    case "small":
        return SizePreset(height: 34, minWidth: 148, labelFont: 10.5, numberFont: 14, spacing: 9, padding: 12, separatorHeight: 15)
    case "medium":
        return SizePreset(height: 42, minWidth: 180, labelFont: 12, numberFont: 17, spacing: 12, padding: 16, separatorHeight: 19)
    default:
        return SizePreset(height: 30, minWidth: 124, labelFont: 9, numberFont: 12, spacing: 6, padding: 8, separatorHeight: 12)
    }
}

final class PillView: NSView {
    var hasError = false {
        didSet { needsDisplay = true }
    }
    var onHover: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer = layer else { return }
        layer.cornerRadius = bounds.height / 2
        layer.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.97).cgColor
        layer.borderWidth = 1
        layer.borderColor = (hasError
            ? NSColor.systemRed.withAlphaComponent(0.65)
            : NSColor.separatorColor.withAlphaComponent(0.55)).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea = trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onHover?(false)
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = self.menu {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

final class RankingPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func update(users: [RankingRow], models: [RankingRow], loading: Bool, error: String?) -> NSSize {
        let width: CGFloat = 300
        let contentWidth: CGFloat = width - 28
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        root.wantsLayer = true
        root.layer?.cornerRadius = 12
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.98).cgColor
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.widthAnchor.constraint(equalToConstant: contentWidth),
        ])

        let title = NSTextField(labelWithString: "最近 60 秒实时排行")
        title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .labelColor
        stack.addArrangedSubview(title)
        let subtitle = NSTextField(labelWithString: "悬浮时每 5 秒刷新")
        subtitle.font = NSFont.systemFont(ofSize: 9.5)
        subtitle.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(subtitle)
        stack.setCustomSpacing(6, after: subtitle)

        func addSection(_ heading: String, rows: [RankingRow], emptyText: String) {
            let header = NSTextField(labelWithString: heading)
            header.font = NSFont.systemFont(ofSize: 10, weight: .medium)
            header.textColor = .secondaryLabelColor
            stack.addArrangedSubview(header)
            stack.setCustomSpacing(2, after: header)
            if rows.isEmpty {
                let empty = NSTextField(labelWithString: emptyText)
                empty.font = NSFont.systemFont(ofSize: 11)
                empty.textColor = .secondaryLabelColor
                stack.addArrangedSubview(empty)
                return
            }
            for (index, row) in rows.enumerated() {
                let rankLabel = NSTextField(labelWithString: "\(index + 1)")
                rankLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
                rankLabel.textColor = .tertiaryLabelColor
                rankLabel.alignment = .right
                rankLabel.translatesAutoresizingMaskIntoConstraints = false
                rankLabel.widthAnchor.constraint(equalToConstant: 16).isActive = true

                let nameLabel = NSTextField(labelWithString: row.name)
                nameLabel.font = NSFont.systemFont(ofSize: 11)
                nameLabel.textColor = .labelColor
                nameLabel.lineBreakMode = .byTruncatingTail
                nameLabel.toolTip = row.name
                nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                nameLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

                let valueLabel = NSTextField(labelWithString: row.value)
                valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
                valueLabel.textColor = .secondaryLabelColor
                valueLabel.alignment = .right
                valueLabel.setContentHuggingPriority(.required, for: .horizontal)
                valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

                let line = NSStackView(views: [rankLabel, nameLabel, valueLabel])
                line.orientation = .horizontal
                line.alignment = .centerY
                line.spacing = 6
                line.translatesAutoresizingMaskIntoConstraints = false
                line.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
                stack.addArrangedSubview(line)
            }
        }

        addSection("用户使用排行", rows: users, emptyText: loading ? "加载中…" : (error ?? "暂无数据"))
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
        divider.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        stack.addArrangedSubview(divider)
        stack.setCustomSpacing(8, after: divider)
        addSection("模型排行", rows: models, emptyText: loading ? "加载中…" : (error ?? "暂无数据"))

        root.layoutSubtreeIfNeeded()
        let height = ceil(stack.fittingSize.height) + 24
        root.frame = NSRect(x: 0, y: 0, width: width, height: height)
        contentView = root
        setFrame(NSRect(origin: frame.origin, size: NSSize(width: width, height: height)), display: false)
        return NSSize(width: width, height: height)
    }
}

final class SettingsWindow: NSWindow {
    var fields: [NSTextField] = []

    private func editMenu(for field: NSTextField) -> NSMenu {
        let menu = NSMenu()
        if !(field is NSSecureTextField) {
            menu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
            menu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        }
        menu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for item in menu.items { item.target = field.currentEditor() }
        return menu
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           let field = fields.first(where: { $0.currentEditor() === firstResponder }),
           editMenu(for: field).performKeyEquivalent(with: event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        // 输入框获得焦点后由系统编辑器接收右键，统一在窗口处理两种状态。
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)),
           let field = fields.first(where: { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) }),
           field.currentEditor() != nil || makeFirstResponder(field) {
            NSMenu.popUpContextMenu(editMenu(for: field), with: event, for: field)
            return
        }
        super.sendEvent(event)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private var menuBarItem: NSStatusItem?
    private let menuBarKey = "NewAPIMonitor.showInMenuBar"
    private var window: NSWindow!
    private var pill: PillView!
    private var rpmLabel: NSTextField!
    private var tpmLabel: NSTextField!
    private var stackView: NSStackView!
    private var separator: NSView!
    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!
    private var separatorHeightConstraint: NSLayoutConstraint!
    private var timer: Timer?
    private var settings = AppSettings.empty
    private var isRefreshing = false
    private var statusItem: NSMenuItem?
    private var currentRPM: String = "--"
    private var currentTPM: String = "--"

    private var rankingPanel: RankingPanel!
    private var rankingTimer: Timer?
    private var isHovering = false
    private var isRefreshingRankings = false
    private var rankingLoading = false
    private var rankingError: String?
    private var rankingUsers: [RankingRow] = []
    private var rankingModels: [RankingRow] = []
    private var lastRankingFetch = Date.distantPast
    private var rankingRequestSeq = 0

    private var settingsWindow: NSWindow?
    private var sitesTable: NSTableView?
    private var nameField: NSTextField?
    private var urlField: NSTextField?
    private var tokenField: NSSecureTextField?
    private var statusLabel: NSTextField?
    private var editingSiteId: String?

    private var preset: SizePreset { sizePreset(settings.size) }
    private var activeSite: SiteConfig? {
        if let id = settings.activeSiteId, let site = settings.sites.first(where: { $0.id == id }) {
            return site
        }
        return settings.sites.first
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        settings = loadSettings()
        if settings.activeSiteId == nil || !settings.sites.contains(where: { $0.id == settings.activeSiteId }) {
            settings.activeSiteId = settings.sites.first?.id
        }
        buildWindow()
        applyWindowBehavior()
        applyStyle()
        applySize(refreshStats: false)
        applyDisplayMode(menuBar: UserDefaults.standard.bool(forKey: menuBarKey))
        refresh()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowMoved),
            name: NSWindow.didMoveNotification,
            object: window
        )
    }

    private func applyDisplayMode(menuBar: Bool) {
        hoverChanged(false)
        if menuBar {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "NewAPIMonitor.statusItem"
            item.isVisible = true
            menuBarItem = item
            item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            item.button?.addTrackingArea(NSTrackingArea(rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
            window.orderOut(nil)
        } else {
            if let item = menuBarItem { NSStatusBar.system.removeStatusItem(item) }
            menuBarItem = nil
            window.orderFrontRegardless()
        }
        refreshLabels()
        refreshMenu()
    }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        guard let menuBar = sender.representedObject as? Bool, menuBar != (menuBarItem != nil) else { return }
        UserDefaults.standard.set(menuBar, forKey: menuBarKey)
        applyDisplayMode(menuBar: menuBar)
    }

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { hoverChanged(true) }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) { hoverChanged(false) }
    func menuWillOpen(_ menu: NSMenu) { hoverChanged(false) }

    private func buildWindow() {
        let preset = self.preset
        let pill = PillView(frame: NSRect(x: 0, y: 0, width: preset.minWidth, height: preset.height))
        pill.wantsLayer = true
        self.pill = pill

        let initialSize = NSSize(width: preset.minWidth, height: preset.height)
        let window = NSWindow(
            contentRect: NSRect(origin: originForWindow(size: initialSize), size: initialSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = pill
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        self.window = window

        rpmLabel = makeLabel(prefix: "RPM", value: currentRPM)
        tpmLabel = makeLabel(prefix: "TPM", value: currentTPM)

        let logoView = NSImageView()
        logoView.image = loadLogo()
        logoView.imageScaling = .scaleProportionallyUpOrDown
        logoView.translatesAutoresizingMaskIntoConstraints = false
        let logoSize: CGFloat = preset.height >= 40 ? 18 : 14
        NSLayoutConstraint.activate([
            logoView.widthAnchor.constraint(equalToConstant: logoSize),
            logoView.heightAnchor.constraint(equalToConstant: logoSize),
        ])

        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        self.separator = separator
        let separatorHeight = separator.heightAnchor.constraint(equalToConstant: preset.separatorHeight)
        separatorHeightConstraint = separatorHeight
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 1),
            separatorHeight,
        ])

        let stack = NSStackView(views: [logoView, rpmLabel, separator, tpmLabel])
        stackView = stack
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = preset.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(stack)
        leadingConstraint = stack.leadingAnchor.constraint(greaterThanOrEqualTo: pill.leadingAnchor, constant: preset.padding)
        trailingConstraint = stack.trailingAnchor.constraint(lessThanOrEqualTo: pill.trailingAnchor, constant: -preset.padding)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            leadingConstraint,
            trailingConstraint,
        ])
        rankingPanel = RankingPanel()
        pill.onHover = { [weak self] inside in self?.hoverChanged(inside) }
    }

    private func loadLogo() -> NSImage? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("icon.png"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("assets/icon.png"),
        ].compactMap { $0 }
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let image = NSImage(contentsOf: url) { return image }
        }
        return nil
    }

    private func makeLabel(prefix: String, value: String) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.isSelectable = false
        label.setContentHuggingPriority(.required, for: .horizontal)
        setLabel(label, prefix: prefix, value: value)
        return label
    }

    private func setLabel(_ label: NSTextField, prefix: String, value: String) {
        let preset = self.preset
        let result = NSMutableAttributedString(
            string: prefix + " ",
            attributes: [
                .font: NSFont.systemFont(ofSize: preset.labelFont, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        result.append(NSAttributedString(
            string: value,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: preset.numberFont, weight: .bold),
                .foregroundColor: NSColor.labelColor,
            ]
        ))
        label.attributedStringValue = result
    }

    private func refreshLabels() {
        if let button = menuBarItem?.button {
            let warning = pill.hasError ? "! " : ""
            button.title = "\(warning)RPM \(currentRPM) TPM \(currentTPM)"
            return
        }
        setLabel(rpmLabel, prefix: "RPM", value: currentRPM)
        setLabel(tpmLabel, prefix: "TPM", value: currentTPM)
        resizeToFit()
    }

    private func applyStyle() {
        switch settings.style {
        case "light":
            window.appearance = NSAppearance(named: .aqua)
        case "dark":
            window.appearance = NSAppearance(named: .darkAqua)
        default:
            window.appearance = nil
        }
        pill.needsDisplay = true
        refreshLabels()
    }

    private func applySize(refreshStats: Bool = true) {
        let preset = self.preset
        stackView.spacing = preset.spacing
        leadingConstraint.constant = preset.padding
        trailingConstraint.constant = -preset.padding
        separatorHeightConstraint.constant = preset.separatorHeight
        if refreshStats {
            setLabel(rpmLabel, prefix: "RPM", value: currentRPM)
            setLabel(tpmLabel, prefix: "TPM", value: currentTPM)
        }
        resizeToFit()
    }

    private func resizeToFit() {
        let preset = self.preset
        let needed = ceil(stackView.fittingSize.width) + preset.padding * 2 + 4
        let width = max(preset.minWidth, needed)
        let old = window.frame
        guard abs(old.width - width) > 0.5 || abs(old.height - preset.height) > 0.5 else { return }
        let frame = NSRect(x: old.maxX - width, y: old.maxY - preset.height, width: width, height: preset.height)
        window.setFrame(frame, display: true)
        pill.needsDisplay = true
        window.invalidateShadow()
    }

    private func applyWindowBehavior() {
        window.level = settings.alwaysOnTop ? .floating : .normal
        window.collectionBehavior = settings.showOnAllSpaces
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : []
    }

    private func refreshMenu() {
        let menu = NSMenu()
        let status = NSMenuItem(title: statusItem?.title ?? "正在连接…", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        statusItem = status
        menu.addItem(.separator())

        let siteMenu = NSMenu()
        if settings.sites.isEmpty {
            let empty = NSMenuItem(title: "暂无站点", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            siteMenu.addItem(empty)
        } else {
            for site in settings.sites {
                let item = NSMenuItem(title: site.name, action: #selector(selectSite(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = site.id
                item.state = site.id == activeSite?.id ? .on : .off
                siteMenu.addItem(item)
            }
        }
        let siteRoot = NSMenuItem(title: "站点", action: nil, keyEquivalent: "")
        siteRoot.submenu = siteMenu
        menu.addItem(siteRoot)

        let manage = NSMenuItem(title: "管理站点…", action: #selector(openSettings), keyEquivalent: "")
        manage.target = self
        menu.addItem(manage)
        menu.addItem(.separator())

        let modes = NSMenu()
        for (useBar, title) in [(false, "悬浮窗显示"), (true, "状态栏显示")] {
            let item = modes.addItem(withTitle: title, action: #selector(selectDisplayMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = useBar
            item.state = useBar == (menuBarItem != nil) ? .on : .off
        }
        menu.addItem(withTitle: "显示模式", action: nil, keyEquivalent: "").submenu = modes
        if menuBarItem == nil { addWindowOptions(to: menu) }
        menu.addItem(.separator())

        let refreshItem = menu.addItem(withTitle: "立即刷新", action: #selector(refreshNow), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(.separator())
        let quitItem = menu.addItem(withTitle: "退出 NewAPI 悬浮条", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.delegate = self
        pill.menu = menu
        menuBarItem?.menu = menu
    }

    private func addWindowOptions(to menu: NSMenu) {
        let sizeMenu = NSMenu()
        for (key, title) in [("ultra", "超小"), ("small", "小"), ("medium", "中")] {
            let item = NSMenuItem(title: title, action: #selector(selectSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            item.state = settings.size == key ? .on : .off
            sizeMenu.addItem(item)
        }
        let sizeRoot = NSMenuItem(title: "尺寸", action: nil, keyEquivalent: "")
        sizeRoot.submenu = sizeMenu
        menu.addItem(sizeRoot)

        let styleMenu = NSMenu()
        for (key, title) in [("system", "跟随系统"), ("light", "浅色"), ("dark", "深色")] {
            let item = NSMenuItem(title: title, action: #selector(selectStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            item.state = settings.style == key ? .on : .off
            styleMenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: "样式", action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let top = NSMenuItem(title: "始终置顶", action: #selector(toggleAlwaysOnTop), keyEquivalent: "")
        top.target = self
        top.state = settings.alwaysOnTop ? .on : .off
        menu.addItem(top)

        let spaces = NSMenuItem(title: "所有桌面显示", action: #selector(toggleAllSpaces), keyEquivalent: "")
        spaces.target = self
        spaces.state = settings.showOnAllSpaces ? .on : .off
        menu.addItem(spaces)
    }

    private func originForWindow(size: NSSize) -> NSPoint {
        if let saved = UserDefaults.standard.string(forKey: "NewAPIMonitor.origin") {
            let point = NSPointFromString(saved)
            let rect = NSRect(origin: point, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                return point
            }
        }
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.maxX - size.width - 24, y: visible.maxY - size.height - 24)
    }

    @objc private func windowMoved() {
        UserDefaults.standard.set(NSStringFromPoint(window.frame.origin), forKey: "NewAPIMonitor.origin")
    }

    @objc private func refreshNow() {
        refresh()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func selectSite(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.activeSiteId = id
        writeSettings(settings)
        pill.hasError = false
        currentRPM = "--"
        currentTPM = "--"
        rankingUsers = []
        rankingModels = []
        rankingError = nil
        lastRankingFetch = Date.distantPast
        rankingPanel?.orderOut(nil)
        refreshLabels()
        statusItem?.title = "正在切换站点…"
        refreshMenu()
        refresh()
    }

    @objc private func selectSize(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        settings.size = key
        writeSettings(settings)
        applySize()
        refreshMenu()
    }

    @objc private func selectStyle(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        settings.style = key
        writeSettings(settings)
        applyStyle()
        refreshMenu()
    }

    @objc private func toggleAlwaysOnTop() {
        settings.alwaysOnTop.toggle()
        writeSettings(settings)
        applyWindowBehavior()
        refreshMenu()
    }

    @objc private func toggleAllSpaces() {
        settings.showOnAllSpaces.toggle()
        writeSettings(settings)
        applyWindowBehavior()
        refreshMenu()
    }

    private func hoverChanged(_ inside: Bool) {
        isHovering = inside
        rankingTimer?.invalidate()
        rankingTimer = nil
        if inside {
            showRankingPanel()
            if Date().timeIntervalSince(lastRankingFetch) > 4.5 || rankingError != nil {
                refreshRankings()
            }
            let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
                self?.refreshRankings()
            }
            RunLoop.main.add(timer, forMode: .common)
            rankingTimer = timer
        } else {
            rankingPanel.orderOut(nil)
        }
    }

    private func showRankingPanel() {
        guard isHovering, activeSite != nil else {
            rankingPanel.orderOut(nil)
            return
        }
        let anchor = menuBarItem?.button?.window ?? window!
        rankingPanel.appearance = anchor.appearance
        let size = rankingPanel.update(users: rankingUsers, models: rankingModels, loading: rankingLoading, error: rankingError)
        let visible = (anchor.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let main = anchor.frame
        var x = main.minX
        if x + size.width > visible.maxX - 8 { x = visible.maxX - size.width - 8 }
        if x < visible.minX + 8 { x = visible.minX + 8 }
        var y = main.minY - size.height - 8
        if y < visible.minY + 8 { y = main.maxY + 8 }
        if y + size.height > visible.maxY - 8 { y = visible.maxY - size.height - 8 }
        rankingPanel.setFrameOrigin(NSPoint(x: x, y: y))
        rankingPanel.orderFrontRegardless()
    }

    private func fetchRankingData(_ url: URL, token: String, completion: @escaping (Data?, Error?) -> Void) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(nil, error)
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                completion(nil, NSError(domain: "NewAPIMonitor", code: 1))
                return
            }
            completion(data, nil)
        }.resume()
    }

    private func loadLogs(
        base: String,
        token: String,
        start: Int,
        end: Int,
        completion: @escaping ([LogItem], Error?) -> Void
    ) {
        guard let url = URL(string: "\(base)/api/log/?type=2&start_timestamp=\(start)&end_timestamp=\(end)&p=1&page_size=100") else {
            completion([], NSError(domain: "NewAPIMonitor", code: 2))
            return
        }
        fetchRankingData(url, token: token) { data, error in
            if let error = error {
                completion([], error)
                return
            }
            guard let data = data,
                  let payload = try? JSONDecoder().decode(LogListResponse.self, from: data),
                  payload.success != false else {
                completion([], NSError(domain: "NewAPIMonitor", code: 3))
                return
            }
            completion(payload.data?.items ?? [], nil)
        }
    }

    private func refreshRankings() {
        guard !isRefreshingRankings, let site = activeSite else { return }
        isRefreshingRankings = true
        let seq = rankingRequestSeq + 1
        rankingRequestSeq = seq
        rankingLoading = true
        rankingError = nil
        if isHovering { showRankingPanel() }

        let base = site.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let end = Int(Date().timeIntervalSince1970)
        loadLogs(base: base, token: site.token, start: end - 60, end: end) { [weak self] items, error in
            guard let self = self else { return }
            var userTotals: [String: Double] = [:]
            var modelTotals: [String: Double] = [:]
            for item in items {
                let tokens = max(0, (item.prompt_tokens ?? 0) + (item.completion_tokens ?? 0))
                if let user = item.username, !user.isEmpty {
                    userTotals[user, default: 0] += tokens
                }
                if let model = item.model_name, !model.isEmpty {
                    modelTotals[model, default: 0] += tokens
                }
            }
            let users = userTotals.sorted { $0.value > $1.value }.prefix(5).map {
                RankingRow(name: $0.key, value: formatNumber($0.value))
            }
            let models = modelTotals.sorted { $0.value > $1.value }.prefix(5).map {
                RankingRow(name: $0.key, value: formatNumber($0.value))
            }
            DispatchQueue.main.async {
                self.isRefreshingRankings = false
                guard seq == self.rankingRequestSeq else { return }
                self.rankingLoading = false
                self.rankingUsers = users
                self.rankingModels = models
                self.rankingError = error != nil && items.isEmpty ? "加载失败" : nil
                self.lastRankingFetch = Date()
                if self.isHovering { self.showRankingPanel() }
            }
        }
    }

    private func refresh() {
        guard !isRefreshing else { return }
        guard let site = activeSite else {
            showError("未配置 NewAPI 站点")
            return
        }
        let base = site.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: base) else {
            showError("NewAPI 地址无效")
            return
        }
        components.path += "/api/log/stat"
        let end = Int(Date().timeIntervalSince1970)
        components.queryItems = [
            URLQueryItem(name: "type", value: "2"),
            URLQueryItem(name: "start_timestamp", value: String(end - 60)),
            URLQueryItem(name: "end_timestamp", value: String(end)),
        ]
        guard let url = components.url else {
            showError("NewAPI 地址无效")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("Bearer \(site.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        isRefreshing = true
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshing = false
                if let error = error {
                    self.showError("网络错误：\(error.localizedDescription)")
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    self.showError("服务器无响应")
                    return
                }
                if http.statusCode == 401 || http.statusCode == 403 {
                    self.showError("访问令牌无效或无管理员权限")
                    return
                }
                guard (200..<300).contains(http.statusCode), let data = data else {
                    self.showError("HTTP \(http.statusCode)")
                    return
                }
                do {
                    let payload = try JSONDecoder().decode(StatResponse.self, from: data)
                    guard payload.success, let stat = payload.data else {
                        self.showError(payload.message?.isEmpty == false ? payload.message! : "接口返回失败")
                        return
                    }
                    self.showStats(rpm: stat.rpm, tpm: stat.tpm)
                } catch {
                    self.showError("返回数据格式错误")
                }
            }
        }.resume()
    }

    private func showStats(rpm: Double, tpm: Double) {
        pill.hasError = false
        currentRPM = formatNumber(rpm)
        currentTPM = formatNumber(tpm)
        refreshLabels()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let siteName = activeSite?.name ?? "NewAPI"
        statusItem?.title = "\(siteName) · 更新于 \(formatter.string(from: Date()))"
    }

    private func showError(_ message: String) {
        pill.hasError = true
        refreshLabels()
        statusItem?.title = "异常：\(message)"
    }

    // MARK: - Site settings window

    @objc private func openSettings() {
        if settingsWindow == nil {
            buildSettingsWindow()
        }
        reloadSitesTable(select: activeSite?.id)
        settingsWindow?.center()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildSettingsWindow() {
        let win = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 330),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "NewAPI 站点管理"
        win.isReleasedWhenClosed = false
        win.level = .floating
        settingsWindow = win

        let content = NSView()
        win.contentView = content

        let table = NSTableView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("siteName"))
        column.title = "站点"
        column.width = 140
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 28
        table.dataSource = self
        table.delegate = self
        sitesTable = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scroll)

        let nameField = NSTextField()
        nameField.placeholderString = "站点名称"
        let urlField = NSTextField()
        urlField.placeholderString = "https://api.example.com"
        let tokenField = NSSecureTextField()
        tokenField.placeholderString = "管理员访问令牌"
        win.fields = [nameField, urlField, tokenField]
        self.nameField = nameField
        self.urlField = urlField
        self.tokenField = tokenField

        let grid = NSGridView(views: [
            [formLabel("名称"), nameField],
            [formLabel("地址"), urlField],
            [formLabel("令牌"), tokenField],
        ])
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 320
        content.addSubview(grid)

        let status = NSTextField(labelWithString: "")
        status.textColor = .systemRed
        status.lineBreakMode = .byTruncatingTail
        statusLabel = status

        let addButton = NSButton(title: "新增", target: self, action: #selector(addSite))
        let saveButton = NSButton(title: "保存站点", target: self, action: #selector(saveSite))
        let deleteButton = NSButton(title: "删除", target: self, action: #selector(deleteSite))
        let doneButton = NSButton(title: "完成", target: self, action: #selector(closeSettings))
        let buttons = NSStackView(views: [addButton, saveButton, deleteButton, NSView(), doneButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let right = NSStackView(views: [grid, status, buttons])
        right.orientation = .vertical
        right.alignment = .leading
        right.spacing = 14
        right.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(right)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            scroll.widthAnchor.constraint(equalToConstant: 150),
            right.leadingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 18),
            right.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            right.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            buttons.widthAnchor.constraint(equalTo: right.widthAnchor),
            status.widthAnchor.constraint(equalTo: right.widthAnchor),
        ])
    }

    private func formLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    private func reloadSitesTable(select siteId: String?) {
        guard let table = sitesTable else { return }
        table.reloadData()
        if let siteId = siteId, let index = settings.sites.firstIndex(where: { $0.id == siteId }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            loadSiteForm(at: index)
        } else if !settings.sites.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            loadSiteForm(at: 0)
        } else {
            editingSiteId = nil
            nameField?.stringValue = ""
            urlField?.stringValue = ""
            tokenField?.stringValue = ""
            statusLabel?.stringValue = ""
        }
    }

    private func loadSiteForm(at index: Int) {
        guard settings.sites.indices.contains(index) else { return }
        let site = settings.sites[index]
        editingSiteId = site.id
        nameField?.stringValue = site.name
        urlField?.stringValue = site.url
        tokenField?.stringValue = site.token
        statusLabel?.stringValue = ""
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        settings.sites.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("siteNameCell")
        let field: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            field = reused
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.lineBreakMode = .byTruncatingTail
        }
        field.stringValue = settings.sites[row].name
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let table = sitesTable else { return }
        let row = table.selectedRow
        if settings.sites.indices.contains(row) {
            loadSiteForm(at: row)
        }
    }

    @objc private func addSite() {
        editingSiteId = nil
        sitesTable?.deselectAll(nil)
        nameField?.stringValue = ""
        urlField?.stringValue = ""
        tokenField?.stringValue = ""
        statusLabel?.stringValue = ""
        settingsWindow?.makeFirstResponder(nameField)
    }

    @objc private func saveSite() {
        let rawName = (nameField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawURL = (urlField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var token = (tokenField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if token.lowercased().hasPrefix("bearer ") {
            token = String(token.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let parsed = URL(string: rawURL), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https", parsed.host != nil else {
            statusLabel?.stringValue = "请输入有效的 http:// 或 https:// 地址"
            return
        }
        guard !token.isEmpty else {
            statusLabel?.stringValue = "请输入访问令牌"
            return
        }
        let url = rawURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let name = rawName.isEmpty ? siteNameFromURL(url) : rawName

        if let id = editingSiteId, let index = settings.sites.firstIndex(where: { $0.id == id }) {
            settings.sites[index].name = name
            settings.sites[index].url = url
            settings.sites[index].token = token
            editingSiteId = id
        } else {
            let site = SiteConfig(id: UUID().uuidString, name: name, url: url, token: token)
            settings.sites.append(site)
            if settings.activeSiteId == nil { settings.activeSiteId = site.id }
            editingSiteId = site.id
        }
        writeSettings(settings)
        statusLabel?.stringValue = "已保存"
        reloadSitesTable(select: editingSiteId)
        refreshMenu()
        refresh()
    }

    @objc private func deleteSite() {
        guard let id = editingSiteId, let index = settings.sites.firstIndex(where: { $0.id == id }) else { return }
        settings.sites.remove(at: index)
        if settings.activeSiteId == id {
            settings.activeSiteId = settings.sites.first?.id
        }
        writeSettings(settings)
        editingSiteId = nil
        reloadSitesTable(select: settings.activeSiteId)
        refreshMenu()
        refresh()
    }

    @objc private func closeSettings() {
        settingsWindow?.orderOut(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
