import Cocoa

struct Credentials: Codable {
    let url: String
    let token: String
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

private struct CredentialFile: Codable {
    let credentials: Credentials
}

func loadCredentials() -> Credentials? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let own = home.appendingPathComponent(".config/newapi-widget/config.json")
    if let data = try? Data(contentsOf: own),
       let value = try? JSONDecoder().decode(Credentials.self, from: data) {
        return value
    }

    let store = home.appendingPathComponent(".claude/plugins/store")
    if let files = try? FileManager.default.contentsOfDirectory(at: store, includingPropertiesForKeys: nil) {
        for file in files where file.lastPathComponent.hasPrefix("newapi-admin") && file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let value = try? JSONDecoder().decode(CredentialFile.self, from: data) {
                return value.credentials
            }
        }
    }
    return nil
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

final class PillView: NSView {
    var hasError = false {
        didSet { needsDisplay = true }
    }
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

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = self.menu {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var pill: PillView!
    private var rpmLabel: NSTextField!
    private var tpmLabel: NSTextField!
    private var stackView: NSStackView!
    private var timer: Timer?
    private var credentials: Credentials?
    private var isRefreshing = false
    private var statusItem: NSMenuItem?
    private let windowSize = NSSize(width: 164, height: 38)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        credentials = loadCredentials()
        buildWindow()
        buildMenu()
        refresh()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowMoved),
            name: NSWindow.didMoveNotification,
            object: window
        )
        window.orderFrontRegardless()
    }

    private func buildWindow() {
        let pill = PillView(frame: NSRect(origin: .zero, size: windowSize))
        pill.wantsLayer = true
        self.pill = pill

        let window = NSWindow(
            contentRect: NSRect(origin: originForWindow(), size: windowSize),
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

        rpmLabel = makeLabel(prefix: "RPM", value: "--")
        tpmLabel = makeLabel(prefix: "TPM", value: "--")

        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 1),
            separator.heightAnchor.constraint(equalToConstant: 15),
        ])

        let stack = NSStackView(views: [rpmLabel, separator, tpmLabel])
        stackView = stack
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: pill.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: pill.trailingAnchor, constant: -12),
        ])
    }

    private func makeLabel(prefix: String, value: String) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.isSelectable = false
        label.setContentHuggingPriority(.required, for: .horizontal)
        setLabel(label, prefix: prefix, value: value)
        return label
    }

    private func setLabel(_ label: NSTextField, prefix: String, value: String) {
        let result = NSMutableAttributedString(
            string: prefix + " ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        result.append(NSAttributedString(
            string: value,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold),
                .foregroundColor: NSColor.labelColor,
            ]
        ))
        label.attributedStringValue = result
    }

    private func buildMenu() {
        let menu = NSMenu()
        let status = NSMenuItem(title: "正在连接…", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        statusItem = status
        menu.addItem(.separator())
        let refreshItem = NSMenuItem(title: "立即刷新", action: #selector(refreshNow), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(refreshItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 NewAPI 悬浮条", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
        pill.menu = menu
    }

    private func originForWindow() -> NSPoint {
        if let saved = UserDefaults.standard.string(forKey: "NewAPIMonitor.origin") {
            let point = NSPointFromString(saved)
            let rect = NSRect(origin: point, size: windowSize)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                return point
            }
        }
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.maxX - windowSize.width - 24, y: visible.maxY - windowSize.height - 24)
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

    private func refresh() {
        guard !isRefreshing else { return }
        guard let credentials = credentials else {
            showError("未找到 NewAPI 配置")
            return
        }
        guard var components = URLComponents(string: credentials.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) else {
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
        request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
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
        setLabel(rpmLabel, prefix: "RPM", value: formatNumber(rpm))
        setLabel(tpmLabel, prefix: "TPM", value: formatNumber(tpm))
        resizeToFit()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        statusItem?.title = "更新于 \(formatter.string(from: Date()))"
    }

    private func resizeToFit() {
        stackView.layoutSubtreeIfNeeded()
        let needed = ceil(stackView.fittingSize.width) + 26
        let width = max(windowSize.width, min(300, needed))
        let old = window.frame
        guard abs(old.width - width) > 0.5 else { return }
        let frame = NSRect(x: old.maxX - width, y: old.minY, width: width, height: old.height)
        window.setFrame(frame, display: true)
    }

    private func showError(_ message: String) {
        pill.hasError = true
        if rpmLabel.attributedStringValue.length <= 6 {
            setLabel(rpmLabel, prefix: "RPM", value: "--")
            setLabel(tpmLabel, prefix: "TPM", value: "--")
        }
        statusItem?.title = "异常：\(message)"
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
