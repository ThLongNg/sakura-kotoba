import Cocoa
import WebKit

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var statusItem: NSStatusItem?
    var serverProcess: Process?
    let port = 47890
    var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        startEmbeddedServerIfNeeded()
        setupStatusBar()
        setupWindow()
        waitAndLoadWebView()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let proc = serverProcess, proc.isRunning {
            proc.terminate()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide window instead of quitting so IINA & Browser Extension keep syncing in background
        window.orderOut(nil)
        return false
    }

    // MARK: - Embedded Local Sync Server
    private func isServerRunning() -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/health") else { return false }
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        var req = URLRequest(url: url)
        req.timeoutInterval = 0.6
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                ok = true
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 0.8)
        return ok
    }

    private func startEmbeddedServerIfNeeded() {
        if isServerRunning() {
            return
        }
        guard let serverScript = Bundle.main.path(forResource: "server", ofType: "py") else {
            return
        }
        let proc = Process()
        let pythonCandidates = [
            "/Library/Frameworks/Python.framework/Versions/3.9/bin/python3",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        let pythonPath = pythonCandidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/python3"
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = [serverScript]

        // Store SQLite DB persistently in ~/Library/Application Support/SakuraKotoba
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("SakuraKotoba", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)

        var env = ProcessInfo.processInfo.environment
        env["SAKURA_DATA_DIR"] = appSupport.path
        env["SAKURA_PORT"] = "\(port)"
        proc.environment = env

        let devNull = FileHandle.nullDevice
        proc.standardOutput = devNull
        proc.standardError = devNull

        do {
            try proc.run()
            self.serverProcess = proc
        } catch {
            NSLog("Failed to launch embedded Sakura Kotoba server: \(error)")
        }
    }

    // MARK: - Native Menu Bar
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "Sakura Kotoba")
        appMenu.addItem(withTitle: "Mở cửa sổ Sakura Kotoba", action: #selector(showMainWindow), keyEquivalent: "0")
        appMenu.addItem(withTitle: "Tải lại dữ liệu", action: #selector(reloadWebView), keyEquivalent: "r")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Ẩn cửa sổ", action: #selector(hideMainWindow), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Thoát Sakura Kotoba", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Edit menu (enables Cmd+C/V/X/A/Z in inputs)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - macOS Status Bar (Menu Bar Icon)
    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "🌸"
        item.button?.toolTip = "Sakura Kotoba — Đang đồng bộ IINA & Web"

        let menu = NSMenu()
        menu.addItem(withTitle: "Mở Sakura Kotoba", action: #selector(showMainWindow), keyEquivalent: "")
        menu.addItem(withTitle: "Ôn Flashcard ngay", action: #selector(openFlashcards), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        let statusInfo = NSMenuItem(title: "Đồng bộ nền IINA & Web: Đang bật", action: nil, keyEquivalent: "")
        statusInfo.isEnabled = false
        menu.addItem(statusInfo)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Thoát hoàn toàn", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        self.statusItem = item
    }

    // MARK: - Native Liquid Glass Window
    private func setupWindow() {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 820)
        let width: CGFloat = min(1300, screenFrame.width * 0.86)
        let height: CGFloat = min(840, screenFrame.height * 0.88)
        let originX = screenFrame.midX - width / 2
        let originY = screenFrame.midY - height / 2

        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window = NSWindow(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = "Sakura Kotoba"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 920, height: 640)
        window.isMovableByWindowBackground = true
        window.delegate = self

        // Native macOS Translucent Liquid Glass Layer (behindWindow vibrancy)
        let visualEffect = NSVisualEffectView(frame: window.contentView!.bounds)
        visualEffect.autoresizingMask = [.width, .height]
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active

        // Soft sakura blush tint over native desktop blur
        let tintOverlay = NSView(frame: visualEffect.bounds)
        tintOverlay.autoresizingMask = [.width, .height]
        tintOverlay.wantsLayer = true
        tintOverlay.layer?.backgroundColor = NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.95, alpha: 0.56).cgColor
        visualEffect.addSubview(tintOverlay)

        // Transparent WKWebView layered cleanly on top of macOS vibrancy
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        let userScript = WKUserScript(
            source: "document.documentElement.classList.add('macos-native-app');",
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(userScript)

        webView = WKWebView(frame: visualEffect.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        visualEffect.addSubview(webView)

        window.contentView = visualEffect
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func waitAndLoadWebView() {
        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<25 {
                if self.isServerRunning() { break }
                Thread.sleep(forTimeInterval: 0.15)
            }
            DispatchQueue.main.async {
                self.webView.load(URLRequest(url: self.baseURL))
            }
        }
    }

    // Handle native file picker (<input type="file">) for uploading Vietsub .srt files
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for: self.window) { resp in
            if resp == .OK {
                completionHandler(panel.urls)
            } else {
                completionHandler(nil)
            }
        }
    }

    // Handle Anki .tsv and Subtitle .srt downloads cleanly via NSSavePanel
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url {
            if url.path.hasPrefix("/api/export/anki") {
                decisionHandler(.cancel)
                exportDownloadFile(from: url, defaultName: "sakura-kotoba-anki.tsv")
                return
            }
            if url.path.hasPrefix("/api/subtitles/") && url.path.hasSuffix("/download") {
                decisionHandler(.cancel)
                let isJa = (url.query ?? "").contains("lang=ja")
                exportDownloadFile(from: url, defaultName: isJa ? "subtitles.ai.ja.srt" : "subtitles.ai.vi.srt")
                return
            }
        }
        decisionHandler(.allow)
    }

    private func exportDownloadFile(from url: URL, defaultName: String) {
        URLSession.shared.dataTask(with: url) { data, response, _ in
            guard let data = data else { return }
            var suggested = defaultName
            if let httpResp = response as? HTTPURLResponse,
               let disp = httpResp.value(forHTTPHeaderField: "Content-Disposition"),
               let range = disp.range(of: "filename=\"") {
                let tail = disp[range.upperBound...]
                if let endIdx = tail.firstIndex(of: "\"") {
                    let rawName = String(tail[..<endIdx])
                    suggested = rawName.removingPercentEncoding ?? rawName
                }
            }
            DispatchQueue.main.async {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = suggested
                panel.beginSheetModal(for: self.window) { resp in
                    if resp == .OK, let dest = panel.url {
                        try? data.write(to: dest)
                    }
                }
            }
        }.resume()
    }

    @objc func showMainWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func hideMainWindow() {
        window.orderOut(nil)
    }

    @objc func reloadWebView() {
        webView.reload()
    }

    @objc func openFlashcards() {
        showMainWindow()
        webView.evaluateJavaScript("if (typeof switchView === 'function') switchView('flashcards');", completionHandler: nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
