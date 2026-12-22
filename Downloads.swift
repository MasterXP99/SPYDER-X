import AppKit
import WebKit

struct DownloadRecord: Codable {
    var id: UUID
    var name: String
    var path: String
    var date: Date
}

final class DownloadItem {
    let id = UUID()
    var name = "Download"
    var destination: URL?
    var state = "Starting"
    var received: Int64 = 0
    var total: Int64 = -1
    var speed: Double = 0
    var lastBytes: Int64 = 0
    var lastTime = Date()
    var date = Date()
    var privateMode = false
    var download: WKDownload?
    init(privateMode: Bool) { self.privateMode = privateMode }
    init(record: DownloadRecord) {
        name = record.name; destination = URL(fileURLWithPath:record.path)
        date = record.date; state = "Finished"
        if let size = try? FileManager.default.attributesOfItem(atPath:record.path)[.size] as? NSNumber {
            received = size.int64Value; total = received
        }
    }
    var fraction: Double { total > 0 ? min(1,Double(received)/Double(total)) : 0 }
}

func byteText(_ bytes: Double) -> String {
    ByteCountFormatter.string(fromByteCount:Int64(max(0,bytes)),countStyle:.file)
}

final class DownloadsManager: NSObject, WKDownloadDelegate {
    static let shared = DownloadsManager()
    var items: [DownloadItem] = []
    private var active: [ObjectIdentifier: DownloadItem] = [:]
    private var timer: Timer?
    private var panel: DownloadsPanel?
    override init() {
        super.init()
        let records = Library.shared.read("downloads", [DownloadRecord].self) ?? []
        items = records.map { DownloadItem(record:$0) }
        timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            self?.tick()
        }
    }
    func receive(_ download: WKDownload, privateMode: Bool) {
        let key = ObjectIdentifier(download)
        guard active[key] == nil else { return }
        let item = DownloadItem(privateMode:privateMode)
        item.name = download.originalRequest?.url?.lastPathComponent.nonEmpty ?? "Download"
        item.download = download
        active[key] = item; items.insert(item,at:0)
        download.delegate = self
        panel?.reloadItems()
        App.shared.browser?.showError("Download started")
    }
    private func uniqueDestination(_ filename: String) throws -> URL {
        let dir = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask)[0]
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let safe = URL(fileURLWithPath:filename).lastPathComponent
        let base = safe.isEmpty || safe == "." || safe == ".." ? "Download" : safe
        var url = dir.appendingPathComponent(base)
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath:url.path) {
            let name = stem + " (\(n))" + (ext.isEmpty ? "" : "." + ext)
            url = dir.appendingPathComponent(name); n += 1
        }
        return url
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard let item = active[ObjectIdentifier(download)] else { completionHandler(nil); return }
        do {
            let url = try uniqueDestination(suggestedFilename)
            item.name = url.lastPathComponent; item.destination = url
            item.total = response.expectedContentLength
            item.state = "Downloading"
            item.lastTime = Date()
            completionHandler(url)
            panel?.refreshItems()
        } catch {
            item.state = "Failed"
            item.download = nil; active.removeValue(forKey:ObjectIdentifier(download))
            completionHandler(nil); panel?.refreshItems()
            App.shared.browser?.showError(error.localizedDescription)
        }
    }
    private func tick() {
        let now = Date()
        for item in active.values {
            guard let download = item.download else { continue }
            let progress = download.progress
            var bytes = max(0,progress.completedUnitCount)
            if let path = item.destination?.path,
               let size = try? FileManager.default.attributesOfItem(atPath:path)[.size] as? NSNumber {
                bytes = max(bytes,size.int64Value)
            }
            if progress.totalUnitCount > 0 { item.total = progress.totalUnitCount }
            let elapsed = now.timeIntervalSince(item.lastTime)
            if elapsed > 0 { item.speed = Double(max(0,bytes-item.lastBytes))/elapsed }
            item.received = bytes; item.lastBytes = bytes; item.lastTime = now
        }
        panel?.refreshItems()
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let item = active.removeValue(forKey:ObjectIdentifier(download)) else { return }
        item.state = "Finished"; item.speed = 0; item.download = nil
        if let url = item.destination, let size = try? FileManager.default.attributesOfItem(atPath:url.path)[.size] as? NSNumber {
            item.received = size.int64Value; item.total = item.received
        }
        saveRecords(); panel?.refreshItems()
        App.shared.browser?.showError("Download finished · " + item.name)
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let item = active.removeValue(forKey:ObjectIdentifier(download)) else { return }
        if item.state != "Cancelled" { item.state = "Failed · " + error.localizedDescription }
        item.speed = 0; item.download = nil; panel?.refreshItems()
    }
    func cancel(_ item: DownloadItem) {
        guard let download = item.download else { return }
        item.state = "Cancelled"; item.speed = 0
        active.removeValue(forKey:ObjectIdentifier(download)); item.download = nil
        download.cancel { _ in }
        panel?.refreshItems()
    }
    private func saveRecords() {
        let records = items.compactMap { item -> DownloadRecord? in
            guard item.state == "Finished", !item.privateMode, let url = item.destination else { return nil }
            return DownloadRecord(id:item.id,name:item.name,path:url.path,date:item.date)
        }
        Library.shared.save("downloads",records)
    }
    func show() {
        if panel == nil { panel = DownloadsPanel(manager:self) }
        panel?.showWindow(nil); panel?.window?.makeKeyAndOrderFront(nil)
        panel?.refreshItems()
    }
    func clearFinished() {
        items.removeAll { $0.state == "Finished" || $0.state == "Cancelled" || $0.state.hasPrefix("Failed") }
        saveRecords(); panel?.reloadItems()
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private final class DownloadsDocument: NSView {
    override var isFlipped: Bool { true }
}

final class DownloadCard: NSView {
    weak var manager: DownloadsManager?
    let item: DownloadItem
    let title = NSTextField(labelWithString:"")
    let detail = NSTextField(labelWithString:"")
    let progress = NSProgressIndicator()
    let open = NSButton(title:"Open",target:nil,action:nil)
    let reveal = NSButton(title:"Show in Finder",target:nil,action:nil)
    let cancel = NSButton(title:"Cancel",target:nil,action:nil)
    init(item: DownloadItem, manager: DownloadsManager) {
        self.item = item; self.manager = manager
        super.init(frame:.zero)
        wantsLayer = true; layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        title.stringValue = item.name
        title.font = .systemFont(ofSize:14,weight:.semibold); title.lineBreakMode = .byTruncatingMiddle
        title.frame = NSRect(x:14,y:75,width:560,height:20); title.autoresizingMask = [.width]
        addSubview(title)
        detail.font = .systemFont(ofSize:12); detail.textColor = .secondaryLabelColor
        detail.frame = NSRect(x:14,y:51,width:560,height:20); detail.autoresizingMask = [.width]
        addSubview(detail)
        progress.style = .bar; progress.isIndeterminate = false
        progress.minValue = 0; progress.maxValue = 1
        progress.frame = NSRect(x:14,y:39,width:560,height:7); progress.autoresizingMask = [.width]
        addSubview(progress)
        for (b,sel,x,w) in [(open,#selector(openFile),14.0,66.0),(reveal,#selector(revealFile),85,125),(cancel,#selector(cancelFile),215,70)] {
            b.target = self; b.action = sel; b.frame = NSRect(x:x,y:7,width:w,height:27)
            addSubview(b)
        }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func refresh() {
        title.stringValue = item.name
        let running = item.state == "Starting" || item.state == "Downloading"
        let sizes = byteText(Double(item.received)) + (item.total > 0 ? " / " + byteText(Double(item.total)) : "")
        let rate = running ? " · " + byteText(item.speed) + "/s" : ""
        let percent = running && item.total > 0 ? " · \(Int(item.fraction*100))%" : ""
        detail.stringValue = item.state + " · " + sizes + rate + percent
        progress.doubleValue = item.state == "Finished" ? 1 : item.fraction
        progress.isHidden = !running && item.state != "Finished"
        open.isHidden = running || item.state != "Finished"
        reveal.isHidden = open.isHidden
        cancel.isHidden = !running
    }
    @objc func openFile() { if let url = item.destination { NSWorkspace.shared.open(url) } }
    @objc func revealFile() { if let url = item.destination { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc func cancelFile() { manager?.cancel(item) }
}

final class DownloadsPanel: NSWindowController {
    weak var manager: DownloadsManager?
    private let scroll = NSScrollView()
    private let doc = DownloadsDocument()
    private var cards: [DownloadCard] = []
    init(manager: DownloadsManager) {
        self.manager = manager
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:650,height:480),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        super.init(window:w)
        w.title = "SPYDER-X Downloads"; w.center()
        let root = NSView(frame:w.contentView!.bounds); w.contentView = root
        let heading = NSTextField(labelWithString:"Downloads")
        heading.font = .systemFont(ofSize:22,weight:.semibold)
        heading.frame = NSRect(x:18,y:438,width:300,height:30); heading.autoresizingMask = [.minYMargin]
        root.addSubview(heading)
        let clear = NSButton(title:"Clear list",target:self,action:#selector(clearList))
        clear.frame = NSRect(x:535,y:438,width:100,height:28); clear.autoresizingMask = [.minXMargin,.minYMargin]
        root.addSubview(clear)
        scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.frame = NSRect(x:10,y:8,width:630,height:420); scroll.autoresizingMask = [.width,.height]
        scroll.documentView = doc; root.addSubview(scroll)
        reloadItems()
    }
    required init?(coder: NSCoder) { fatalError() }
    func reloadItems() {
        doc.subviews.forEach { $0.removeFromSuperview() }; cards = []
        guard let manager = manager else { return }
        let width = max(450,scroll.contentSize.width)
        if manager.items.isEmpty {
            let empty = NSTextField(labelWithString:"No downloads yet")
            empty.textColor = .secondaryLabelColor; empty.frame = NSRect(x:15,y:15,width:250,height:24)
            doc.addSubview(empty)
        }
        for (i,item) in manager.items.enumerated() {
            let card = DownloadCard(item:item,manager:manager)
            card.frame = NSRect(x:6,y:CGFloat(i)*110+5,width:width-12,height:102)
            card.autoresizingMask = [.width]
            doc.addSubview(card); cards.append(card)
        }
        doc.frame = NSRect(x:0,y:0,width:width,height:max(scroll.contentSize.height,CGFloat(cards.count)*110+10))
    }
    func refreshItems() {
        if cards.map({$0.item.id}) != manager?.items.map({$0.id}) { reloadItems() }
        for card in cards { card.refresh() }
    }
    @objc func clearList() { manager?.clearFinished() }
}

final class MediaWebView: WKWebView {
    weak var browser: Browser?
    private var contextPoint = NSPoint.zero
    override func menu(for event: NSEvent) -> NSMenu? {
        contextPoint = convert(event.locationInWindow,from:nil)
        let menu = super.menu(for:event) ?? NSMenu()
        menu.addItem(.separator())
        let item = NSMenuItem(title:"Save image",action:#selector(saveImage),keyEquivalent:"")
        item.target = self; menu.addItem(item)
        let link = NSMenuItem(title:"Download linked file",action:#selector(downloadLink),keyEquivalent:"")
        link.target = self; menu.addItem(link)
        return menu
    }
    @objc private func downloadLink() {
        let x = Int(contextPoint.x)
        let y = Int(isFlipped ? contextPoint.y : bounds.height-contextPoint.y)
        let script = "(() => { const e = document.elementFromPoint(\(x), \(y)); const a = e && e.closest('a[href]'); return a ? a.href : null; })()"
        evaluateJavaScript(script) { [weak self] value, _ in
            guard let self = self else { return }
            guard let text = value as? String, let url = URL(string:text) else {
                self.browser?.showError("No link found at pointer"); return
            }
            self.downloadURL(url)
        }
    }
    @objc private func saveImage() {
        let x = Int(contextPoint.x)
        let y = Int(isFlipped ? contextPoint.y : bounds.height-contextPoint.y)
        let script = "(() => { const e = document.elementFromPoint(\(x), \(y)); const img = e && (e.closest('img') || e.querySelector('img')); return img ? (img.currentSrc || img.src) : null; })()"
        evaluateJavaScript(script) { [weak self] value, _ in
            guard let self = self else { return }
            guard let text = value as? String, let url = URL(string:text) else {
                self.browser?.showError("No image found at pointer"); return
            }
            self.downloadURL(url)
        }
    }
    func downloadURL(_ url: URL) {
        startDownload(using:URLRequest(url:url)) { [weak self] download in self?.browser?.receive(download) }
    }
}
