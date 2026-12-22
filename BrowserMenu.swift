import AppKit
import WebKit

private final class MenuDocument: NSView {
    override var isFlipped: Bool { true }
}

private final class MenuRow: NSButton {
    var run: (() -> Void)?
    var trailing = ""
    var hovered = false
    private var tracking: NSTrackingArea?
    init(_ title: String, symbol: String?, trailing: String = "", enabled: Bool = true, run: @escaping () -> Void) {
        self.run = run; self.trailing = trailing
        super.init(frame:.zero)
        self.title = title
        isBordered = false; alignment = .left; font = .systemFont(ofSize:13)
        if let symbol = symbol {
            image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            imagePosition = .imageLeading
        }
        self.isEnabled = enabled
        target = self; action = #selector(activateRow)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func activateRow() { run?() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        if hovered && isEnabled {
            NSColor.selectedControlColor.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:2,dy:1),xRadius:7,yRadius:7).fill()
        }
        super.draw(dirtyRect)
        if !trailing.isEmpty {
            let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:12),.foregroundColor:NSColor.secondaryLabelColor]
            let text = NSAttributedString(string:trailing,attributes:attrs)
            let size = text.size()
            text.draw(at:NSPoint(x:bounds.width-size.width-12,y:(bounds.height-size.height)/2))
        }
    }
}

final class BrowserMenu: NSViewController {
    weak var browser: Browser?
    let popover = NSPopover()
    private let scroll = NSScrollView()
    private let doc = MenuDocument()
    private var section = "main"
    private let width: CGFloat = 342
    private var y: CGFloat = 12
    init(browser: Browser) {
        self.browser = browser
        super.init(nibName:nil,bundle:nil)
        popover.behavior = .transient
        popover.contentViewController = self
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        view = NSView(frame:NSRect(x:0,y:0,width:width,height:680))
        scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.autoresizingMask = [.width,.height]
        scroll.frame = view.bounds
        scroll.documentView = doc
        view.addSubview(scroll)
    }
    func show(from button: NSView) {
        section = "main"
        _ = view
        render()
        popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    private func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString:text)
        l.font = .systemFont(ofSize:size,weight:weight); l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        return l
    }
    private func heading(_ text: String) {
        y += 7
        let l = label(text,size:13,weight:.medium)
        l.frame = NSRect(x:15,y:y,width:width-30,height:20)
        doc.addSubview(l); y += 23
    }
    private func group(_ body: () -> Void) {
        let start = y
        let bg = NSView()
        bg.wantsLayer = true; bg.layer?.cornerRadius = 12
        let dark = view.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        bg.layer?.backgroundColor = (dark ? NSColor(calibratedWhite:0.23,alpha:1) : NSColor(calibratedRed:0.90,green:0.93,blue:0.97,alpha:1)).cgColor
        doc.addSubview(bg)
        y += 3; body(); y += 3
        bg.frame = NSRect(x:12,y:start,width:width-24,height:y-start)
        y += 8
    }
    private func row(_ title: String, _ symbol: String, trailing: String = "", enabled: Bool = true, action: @escaping () -> Void) {
        let b = MenuRow(title,symbol:symbol,trailing:trailing,enabled:enabled,run:action)
        b.frame = NSRect(x:17,y:y,width:width-34,height:32)
        doc.addSubview(b); y += 32
    }
    private func perform(_ action: @escaping (Browser) -> Void) {
        popover.performClose(nil)
        if let browser = browser { action(browser) }
    }
    private func go(_ name: String) {
        section = name; render(); scroll.contentView.scroll(to:.zero); scroll.reflectScrolledClipView(scroll.contentView)
    }
    private func render() {
        doc.subviews.forEach { $0.removeFromSuperview() }; tileTargets = []; y = 12
        if section != "main" {
            group {
                row("Back to menu","chevron.left") { [weak self] in self?.go("main") }
            }
        }
        switch section {
        case "main": mainMenu()
        case "History":
            heading("History")
            group {
                row("Show history","clock",trailing:"⌘Y") { [weak self] in self?.perform { $0.showHistory() } }
                row("Reopen closed tab","arrow.uturn.backward",trailing:"⇧⌘T") { [weak self] in self?.perform { $0.reopenTab() } }
            }
        case "Bookmarks and lists":
            heading("Bookmarks and lists")
            group {
                row("Bookmark this page","star",trailing:"⌘D") { [weak self] in self?.perform { $0.bookmark() } }
                row("Show bookmarks","books.vertical") { [weak self] in self?.perform { $0.showBookmarks() } }
            }
        case "Tab groups":
            heading("Tab groups")
            group {
                row("Save current tabs as a group","square.stack.3d.up") { [weak self] in self?.perform { $0.saveTabGroup() } }
                for (i,g) in Library.shared.tabGroups.enumerated() {
                    row(g.name,"folder") { [weak self] in self?.perform { $0.openTabGroup(i) } }
                }
            }
        case "Find and edit":
            heading("Find and edit")
            group {
                row("Find in page","magnifyingglass",trailing:"⌘F") { [weak self] in self?.perform { $0.findPage() } }
                row("Copy page address","link") { [weak self] in self?.perform { $0.copyAddress() } }
            }
        case "Cast, save and share":
            heading("Cast, save and share")
            group {
                row("Cast","airplayvideo",enabled:false) {}
                row("Save page as…","square.and.arrow.down") { [weak self] in self?.perform { $0.savePage() } }
                row("Copy link","link") { [weak self] in self?.perform { $0.copyAddress() } }
                row("Share…","square.and.arrow.up") { [weak self] in self?.perform { $0.shareAddress() } }
            }
        case "More tools":
            heading("More tools")
            group {
                row("Tab search","magnifyingglass") { [weak self] in self?.perform { $0.showTabs() } }
                row("Open YouTube live chat","text.bubble") { [weak self] in self?.perform { $0.openLiveChat() } }
                row("Reading mode","doc.plaintext",enabled:false) {}
            }
        default: break
        }
        let screenHeight = browser?.window?.screen?.visibleFrame.height ?? 900
        let height = min(y+5,min(730,screenHeight-80))
        doc.frame = NSRect(x:0,y:0,width:width,height:y+5)
        view.setFrameSize(NSSize(width:width,height:height))
        popover.contentSize = NSSize(width:width,height:height)
    }
    private func mainMenu() {
        let logo = NSImageView(frame:NSRect(x:17,y:y,width:27,height:27))
        logo.image = tabIcon; logo.imageScaling = .scaleProportionallyUpOrDown
        doc.addSubview(logo)
        let brand = label("SPYDER-X",size:16,weight:.semibold)
        brand.frame = NSRect(x:51,y:y+3,width:220,height:22); doc.addSubview(brand)
        y += 34
        group {
            row("Set SPYDER-X as default browser","globe") { [weak self] in self?.perform { $0.setDefaultBrowser() } }
        }
        group {
            let actions: [(String,String,() -> Void)] = [
                ("New tab","plus.rectangle", { [weak self] in self?.perform { $0.newTab() } }),
                ("New window","macwindow", { [weak self] in self?.perform { _ in App.shared.newWindow() } }),
                ("Private","eye.slash", { [weak self] in self?.perform { _ in App.shared.privateWindow() } })
            ]
            for (i,a) in actions.enumerated() {
                let b = NSButton(title:a.0,target:nil,action:nil)
                b.image = NSImage(systemSymbolName:a.1,accessibilityDescription:a.0)
                b.imagePosition = .imageAbove; b.bezelStyle = .rounded
                let target = MenuTile(action:a.2)
                b.target = target; b.action = #selector(MenuTile.fire)
                tileTargets.append(target)
                b.frame = NSRect(x:18+CGFloat(i)*104,y:y,width:96,height:55)
                doc.addSubview(b)
            }
            y += 58
        }
        heading("Your SPYDER-X")
        group {
            row("Person 1 · Local profile","person.crop.circle",trailing:"›") { [weak self] in self?.perform { $0.showLocalProfile() } }
            row("Passwords and autofill","key",trailing:"›",enabled:false) {}
            row("History","clock",trailing:"›") { [weak self] in self?.go("History") }
            row("Downloads","arrow.down.circle",trailing:"⇧⌘J") { [weak self] in self?.perform { $0.showDownloads() } }
            row("Bookmarks and lists","star",trailing:"›") { [weak self] in self?.go("Bookmarks and lists") }
            row("Tab groups","square.grid.2x2",trailing:"›") { [weak self] in self?.go("Tab groups") }
            row("Extensions","puzzlepiece.extension",trailing:"›") { [weak self] in self?.perform { _ in App.shared.extensions() } }
            row("Delete browsing history","trash") { [weak self] in self?.perform { $0.clearHistoryFromMenu() } }
        }
        heading("Tools and actions")
        group {
            let zoom = label("Zoom",size:13)
            zoom.frame = NSRect(x:26,y:y,width:56,height:34); doc.addSubview(zoom)
            let minus = MenuRow("−",symbol:nil) { [weak self] in self?.browser?.zoomOut(); self?.render() }
            minus.frame = NSRect(x:100,y:y,width:32,height:32); doc.addSubview(minus)
            let percent = label("\(Int((browser?.current?.web.pageZoom ?? 1)*100))%")
            percent.alignment = .center; percent.frame = NSRect(x:134,y:y,width:64,height:32); doc.addSubview(percent)
            let plus = MenuRow("+",symbol:nil) { [weak self] in self?.browser?.zoomIn(); self?.render() }
            plus.frame = NSRect(x:200,y:y,width:32,height:32); doc.addSubview(plus)
            let full = MenuRow("",symbol:"arrow.up.left.and.arrow.down.right") { [weak self] in self?.perform { $0.window?.toggleFullScreen(nil) } }
            full.frame = NSRect(x:258,y:y,width:48,height:32); doc.addSubview(full)
            y += 36
        }
        group {
            row("Print","printer",trailing:"⌘P") { [weak self] in self?.perform { $0.printPage() } }
            row("Search this tab","magnifyingglass") { [weak self] in self?.perform { $0.findPage() } }
            row("Translate","character.bubble",enabled:false) {}
            row("Find and edit","text.magnifyingglass",trailing:"›") { [weak self] in self?.go("Find and edit") }
            row("Cast, save and share","square.and.arrow.up",trailing:"›") { [weak self] in self?.go("Cast, save and share") }
            row("More tools","wrench",trailing:"›") { [weak self] in self?.go("More tools") }
        }
        let settings = MenuRow("Settings",symbol:"gearshape") { [weak self] in self?.perform { _ in App.shared.preferences() } }
        settings.frame = NSRect(x:17,y:y,width:145,height:34); doc.addSubview(settings)
        let help = MenuRow("Help",symbol:"questionmark.circle",trailing:"›") { [weak self] in self?.perform { $0.showMenuHelp() } }
        help.frame = NSRect(x:174,y:y,width:150,height:34); doc.addSubview(help)
        y += 39
    }
    private var tileTargets: [MenuTile] = []
}

private final class MenuTile: NSObject {
    let action: () -> Void
    init(action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}
