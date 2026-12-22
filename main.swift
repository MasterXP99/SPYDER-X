import AppKit
import WebKit
import AVKit

struct Visit: Codable { var url: String; var title: String; var date: Date }
struct Mark: Codable { var url: String; var title: String }
struct TabGroup: Codable { var name: String; var urls: [String] }
final class Library {
    static let shared = Library()
    let folder: URL
    var tabGroups: [TabGroup] = []
    var visits: [Visit] = []
    var marks: [Mark] = []
    var session: [String] = []
    var home: String = "about:home"
    var adBlocking = false
    var search: String = "https://www.google.com/search?q="
    init() {
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SPYDER-X")
        let oldFolder = folder.deletingLastPathComponent().appendingPathComponent("Spider X")
        if !FileManager.default.fileExists(atPath: folder.path), FileManager.default.fileExists(atPath: oldFolder.path) {
            try? FileManager.default.copyItem(at: oldFolder, to: folder)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        tabGroups = read("tabGroups", [TabGroup].self) ?? []
        visits = read("history", [Visit].self) ?? []
        marks = read("bookmarks", [Mark].self) ?? []
        if read("defaultBookmarksAdded", Bool.self) != true {
            for mark in [Mark(url:"https://www.google.com",title:"Google"), Mark(url:"https://www.youtube.com",title:"YouTube")] {
                if !marks.contains(where: { $0.url == mark.url || $0.url == mark.url + "/" }) { marks.append(mark) }
            }
            save("bookmarks",marks)
            save("defaultBookmarksAdded",true)
        }
        session = read("session", [String].self) ?? []
        adBlocking = read("adBlocking", Bool.self) ?? false
        home = read("home", String.self) ?? home
        search = read("search", String.self) ?? search
    }
    func read<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".json")) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    func save<T: Encodable>(_ name: String, _ value: T) {
        if let data = try? JSONEncoder().encode(value) { try? data.write(to: folder.appendingPathComponent(name + ".json"), options: .atomic) }
    }
}


final class AdRules {
    static let shared = AdRules()
    var compiled: WKContentRuleList?
    var preparing = false
    func prepare() {
        guard Library.shared.adBlocking, compiled == nil, !preparing else { return }
        preparing = true
        let rules = """
        [
          {"trigger":{"url-filter":"^https?://([^/]+\\.)?doubleclick\\.net/"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://([^/]+\\.)?googlesyndication\\.com/"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://([^/]+\\.)?googleadservices\\.com/"},"action":{"type":"block"}},
          {"trigger":{"url-filter":".*","if-domain":["*youtube.com"]},"action":{"type":"css-display-none","selector":"ytd-display-ad-renderer, ytd-promoted-sparkles-web-renderer, ytd-ad-slot-renderer, #masthead-ad"}}
        ]
        """
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"SPYDER-X-Ads-v1", encodedContentRuleList:rules) { rule, error in
            DispatchQueue.main.async {
                self.preparing = false
                self.compiled = rule
                if rule == nil {
                    Library.shared.adBlocking = false
                    Library.shared.save("adBlocking",false)
                    for browser in App.shared.browsers {
                        browser.updateAdButton()
                        browser.showError(error?.localizedDescription ?? "Ad blocker could not start")
                    }
                }
                for browser in App.shared.browsers { browser.applyAdRules() }
            }
        }
    }
}

final class Page: NSObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    weak var owner: Browser?
    var observations: [NSKeyValueObservation] = []
    var isStartPage = false
    var pendingURL: URL?
    var mediaURL: URL?
    var mediaKind: String?
    var audioView: AVPlayerView?
    init(owner: Browser, privateMode: Bool, configuration: WKWebViewConfiguration? = nil) {
        self.owner = owner
        let config = configuration ?? WKWebViewConfiguration()
        if privateMode && configuration == nil { config.websiteDataStore = owner.privateStore }
        config.preferences.isElementFullscreenEnabled = true
        let mediaWeb = MediaWebView(frame:.zero,configuration:config)
        web = mediaWeb
        super.init()
        mediaWeb.browser = owner
        if let rule = AdRules.shared.compiled, Library.shared.adBlocking {
            web.configuration.userContentController.add(rule)
        }
        web.navigationDelegate = self
        web.uiDelegate = self
        observations = [
            web.observe(\.title, options: [.new]) { [weak self] _, _ in self?.owner?.refresh() },
            web.observe(\.url, options: [.new]) { [weak self] _, _ in self?.owner?.refresh() },
            web.observe(\.isLoading, options: [.new]) { [weak self] _, _ in self?.owner?.refresh() },
            web.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in self?.owner?.refresh() }
        ]
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        audioView?.player?.pause()
        audioView = nil; mediaURL = nil; mediaKind = nil
        owner?.updateMediaBar()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let scheme = webView.url?.scheme, ["http","https"].contains(scheme) { isStartPage = false }
        if let url = webView.url, ["http","https"].contains(url.scheme ?? ""), owner?.privateMode == false {
            let lib = Library.shared
            lib.visits.insert(Visit(url: url.absoluteString, title: webView.title ?? url.absoluteString, date: Date()), at: 0)
            if lib.visits.count > 10000 { lib.visits.removeLast(lib.visits.count - 10000) }
            lib.save("history", lib.visits)
        }
        owner?.refresh()
        owner?.saveSession()
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { owner?.showError(error.localizedDescription) }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let owner = owner else { return nil }
        return owner.addPopup(configuration: configuration).web
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard let window = owner?.window else { completionHandler(); return }
        let alert = NSAlert()
        alert.messageText = message; alert.addButton(withTitle:"OK")
        alert.beginSheetModal(for:window) { _ in completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard let window = owner?.window else { completionHandler(false); return }
        let alert = NSAlert()
        alert.messageText = message; alert.addButton(withTitle:"OK"); alert.addButton(withTitle:"Cancel")
        alert.beginSheetModal(for:window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        guard let window = owner?.window else { completionHandler(nil); return }
        let alert = NSAlert()
        alert.messageText = prompt
        let field = NSTextField(string:defaultText ?? "")
        field.frame = NSRect(x:0,y:0,width:320,height:24)
        alert.accessoryView = field
        alert.addButton(withTitle:"OK"); alert.addButton(withTitle:"Cancel")
        alert.beginSheetModal(for:window) { completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil) }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download) }
        else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { owner?.receive(download) }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let response = navigationResponse.response
        let mime = response.mimeType?.lowercased() ?? ""
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Disposition")?.lowercased() ?? ""
        if disposition.contains("attachment") {
            decisionHandler(.download); return
        }
        if navigationResponse.isForMainFrame {
            if mime == "application/pdf" { mediaKind = "PDF" }
            else if mime.hasPrefix("audio/") { mediaKind = "Audio" }
            else if mime.hasPrefix("image/") { mediaKind = "Image" }
            else { mediaKind = nil }
            mediaURL = mediaKind == nil ? nil : response.url
            owner?.updateMediaBar()
        }
        if navigationResponse.isForMainFrame, mime.hasPrefix("audio/"),
           !navigationResponse.canShowMIMEType, let url = response.url {
            let playerView = AVPlayerView()
            playerView.player = AVPlayer(url:url)
            audioView = playerView
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.owner?.current === self else { return }
                self.owner?.display()
            }
            return
        }
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { owner?.receive(download) }
}

func button(_ title: String, _ symbol: String?, _ target: AnyObject, _ action: Selector) -> NSButton {
    let b = NSButton(title: title, target: target, action: action)
    if let symbol = symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
        b.image = image; b.title = ""; b.imagePosition = .imageOnly
    }
    b.bezelStyle = .texturedRounded
    b.toolTip = title
    return b
}

func chromeColor(_ light: NSColor, _ dark: NSColor) -> NSColor {
    NSColor(name:nil) { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
    }
}
let tabBackground = chromeColor(NSColor(calibratedRed:0.81,green:0.87,blue:0.97,alpha:1),NSColor(calibratedRed:0.16,green:0.19,blue:0.26,alpha:1))
let toolbarBackground = chromeColor(NSColor(calibratedWhite:0.98,alpha:1),NSColor(calibratedWhite:0.18,alpha:1))
let selectedBackground = chromeColor(.white,NSColor(calibratedWhite:0.26,alpha:1))

final class BrowserChromeRow: NSStackView {
    override func draw(_ dirtyRect: NSRect) {
        toolbarBackground.setFill(); bounds.fill()
        super.draw(dirtyRect)
    }
}
final class TabShape: NSView {
    var selected = false
    weak var owner: Browser?
    var index = 0
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from:superview)
        guard bounds.contains(local) else { return nil }
        if let close = subviews.last, close.frame.contains(local) { return close }
        return self
    }
    override func mouseDown(with event: NSEvent) {
        owner?.selectIndex(index)
    }
    override func draw(_ dirtyRect: NSRect) {
        let r = NSRect(x:0,y:0,width:bounds.width,height:max(0,bounds.height-4))
        let path = NSBezierPath()
        let radius: CGFloat = 10
        path.move(to:NSPoint(x:0,y:0))
        path.line(to:NSPoint(x:0,y:r.height-radius))
        path.curve(to:NSPoint(x:radius,y:r.height),controlPoint1:NSPoint(x:0,y:r.height-4),controlPoint2:NSPoint(x:4,y:r.height))
        path.line(to:NSPoint(x:r.width-radius,y:r.height))
        path.curve(to:NSPoint(x:r.width,y:r.height-radius),controlPoint1:NSPoint(x:r.width-4,y:r.height),controlPoint2:NSPoint(x:r.width,y:r.height-4))
        path.line(to:NSPoint(x:r.width,y:0)); path.close()
        (selected ? selectedBackground : tabBackground.withAlphaComponent(0.80)).setFill()
        path.fill()
    }
}
func smallBrowserIcon() -> NSImage? {
    guard let url = Bundle.main.url(forResource:"SpiderX",withExtension:"icns"),
          let image = NSImage(contentsOf:url) else { return nil }
    image.size = NSSize(width:16,height:16)
    return image
}
let tabIcon = smallBrowserIcon()

final class TabStrip: NSView {
    weak var owner: Browser?
    let scroll = NSScrollView()
    let document = NSView()
    let plus = NSButton()
    var cells: [NSView] = []
    var selected = 0
    var revealSelection = true
    init(owner: Browser) {
        self.owner = owner
        super.init(frame:.zero)
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.documentView = document
        addSubview(scroll)
        plus.title = ""; plus.isBordered = false
        plus.image = NSImage(systemSymbolName:"plus",accessibilityDescription:"New Tab")
        plus.imagePosition = .imageOnly
        plus.toolTip = "New Tab"
        plus.target = owner; plus.action = #selector(Browser.newTab)
        addSubview(plus)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        tabBackground.setFill(); bounds.fill()
    }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with:event)
    }
    func reload(titles: [String], selected: Int) {
        let changed = self.selected != selected || cells.count != titles.count
        self.selected = selected
        if changed { revealSelection = true }
        for cell in cells { cell.removeFromSuperview() }
        cells = []
        guard let owner = owner else { return }
        for (i,title) in titles.enumerated() {
            let cell = TabShape()
            cell.selected = i == selected
            cell.owner = owner
            cell.index = i
            let select = NSButton(title:title,target:owner,action:#selector(Browser.selectTab(_:)))
            select.tag = i; select.isBordered = false; select.alignment = .left
            select.cell?.lineBreakMode = .byTruncatingTail
            select.font = .systemFont(ofSize:12,weight:.regular)
            select.image = tabIcon
            select.imagePosition = .imageLeading
            select.toolTip = title
            cell.addSubview(select)
            let close = NSButton(title:"",target:owner,action:#selector(Browser.closeTagged(_:)))
            close.tag = i; close.isBordered = false
            close.image = NSImage(systemSymbolName:"xmark",accessibilityDescription:"Close tab")
            close.imagePosition = .imageOnly
            cell.addSubview(close)
            document.addSubview(cell); cells.append(cell)
        }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let h = bounds.height
        let leading: CGFloat = 88
        let viewport = max(0,bounds.width-leading-36)
        scroll.frame = NSRect(x:leading,y:0,width:viewport,height:h)
        let width = min(230,max(110,viewport / CGFloat(max(1,cells.count)) - 2))
        let total = CGFloat(cells.count)*(width+2)
        plus.frame = NSRect(x:min(bounds.width-34,leading+total+2),y:7,width:30,height:28)
        document.frame = NSRect(x:0,y:0,width:max(viewport,total),height:h)
        for (i,cell) in cells.enumerated() {
            cell.frame = NSRect(x:CGFloat(i)*(width+2),y:0,width:width,height:h)
            if cell.subviews.count == 2 {
                cell.subviews[0].frame = NSRect(x:8,y:0,width:max(0,width-43),height:cell.bounds.height)
                cell.subviews[1].frame = NSRect(x:width-34,y:0,width:32,height:cell.bounds.height)
            }
        }
        if revealSelection && cells.indices.contains(selected) && viewport > 0 {
            document.scrollToVisible(cells[selected].frame)
            revealSelection = false
        }
    }
}

final class BookmarkStrip: NSView {
    weak var owner: Browser?
    let scroll = NSScrollView()
    let document = NSView()
    let add = NSButton()
    var items: [NSButton] = []
    init(owner: Browser) {
        self.owner = owner
        super.init(frame:.zero)
        scroll.drawsBackground = false; scroll.documentView = document
        add.title = ""; add.isBordered = false
        add.image = NSImage(systemSymbolName:"star",accessibilityDescription:"Add bookmark")
        add.imagePosition = .imageOnly
        add.toolTip = "Add bookmark"
        add.target = owner; add.action = #selector(Browser.bookmark)
        addSubview(add); addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        toolbarBackground.setFill(); bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x:0,y:0,width:bounds.width,height:1).fill()
    }
    func reload() {
        items.forEach { $0.removeFromSuperview() }; items = []
        for (i,mark) in Library.shared.marks.enumerated() {
            let item = NSButton(title:mark.title,target:owner,action:#selector(Browser.openBookmark(_:)))
            item.tag = i; item.isBordered = false; item.font = .systemFont(ofSize:12)
            let symbol = mark.url.contains("youtube.com") ? "play.rectangle.fill" : "globe"
            item.image = NSImage(systemSymbolName:symbol,accessibilityDescription:mark.title)
            item.imagePosition = .imageLeading
            item.toolTip = mark.url
            document.addSubview(item); items.append(item)
        }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        add.frame = NSRect(x:8,y:3,width:28,height:29)
        scroll.frame = NSRect(x:42,y:1,width:max(0,bounds.width-48),height:34)
        var x: CGFloat = 2
        for item in items {
            let width = min(170,max(54,item.intrinsicContentSize.width+12))
            item.frame = NSRect(x:x,y:2,width:width,height:29)
            x += width+6
        }
        document.frame = NSRect(x:0,y:0,width:max(x,scroll.contentSize.width),height:32)
    }
}

final class Browser: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    let privateMode: Bool
    var pages: [Page] = []
    var index = 0
    let privateStore = WKWebsiteDataStore.nonPersistent()
    lazy var tabStrip = TabStrip(owner:self)
    lazy var bookmarkStrip = BookmarkStrip(owner:self)
    var tabSignature: [String] = []
    let bar = NSTextField()
    let content = NSView()
    let mediaBar = NSStackView()
    let mediaLabel = NSTextField(labelWithString:"")
    let progress = NSProgressIndicator()
    let status = NSTextField(labelWithString: "")
    lazy var adButton: NSButton = {
        let control = NSButton(checkboxWithTitle:"Ad blocker", target:self, action:#selector(toggleAdBlocking))
        control.toolTip = "Toggle built-in ad blocker"
        return control
    }()
    var closedTabs: [String] = []

    var current: Page? { pages.indices.contains(index) ? pages[index] : nil }
    init(privateMode: Bool = false, urls: [String] = []) {
        self.privateMode = privateMode
        let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1120,height: 740), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.title = privateMode ? "SPYDER-X — Private" : "SPYDER-X"
        window.minSize = NSSize(width: 650,height: 420)
        window.center()
        let root = NSStackView()
        root.orientation = .vertical; root.alignment = .leading; root.spacing = 0
        window.contentView = root
        root.addArrangedSubview(tabStrip)
        tabStrip.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        tabStrip.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let nav = BrowserChromeRow()
        nav.orientation = .horizontal; nav.spacing = 7
        nav.edgeInsets = NSEdgeInsets(top: 8,left: 10,bottom: 8,right: 10)
        root.addArrangedSubview(nav)
        nav.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        nav.addArrangedSubview(button("Back", "chevron.left", self, #selector(back)))
        nav.addArrangedSubview(button("Forward", "chevron.right", self, #selector(forward)))
        nav.addArrangedSubview(button("Reload", "arrow.clockwise", self, #selector(reloadPage)))
        bar.isBezeled = true
        bar.bezelStyle = .roundedBezel
        bar.font = .systemFont(ofSize:14)
        bar.placeholderString = "Search or enter website address"
        bar.delegate = self; bar.target = self; bar.action = #selector(navigate)
        bar.setContentHuggingPriority(.defaultLow, for: .horizontal)
        nav.addArrangedSubview(bar)
        nav.addArrangedSubview(button("Bookmark page", "star", self, #selector(bookmark)))
        nav.addArrangedSubview(button("Library", "books.vertical", self, #selector(showBookmarks)))
        let menuButton = NSButton(title:"⋮",target:self,action:#selector(showBrowserMenu(_:)))
        menuButton.isBordered = false
        menuButton.font = .systemFont(ofSize:23,weight:.semibold)
        menuButton.toolTip = "SPYDER-X menu"
        nav.addArrangedSubview(button("Downloads","arrow.down.circle",self,#selector(showDownloads)))
        nav.addArrangedSubview(menuButton)
        updateAdButton()
        root.addArrangedSubview(bookmarkStrip)
        bookmarkStrip.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        bookmarkStrip.heightAnchor.constraint(equalToConstant: 36).isActive = true
        bookmarkStrip.reload()
        progress.style = .bar; progress.isIndeterminate = false; progress.minValue = 0; progress.maxValue = 1
        mediaBar.orientation = .horizontal; mediaBar.spacing = 10
        mediaBar.edgeInsets = NSEdgeInsets(top:4,left:12,bottom:4,right:12)
        mediaBar.addArrangedSubview(mediaLabel)
        let saveMedia = button("Download","arrow.down.circle",self,#selector(downloadMedia))
        saveMedia.title = "Download"; saveMedia.imagePosition = .imageLeading
        mediaBar.addArrangedSubview(saveMedia)
        mediaBar.addArrangedSubview(button("Downloads","tray.and.arrow.down",self,#selector(showDownloads)))
        root.addArrangedSubview(mediaBar)
        mediaBar.widthAnchor.constraint(equalTo:root.widthAnchor).isActive = true
        mediaBar.isHidden = true
        root.addArrangedSubview(progress)
        progress.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        progress.heightAnchor.constraint(equalToConstant: 3).isActive = true
        root.addArrangedSubview(content)
        content.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        content.setContentHuggingPriority(.defaultLow, for: .vertical)
        root.addArrangedSubview(status)
        status.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        status.textColor = .secondaryLabelColor; status.font = .systemFont(ofSize: 11)
        for url in urls.isEmpty ? [Library.shared.home] : urls { addTab(url) }
        showWindow(nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    func addTab(_ address: String? = nil) {
        let page = Page(owner: self, privateMode: privateMode)
        pages.append(page); index = pages.count - 1
        display()
        load(address ?? Library.shared.home)
        saveSession()
    }
    func addPopup(configuration: WKWebViewConfiguration) -> Page {
        let page = Page(owner:self, privateMode:privateMode, configuration:configuration)
        pages.append(page); index = pages.count - 1
        display()
        return page
    }
    func display() {
        content.subviews.forEach { $0.removeFromSuperview() }
        if let view = current?.audioView as NSView? ?? current?.web {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: content.leadingAnchor),view.trailingAnchor.constraint(equalTo: content.trailingAnchor),view.topAnchor.constraint(equalTo: content.topAnchor),view.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        }
        refresh()
    }
    func refresh() {
        guard let web = current?.web else { return }
        if window?.firstResponder !== bar.currentEditor() { bar.stringValue = current?.isStartPage == true ? "" : (current?.audioView != nil ? (current?.mediaURL?.absoluteString ?? "") : (web.url?.absoluteString ?? "")) }
        progress.doubleValue = web.estimatedProgress
        progress.isHidden = !web.isLoading
        status.stringValue = privateMode ? "  Private window · Session stays temporary" : (web.isLoading ? "  Loading…" : "  SPYDER-X")
        rebuildTabs()
        updateMediaBar()
    }
    func updateMediaBar() {
        let kind = current?.mediaKind
        mediaBar.isHidden = kind == nil
        mediaLabel.stringValue = kind.map { $0 + " viewer" } ?? ""
    }
    @objc func downloadMedia() {
        guard let page = current, let url = page.mediaURL else { return }
        page.web.startDownload(using:URLRequest(url:url)) { [weak self] download in self?.receive(download) }
    }
    func rebuildTabs() {
        let signature = pages.enumerated().map { i,p in
            "\(i == index):" + (p.isStartPage ? "New Tab" : (p.web.title ?? "New Tab"))
        }
        if signature != tabSignature {
            tabSignature = signature
            tabStrip.reload(titles:pages.map { $0.isStartPage ? "New Tab" : ($0.web.title ?? "New Tab") }, selected:index)
        }
    }
    func refreshBookmarks() {
        for browser in App.shared.browsers { browser.bookmarkStrip.reload() }
        bookmarkStrip.reload()
    }
    @objc func openBookmark(_ sender: NSButton) {
        guard Library.shared.marks.indices.contains(sender.tag) else { return }
        load(Library.shared.marks[sender.tag].url)
    }
    lazy var browserMenu = BrowserMenu(browser:self)
    @objc func showBrowserMenu(_ sender: NSButton) { browserMenu.show(from:sender) }
    func showMenuHelp() {
        let alert = NSAlert()
        alert.messageText = "SPYDER-X Help"
        alert.informativeText = "⌘T  New tab\n⌘L  Address bar\n⌘D  Bookmark page\n⌘F  Find in page\n⌘Y  History"
        alert.runModal()
    }
    func clearHistoryFromMenu() {
        let alert = NSAlert()
        alert.messageText = "Clear browsing history?"
        alert.informativeText = "This removes SPYDER-X's saved history on this Mac."
        alert.addButton(withTitle:"Clear history"); alert.addButton(withTitle:"Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            Library.shared.visits = []; Library.shared.save("history",Library.shared.visits)
        }
    }
    func copyAddress() {
        guard let url = current?.web.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString,forType:.string)
    }
    func savePage() {
        guard let web = current?.web, let window = window else { return }
        web.createWebArchiveData { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let data):
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "Page.webarchive"
                    panel.beginSheetModal(for:window) { response in
                        if response == .OK, let url = panel.url {
                            do { try data.write(to:url,options:.atomic) }
                            catch { self.showError(error.localizedDescription) }
                        }
                    }
                case .failure(let error): self.showError(error.localizedDescription)
                }
            }
        }
    }
    func showLocalProfile() {
        let alert = NSAlert()
        alert.messageText = "Person 1"
        alert.informativeText = "Local SPYDER-X profile on this Mac."
        alert.addButton(withTitle:"Done"); alert.runModal()
    }
    func shareAddress() {
        guard let url = current?.web.url else { return }
        let picker = NSSharingServicePicker(items:[url])
        picker.show(relativeTo:content.bounds,of:content,preferredEdge:.minY)
    }
    func showTabs() {
        let titles = pages.map { ($0.web.title ?? "New Tab", $0.web.url?.absoluteString ?? "about:home") }
        listWindow("Tab search",rows:titles) { [weak self] i, _ in self?.selectIndex(i) }
    }
    func saveTabGroup() {
        guard !privateMode else { showError("Private tabs cannot be saved as a group"); return }
        let alert = NSAlert(); alert.messageText = "Save tab group"
        let field = NSTextField(string:"Tab group")
        field.frame = NSRect(x:0,y:0,width:260,height:24); alert.accessoryView = field
        alert.addButton(withTitle:"Save"); alert.addButton(withTitle:"Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            let lib = Library.shared
            lib.tabGroups.append(TabGroup(name:name,urls:pages.map { $0.isStartPage ? "about:home" : ($0.web.url?.absoluteString ?? "about:home") }))
            lib.save("tabGroups",lib.tabGroups)
        }
    }
    func openTabGroup(_ i: Int) {
        guard Library.shared.tabGroups.indices.contains(i) else { return }
        for url in Library.shared.tabGroups[i].urls { addTab(url) }
    }
    func setDefaultBrowser() {
        let appURL = Bundle.main.bundleURL
        NSWorkspace.shared.setDefaultApplication(at:appURL,toOpenURLsWithScheme:"https") { error in
            if let error = error { DispatchQueue.main.async { self.showError(error.localizedDescription) } }
        }
        NSWorkspace.shared.setDefaultApplication(at:appURL,toOpenURLsWithScheme:"http") { error in
            if let error = error { DispatchQueue.main.async { self.showError(error.localizedDescription) } }
        }
    }
    func selectIndex(_ i: Int) {
        guard pages.indices.contains(i), i != index else { return }
        index = i; display()
    }
    @objc func selectTab(_ sender: NSButton) { selectIndex(sender.tag) }
    @objc func closeTagged(_ sender: NSButton) { closeAt(sender.tag) }
    func closeAt(_ i: Int) {
        guard pages.indices.contains(i) else { return }
        if !privateMode { closedTabs.append(pages[i].web.url?.absoluteString ?? "about:home") }
        pages.remove(at: i)
        if pages.isEmpty { window?.close(); return }
        if i < index { index -= 1 }
        index = min(index,pages.count-1); display(); saveSession()
    }
    @objc func newTab() { addTab(); focusBar() }
    @objc func closeTab() { closeAt(index) }
    @objc func focusBar() { window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(bar); bar.selectText(nil) }
    func load(_ input: String) {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        if s == "about:home" {
            current?.isStartPage = true
            current?.web.loadHTMLString(Self.startPage, baseURL: nil)
            return
        }
        var url: URL?
        if let u = URL(string: s), ["http","https"].contains(u.scheme?.lowercased() ?? "") { url = u }
        else if !s.contains(" ") && s.contains(".") { url = URL(string: "https://" + s) }
        else {
            let escaped = s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
            url = URL(string: Library.shared.search + escaped)
        }
        if let url = url { current?.isStartPage = false; current?.web.load(URLRequest(url: url)) }
    }
    static let startPage: String = {
        let template = """
    <!doctype html><html><head><title>SPYDER-X</title><meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    :root{color-scheme:light dark;font:16px -apple-system,BlinkMacSystemFont,sans-serif}
    body{margin:0;min-height:100vh;display:grid;place-items:center;background:light-dark(#f1f4fa,#171c29);color:light-dark(#1d2942,#e9efff)}
    main{text-align:center;width:min(620px,85vw)}
    .icon{display:inline-block;width:112px;height:112px;object-fit:contain;filter:drop-shadow(0 10px 18px #263f7a44)}
    h1{font-size:42px;letter-spacing:-2px;margin:20px 0 4px}
    p{color:light-dark(#58667e,#aab7d0);line-height:1.5}
    form{display:flex;margin:28px auto;gap:8px}
    input,button{font:inherit;border-radius:14px;border:1px solid #8391ae66;padding:14px}
    input{flex:1;min-width:0;background:light-dark(white,#242c40)}
    button{background:#5269e9;color:white;cursor:pointer}
    small{letter-spacing:1.5px;text-transform:uppercase;color:#7989a6}
    </style></head><body><main><img class="icon" alt="SPYDER-X spider logo" src="LOGO_DATA"><h1>SPYDER-X</h1>
    <p>Your browser, your workspace.</p>
    <form action="https://www.google.com/search" method="get"><input name="q" placeholder="Search the web" autofocus><button>Search</button></form>
    <small>Local start page</small></main></body></html>
    """
        guard let url = Bundle.main.url(forResource:"StartLogo",withExtension:"png"),
              let data = try? Data(contentsOf:url) else { return template }
        return template.replacingOccurrences(of:"LOGO_DATA",with:"data:image/png;base64," + data.base64EncodedString())
    }()
    @objc func reopenTab() {
        if let address = closedTabs.popLast() { addTab(address) }
    }
    @objc func navigate() { load(bar.stringValue); window?.makeFirstResponder(content) }
    func updateAdButton() {
        adButton.state = Library.shared.adBlocking ? .on : .off
        adButton.toolTip = "Toggle built-in ad blocker"
    }
    @objc func toggleAdBlocking() {
        let lib = Library.shared
        lib.adBlocking.toggle()
        lib.save("adBlocking",lib.adBlocking)
        if lib.adBlocking { AdRules.shared.prepare() }
        for browser in App.shared.browsers {
            browser.updateAdButton()
            browser.applyAdRules()
        }
        applyAdRules()
    }
    func applyAdRules() {
        for page in pages {
            let controller = page.web.configuration.userContentController
            if let rule = AdRules.shared.compiled {
                controller.remove(rule)
                if Library.shared.adBlocking { controller.add(rule) }
            }
        }
    }
    @objc func openLiveChat() {
        guard let url = current?.web.url, let host = url.host?.lowercased(),
              host == "youtube.com" || host.hasSuffix(".youtube.com"),
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else {
            showError("Open a YouTube live video first"); return
        }
        let videoID = parts.queryItems?.first(where: { $0.name == "v" })?.value
            ?? (parts.path.hasPrefix("/live/") ? String(parts.path.dropFirst(6).split(separator:"/").first ?? "") : nil)
        guard let id = videoID, !id.isEmpty else {
            showError("Open a YouTube live video first"); return
        }
        var chat = URLComponents()
        chat.scheme = "https"; chat.host = "www.youtube.com"; chat.path = "/live_chat"
        chat.queryItems = [URLQueryItem(name:"v",value:id)]
        if let address = chat.url?.absoluteString { addTab(address) }
    }
    @objc func back() {
        if let page = current, page.audioView != nil {
            page.audioView?.player?.pause(); page.audioView = nil
            page.mediaKind = nil; page.mediaURL = nil
            display()
        } else { current?.web.goBack() }
    }
    @objc func forward() { current?.web.goForward() }
    @objc func reloadPage() { if current?.web.isLoading == true { current?.web.stopLoading() } else { current?.web.reload() } }
    @objc func home() { load(Library.shared.home) }
    @objc func bookmark() {
        guard let web = current?.web, let url = web.url else { return }
        let lib = Library.shared
        if !lib.marks.contains(where: { $0.url == url.absoluteString }) {
            lib.marks.append(Mark(url: url.absoluteString,title: web.title ?? url.absoluteString)); lib.save("bookmarks",lib.marks)
        }
        refreshBookmarks()
        status.stringValue = "  Bookmark saved"
    }
    func saveSession() {
        guard !privateMode else { return }
        let lib = Library.shared
        lib.session = pages.map { $0.isStartPage ? "about:home" : ($0.web.url?.absoluteString ?? "about:home") }
        lib.save("session",lib.session)
    }
    func windowWillClose(_ notification: Notification) { App.shared.remove(self) }
    func showError(_ message: String) { status.stringValue = "  " + message }
    @objc func showBookmarks() {
        let marks = Library.shared.marks
        listWindow("Bookmarks", rows: marks.map { ($0.title, $0.url) }, removable: true) { [weak self] i, remove in
            if remove { let lib = Library.shared; if lib.marks.indices.contains(i) { lib.marks.remove(at: i); lib.save("bookmarks",lib.marks); self?.refreshBookmarks() } }
            else if marks.indices.contains(i) { self?.addTab(marks[i].url) }
        }
    }
    @objc func showHistory() {
        let visits = Library.shared.visits
        listWindow("History", rows: visits.map { ($0.title, $0.url) }, removable: true, clear: true) { [weak self] i, remove in
            let lib = Library.shared
            if remove { if i == -1 { lib.visits = [] } else if lib.visits.indices.contains(i) { lib.visits.remove(at: i) }; lib.save("history",lib.visits) }
            else if visits.indices.contains(i) { self?.addTab(visits[i].url) }
        }
    }
    func receive(_ download: WKDownload) {
        DownloadsManager.shared.receive(download,privateMode:privateMode)
    }
    @objc func showDownloads() { DownloadsManager.shared.show() }
    @objc func findPage() {
        let alert = NSAlert(); alert.messageText = "Find in page"
        let field = NSTextField(frame: NSRect(x:0,y:0,width:320,height:24)); alert.accessoryView = field
        alert.addButton(withTitle: "Find"); alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            current?.web.find(field.stringValue, configuration: WKFindConfiguration()) { [weak self] result in
                if !result.matchFound { self?.status.stringValue = "  No matches" }
            }
        }
    }
    @objc func zoomIn() { if let w = current?.web { w.pageZoom = min(3,w.pageZoom + 0.1) } }
    @objc func zoomOut() { if let w = current?.web { w.pageZoom = max(0.5,w.pageZoom - 0.1) } }
    @objc func zoomReset() { current?.web.pageZoom = 1 }
    @objc func printPage() { if let w = current?.web { w.printOperation(with: .shared).run() } }
}

final class Lists: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var rows: [(String,String)]
    var filtered: [Int] = []
    var callback: (Int,Bool) -> Void
    let table = NSTableView()
    let search = NSSearchField()
    init(_ title: String, rows: [(String,String)], removable: Bool, clear: Bool, callback: @escaping (Int,Bool) -> Void) {
        self.rows = rows; self.callback = callback
        let w = NSWindow(contentRect: NSRect(x:0,y:0,width:650,height:440),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        super.init(window:w)
        w.title = title; w.center()
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top:12,left:12,bottom:12,right:12); w.contentView = stack
        search.placeholderString = "Search " + title.lowercased(); search.delegate = self
        stack.addArrangedSubview(search)
        search.widthAnchor.constraint(equalTo: stack.widthAnchor, constant:-24).isActive = true
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.documentView = table
        for (id,name,width) in [("title","Title",260.0),("url","Address",350.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id)); col.title = name; col.width = width; table.addTableColumn(col)
        }
        table.dataSource = self; table.delegate = self; table.target = self; table.doubleAction = #selector(openRow)
        stack.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant:-24).isActive = true
        scroll.setContentHuggingPriority(.defaultLow, for:.vertical)
        let actions = NSStackView(); actions.orientation = .horizontal
        actions.addArrangedSubview(button("Open", nil, self, #selector(openRow)))
        if removable { actions.addArrangedSubview(button("Remove", nil, self, #selector(removeRow))) }
        if clear { actions.addArrangedSubview(button("Clear all", nil, self, #selector(clearRows))) }
        stack.addArrangedSubview(actions)
        filtered = Array(rows.indices); table.reloadData(); showWindow(nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let pair = rows[filtered[row]]
        let field = NSTextField(labelWithString: tableColumn?.identifier.rawValue == "title" ? pair.0 : pair.1)
        field.lineBreakMode = .byTruncatingTail
        return field
    }
    func controlTextDidChange(_ obj: Notification) {
        let q = search.stringValue.lowercased()
        filtered = rows.indices.filter { q.isEmpty || (rows[$0].0 + " " + rows[$0].1).lowercased().contains(q) }
        table.reloadData()
    }
    @objc func openRow() {
        guard filtered.indices.contains(table.selectedRow) else { return }
        callback(filtered[table.selectedRow],false); window?.close()
    }
    @objc func removeRow() {
        guard filtered.indices.contains(table.selectedRow) else { return }
        callback(filtered[table.selectedRow],true); window?.close()
    }
    @objc func clearRows() { callback(-1,true); window?.close() }
}
var lists: [Lists] = []
func listWindow(_ title: String, rows: [(String,String)], removable: Bool = false, clear: Bool = false, callback: @escaping (Int,Bool) -> Void) {
    lists.append(Lists(title,rows:rows,removable:removable,clear:clear,callback:callback))
}

final class App: NSObject, NSApplicationDelegate {
    static let shared = App()
    var browsers: [Browser] = []
    var browser: Browser? { browsers.first { $0.window === NSApp.keyWindow } ?? browsers.last }
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        let saved = Library.shared.session
        AdRules.shared.prepare()
        browsers.append(Browser(urls:saved))
        NSApp.activate(ignoringOtherApps:true)
    }
    func remove(_ b: Browser) { browsers.removeAll { $0 === b } }
    func application(_ application: NSApplication, open urls: [URL]) {
        let addresses = urls.filter { ["http","https"].contains($0.scheme?.lowercased() ?? "") }.map(\.absoluteString)
        guard !addresses.isEmpty else { return }
        if let browser = browser, !browser.privateMode {
            for address in addresses { browser.addTab(address) }
        } else { browsers.append(Browser(urls:addresses)) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { newWindow() }; return true
    }
    @objc func newWindow() { browsers.append(Browser()) }
    @objc func privateWindow() { browsers.append(Browser(privateMode:true)) }
    @objc func newTab() { browser?.newTab() }
    @objc func closeTab() { browser?.closeTab() }
    @objc func reopenTab() { browser?.reopenTab() }
    @objc func focusBar() { browser?.focusBar() }
    @objc func openLiveChat() { browser?.openLiveChat() }
    @objc func back() { browser?.back() }
    @objc func forward() { browser?.forward() }
    @objc func reloadPage() { browser?.reloadPage() }
    @objc func bookmark() { browser?.bookmark() }
    @objc func extensions() {
        let alert = NSAlert()
        alert.messageText = "SPYDER-X Extensions"
        alert.informativeText = "Built-in add-ons"
        let toggle = NSButton(checkboxWithTitle:"Ad Blocker", target:nil, action:nil)
        toggle.state = Library.shared.adBlocking ? .on : .off
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading
        stack.addArrangedSubview(toggle)
        stack.addArrangedSubview(NSTextField(labelWithString:"Filters common ad domains and YouTube display ads."))
        alert.accessoryView = stack
        alert.addButton(withTitle:"Done")
        alert.runModal()
        if (toggle.state == .on) != Library.shared.adBlocking { browser?.toggleAdBlocking() }
    }
    @objc func toggleAds() { browser?.toggleAdBlocking() }
    @objc func history() { browser?.showHistory() }
    @objc func bookmarks() { browser?.showBookmarks() }
    @objc func downloads() { browser?.showDownloads() }
    @objc func findPage() { browser?.findPage() }
    @objc func zoomIn() { browser?.zoomIn() }
    @objc func zoomOut() { browser?.zoomOut() }
    @objc func zoomReset() { browser?.zoomReset() }
    @objc func printPage() { browser?.printPage() }
    @objc func nextTab() {
        if let b = browser, !b.pages.isEmpty { b.index = (b.index + 1) % b.pages.count; b.display() }
    }
    @objc func preferences() {
        let lib = Library.shared
        let alert = NSAlert(); alert.messageText = "SPYDER-X Preferences"
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading
        let home = NSTextField(string:lib.home); let search = NSTextField(string:lib.search)
        home.widthAnchor.constraint(equalToConstant:380).isActive = true
        search.widthAnchor.constraint(equalToConstant:380).isActive = true
        stack.addArrangedSubview(NSTextField(labelWithString:"Homepage address")); stack.addArrangedSubview(home)
        stack.addArrangedSubview(NSTextField(labelWithString:"Search URL prefix (ends with query parameter)")); stack.addArrangedSubview(search)
        alert.accessoryView = stack; alert.addButton(withTitle:"Save"); alert.addButton(withTitle:"Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            if home.stringValue == "about:home" || ["https","http"].contains(URL(string:home.stringValue)?.scheme ?? "") { lib.home = home.stringValue; lib.save("home",lib.home) }
            if let u = URL(string:search.stringValue), ["https","http"].contains(u.scheme ?? "") { lib.search = search.stringValue; lib.save("search",lib.search) }
        }
    }
    func setupMenu() {
        let main = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = NSMenuItem(); main.addItem(item); let sub = NSMenu(title:name); item.submenu = sub; return sub
        }
        func item(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command]) {
            let i = NSMenuItem(title:title,action:action,keyEquivalent:key); i.keyEquivalentModifierMask = mods; i.target = self; menu.addItem(i)
        }
        let app = menu("SPYDER-X")
        item(app,"Preferences…",#selector(preferences),",")
        app.addItem(.separator())
        app.addItem(withTitle:"Quit SPYDER-X",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = menu("File")
        item(file,"New Window",#selector(newWindow),"n")
        item(file,"New Private Window",#selector(privateWindow),"n",[.command,.shift])
        item(file,"New Tab",#selector(newTab),"t")
        item(file,"Close Tab",#selector(closeTab),"w")
        item(file,"Reopen Closed Tab",#selector(reopenTab),"t",[.command,.shift])
        item(file,"Open Address",#selector(focusBar),"l")
        item(file,"Print…",#selector(printPage),"p")
        let edit = menu("Edit")
        for (title,sel,key) in [("Undo",Selector(("undo:")),"z"),("Cut",#selector(NSText.cut(_:)),"x"),("Copy",#selector(NSText.copy(_:)),"c"),("Paste",#selector(NSText.paste(_:)),"v"),("Select All",#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:title,action:sel,keyEquivalent:key)
        }
        item(edit,"Find in Page…",#selector(findPage),"f")
        let view = menu("View")
        item(view,"Open YouTube Live Chat",#selector(openLiveChat))
        item(view,"Extensions…",#selector(extensions))
        item(view,"Toggle Ad Blocker",#selector(toggleAds))
        item(view,"Reload",#selector(reloadPage),"r")
        item(view,"Zoom In",#selector(zoomIn),"+")
        item(view,"Zoom Out",#selector(zoomOut),"-")
        item(view,"Actual Size",#selector(zoomReset),"0")
        let hist = menu("History")
        item(hist,"Back",#selector(back),"["); item(hist,"Forward",#selector(forward),"]")
        item(hist,"Show History",#selector(history),"y")
        let bm = menu("Bookmarks")
        item(bm,"Bookmark This Page",#selector(bookmark),"d"); item(bm,"Show Bookmarks",#selector(bookmarks),"b",[.command,.shift])
        let win = menu("Window")
        item(win,"Next Tab",#selector(nextTab),"]",[.command,.shift])
        item(win,"Downloads",#selector(downloads),"j",[.command,.shift])
        NSApp.mainMenu = main
    }
}
let application = NSApplication.shared
application.setActivationPolicy(.regular)
application.delegate = App.shared
application.run()
