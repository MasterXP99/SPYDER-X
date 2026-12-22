"""SPYDER-X desktop browser for Windows and Linux."""
import base64
import json
import os
import sys
import time
from pathlib import Path

from PySide6.QtCore import QCoreApplication, QObject, Signal, QStandardPaths, Qt, QTimer, QUrl
from PySide6.QtGui import QAction, QDesktopServices, QIcon, QKeySequence
from PySide6.QtWidgets import (
    QApplication, QDialog, QHBoxLayout, QLabel, QLineEdit, QListWidget,
    QListWidgetItem, QMainWindow, QMenu, QMessageBox, QProgressBar,
    QPushButton, QTabBar, QStackedWidget, QToolButton, QVBoxLayout, QWidget,
)
from PySide6.QtWebEngineCore import QWebEnginePage, QWebEngineProfile
from PySide6.QtWebEngineWidgets import QWebEngineView


def resource(name):
    return Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parent)) / name


def address(text):
    text = text.strip()
    if not text:
        return QUrl("about:blank")
    if text.startswith(("https://", "http://", "file://", "about:")):
        return QUrl(text)
    if "." in text and " " not in text:
        return QUrl("https://" + text)
    return QUrl("https://www.google.com/search").resolved(
        QUrl("?q=" + bytes(QUrl.toPercentEncoding(text)).decode("ascii"))
    )


def unique_path(directory, filename):
    name = Path(filename.replace("\\", "/")).name
    if not name or name in (".", ".."):
        name = "Download"
    path = directory / name
    n = 1
    while path.exists():
        path = directory / f"{Path(name).stem} ({n}){Path(name).suffix}"
        n += 1
    return path


class Store:
    def __init__(self):
        self.directory = Path(QStandardPaths.writableLocation(
            QStandardPaths.StandardLocation.AppDataLocation))
        self.directory.mkdir(parents=True, exist_ok=True)
        self.path = self.directory / "library.json"
        try:
            self.data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            self.data = {}
        self.data.setdefault("bookmarks", [
            {"title": "Google", "url": "https://www.google.com"},
            {"title": "YouTube", "url": "https://www.youtube.com"},
        ])
        for key in ("history", "downloads", "session", "groups"):
            self.data.setdefault(key, [])

    def save(self):
        temp = self.path.with_suffix(".tmp")
        temp.write_text(json.dumps(self.data, ensure_ascii=False, indent=2), encoding="utf-8")
        temp.replace(self.path)


class Page(QWebEnginePage):
    def __init__(self, profile, window, parent):
        super().__init__(profile, parent)
        self.window = window

    def createWindow(self, kind):
        return self.window.new_tab().page()


class View(QWebEngineView):
    def __init__(self, profile, window):
        super().__init__()
        self.setPage(Page(profile, window, self))
        self.window = window

    def contextMenuEvent(self, event):
        menu = self.createStandardContextMenu()
        request = self.lastContextMenuRequest()
        if request:
            media = request.mediaUrl()
            link = request.linkUrl()
            if media.isValid() and not media.isEmpty():
                menu.addAction("Download media", lambda: self.page().download(media))
            if link.isValid() and not link.isEmpty():
                menu.addAction("Download linked file", lambda: self.page().download(link))
        menu.exec(event.globalPos())


class DownloadsDialog(QDialog):
    def __init__(self, manager, parent=None):
        super().__init__(parent)
        self.manager = manager
        self.setWindowTitle("SPYDER-X Downloads")
        self.resize(620, 420)
        self.layout = QVBoxLayout(self)
        self.layout.addWidget(QLabel("Downloads"))
        self.list = QListWidget()
        self.layout.addWidget(self.list)
        buttons = QHBoxLayout()
        for text, fn in (("Open", self.open_file), ("Show in folder", self.reveal),
                         ("Cancel download", self.cancel), ("Clear finished", self.clear)):
            b = QPushButton(text)
            b.clicked.connect(fn)
            buttons.addWidget(b)
        self.layout.addLayout(buttons)
        self.refresh()

    def refresh(self):
        selected = self.list.currentRow()
        self.list.clear()
        for entry in self.manager.entries:
            total = entry.get("total", -1)
            received = entry.get("received", 0)
            progress = f"{100 * received // total}%" if total > 0 else f"{received // 1024} KB"
            self.list.addItem(f"{entry['name']}  ·  {entry['state']}  ·  {progress}  ·  {entry.get('speed', 0)/1024:.0f} KB/s")
        if selected >= 0 and selected < self.list.count():
            self.list.setCurrentRow(selected)

    def entry(self):
        row = self.list.currentRow()
        return self.manager.entries[row] if 0 <= row < len(self.manager.entries) else None

    def open_file(self):
        entry = self.entry()
        if entry and entry["state"] == "Finished":
            QDesktopServices.openUrl(QUrl.fromLocalFile(entry["path"]))

    def reveal(self):
        entry = self.entry()
        if entry:
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(Path(entry["path"]).parent)))

    def cancel(self):
        entry = self.entry()
        if entry and entry.get("request"):
            entry["request"].cancel()

    def clear(self):
        self.manager.entries[:] = [e for e in self.manager.entries if e.get("request")]
        self.manager.persist()
        self.refresh()


class Downloads:
    def __init__(self, store):
        self.store = store
        self.entries = [dict(e) for e in store.data["downloads"]]
        self.dialog = None
        self.reserved = set()
        self.timer = QTimer()
        self.timer.timeout.connect(self.tick)
        self.timer.start(1000)

    def receive(self, request, private=False):
        directory = Path(QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DownloadLocation))
        directory.mkdir(parents=True, exist_ok=True)
        name = request.suggestedFileName() or request.downloadFileName() or "Download"
        path = unique_path(directory, name)
        while str(path) in self.reserved:
            path = unique_path(directory, f"{path.stem} copy{path.suffix}")
        self.reserved.add(str(path))
        request.setDownloadDirectory(str(directory))
        request.setDownloadFileName(path.name)
        entry = {"name": path.name, "path": str(path), "state": "Downloading",
                 "received": 0, "total": -1, "speed": 0, "request": request,
                 "private": private, "last": 0, "time": time.monotonic()}
        self.entries.insert(0, entry)
        request.stateChanged.connect(lambda state: self.state_changed(entry, state))
        request.accept()
        self.show()

    def state_changed(self, entry, state):
        from PySide6.QtWebEngineCore import QWebEngineDownloadRequest
        S = QWebEngineDownloadRequest.DownloadState
        if state in (S.DownloadCompleted, S.DownloadCancelled, S.DownloadInterrupted):
            entry["state"] = {S.DownloadCompleted: "Finished", S.DownloadCancelled: "Cancelled",
                              S.DownloadInterrupted: "Interrupted"}[state]
            entry["speed"] = 0
            self.reserved.discard(entry["path"])
            entry.pop("request", None)
            self.persist()
            if self.dialog:
                self.dialog.refresh()

    def tick(self):
        now = time.monotonic()
        for entry in self.entries:
            request = entry.get("request")
            if request:
                received = request.receivedBytes()
                entry["speed"] = max(0, received - entry["last"]) / max(.01, now - entry["time"])
                entry.update(received=received, total=request.totalBytes(), last=received, time=now)
        if self.dialog and self.dialog.isVisible():
            self.dialog.refresh()

    def persist(self):
        self.store.data["downloads"] = [
            {k: e[k] for k in ("name", "path", "state", "received", "total", "speed")}
            for e in self.entries if e["state"] == "Finished" and not e.get("private")
        ]
        self.store.save()

    def show(self, parent=None):
        if not self.dialog:
            self.dialog = DownloadsDialog(self, parent)
        self.dialog.show()
        self.dialog.raise_()
        self.dialog.activateWindow()


class Tabs(QObject):
    currentChanged = Signal(int)
    tabCloseRequested = Signal(int)

    def __init__(self, parent):
        super().__init__(parent)
        self.bar = QTabBar(parent)
        self.bar.setTabsClosable(True)
        self.bar.setMovable(True)
        self.bar.setExpanding(False)
        self.stack = QStackedWidget(parent)
        self.bar.currentChanged.connect(self.select)
        self.bar.tabCloseRequested.connect(self.tabCloseRequested)

    def select(self, index):
        view = self.widget(index)
        if view:
            self.stack.setCurrentWidget(view)
        self.currentChanged.emit(index)

    def tabBar(self):
        return self.bar

    def widget(self, index):
        return self.bar.tabData(index) if index >= 0 else None

    def currentWidget(self):
        return self.widget(self.bar.currentIndex())

    def currentIndex(self):
        return self.bar.currentIndex()

    def count(self):
        return self.bar.count()

    def indexOf(self, view):
        return next((i for i in range(self.count()) if self.widget(i) is view), -1)

    def addTab(self, view, icon, title):
        self.stack.addWidget(view)
        blocked = self.bar.blockSignals(True)
        index = self.bar.addTab(icon, title)
        self.bar.setTabData(index, view)
        self.bar.blockSignals(blocked)
        return index

    def setCurrentIndex(self, index):
        self.bar.setCurrentIndex(index)
        self.select(index)

    def setTabText(self, index, text):
        self.bar.setTabText(index, text)

    def removeTab(self, index):
        view = self.widget(index)
        self.bar.removeTab(index)
        if view:
            self.stack.removeWidget(view)


class Browser(QMainWindow):
    def __init__(self, app_state, private=False):
        super().__init__()
        self.app_state = app_state
        self.private = private
        self.store = app_state.store
        self.profile = app_state.private_profile() if private else app_state.profile
        if private:
            self.profile.downloadRequested.connect(self.private_download)
        self.closed = []
        self.setWindowTitle("SPYDER-X" + (" — Private" if private else ""))
        self.setWindowIcon(QIcon(str(resource("StartLogo.png"))))
        self.resize(1120, 740)
        root = QWidget()
        layout = QVBoxLayout(root)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(0)
        self.setCentralWidget(root)
        self.tabs = Tabs(root)
        self.tabs.tabCloseRequested.connect(self.close_tab)
        self.tabs.currentChanged.connect(self.changed)
        self.tabs.tabBar().tabMoved.connect(lambda *_: self.save_session())
        plus = QToolButton()
        plus.setText("+")
        plus.setToolTip("New tab")
        plus.clicked.connect(lambda: self.new_tab())
        tab_header = QWidget()
        tab_row = QHBoxLayout(tab_header)
        tab_row.setContentsMargins(8, 4, 8, 2)
        tab_row.setSpacing(3)
        tab_row.addWidget(self.tabs.tabBar(), 1)
        tab_row.addWidget(plus)
        tab_header.setStyleSheet("background:#cfdef8;")
        self.tabs.tabBar().setStyleSheet("""
            QTabBar::tab {background:#cfdef8;color:#253653;padding:8px 14px;min-width:95px;border-top-left-radius:9px;border-top-right-radius:9px}
            QTabBar::tab:selected {background:#ffffff}
        """)
        layout.addWidget(tab_header)
        nav = QWidget()
        row = QHBoxLayout(nav)
        row.setContentsMargins(8, 5, 8, 5)
        for label, fn in (("‹", lambda: self.call_view("back")), ("›", lambda: self.call_view("forward")),
                          ("↻", lambda: self.call_view("reload"))):
            b = QPushButton(label)
            b.setFixedWidth(36)
            b.clicked.connect(fn)
            row.addWidget(b)
        self.url = QLineEdit()
        self.url.setPlaceholderText("Search or enter website address")
        self.url.returnPressed.connect(self.navigate)
        row.addWidget(self.url, 1)
        for label, fn in (("☆", self.bookmark), ("↓", lambda: app_state.downloads.show(self)), ("⋮", self.menu)):
            b = QPushButton(label)
            b.setFixedWidth(36)
            b.clicked.connect(fn)
            row.addWidget(b)
        layout.addWidget(nav)
        self.bookbar = QWidget()
        self.bookrow = QHBoxLayout(self.bookbar)
        self.bookrow.setContentsMargins(8, 2, 8, 4)
        layout.addWidget(self.bookbar)
        self.refresh_bookmarks()
        self.media = QWidget()
        media_row = QHBoxLayout(self.media)
        media_row.setContentsMargins(8, 2, 8, 2)
        media_row.addWidget(QLabel("Media"))
        save = QPushButton("Download")
        save.clicked.connect(self.download_media)
        media_row.addWidget(save)
        media_row.addStretch()
        layout.addWidget(self.media)
        self.media.hide()
        layout.addWidget(self.tabs.stack, 1)
        for key, fn in (("Ctrl+T", lambda: self.new_tab()), ("Ctrl+W", self.close_current),
                        ("Ctrl+L", self.focus_url), ("Ctrl+Shift+T", self.reopen),
                        ("Ctrl+D", self.bookmark), ("Ctrl+Shift+J", lambda: app_state.downloads.show(self)),
                        ("Ctrl+F", self.find), ("Ctrl+R", lambda: self.call_view("reload"))):
            action = QAction(self)
            action.setShortcut(QKeySequence(key))
            action.triggered.connect(fn)
            self.addAction(action)
        urls = [] if private else self.store.data["session"]
        for url in urls or ["about:home"]:
            self.new_tab(url)

    def view(self):
        return self.tabs.currentWidget()

    def new_tab(self, url="about:home"):
        view = View(self.profile, self)
        index = self.tabs.addTab(view, QIcon(str(resource("StartLogo.png"))), "New Tab")
        self.tabs.setCurrentIndex(index)
        view.titleChanged.connect(lambda title, v=view: self.title_changed(v, title))
        view.urlChanged.connect(lambda qurl, v=view: self.url_changed(v, qurl))
        view.loadFinished.connect(lambda ok, v=view: self.finished(v, ok))
        if url == "about:home":
            logo = base64.b64encode(resource("StartLogo.png").read_bytes()).decode()
            html = f"""<html><head><title>New Tab</title><style>
            body{{font:16px sans-serif;background:#edf2fb;color:#20314d;text-align:center;padding-top:12vh}}
            img{{width:110px}} h1{{font-size:44px}} input,button{{padding:14px;border:1px solid #aabbd4;border-radius:22px}}
            input{{width:320px}} button{{background:#416bd3;color:white}}</style></head>
            <body><img src="data:image/png;base64,{logo}"><h1>SPYDER-X</h1>
            <p>Your browser, your workspace.</p><form action="https://www.google.com/search">
            <input name="q" placeholder="Search the web"><button>Search</button></form></body></html>"""
            view.setProperty("home", True)
            view.setHtml(html, QUrl("about:blank"))
        else:
            view.setProperty("home", False)
            view.setUrl(address(url))
        return view

    def title_changed(self, view, title):
        i = self.tabs.indexOf(view)
        if i >= 0:
            self.tabs.setTabText(i, (title or "New Tab")[:28])

    def url_changed(self, view, url):
        if url.scheme() in ("http", "https", "file"):
            view.setProperty("home", False)
        if view is self.view():
            self.update_bar()
        self.save_session()

    def finished(self, view, ok):
        if ok and not self.private and view.url().scheme() in ("http", "https"):
            self.store.data["history"].insert(0, {"title": view.title() or view.url().toString(),
                                                 "url": view.url().toString()})
            self.store.data["history"] = self.store.data["history"][:10000]
            self.store.save()
        self.save_session()

    def changed(self, _):
        if hasattr(self, "url"):
            self.update_bar()
        self.save_session()

    def update_bar(self):
        view = self.view()
        if not view:
            return
        self.url.setText("" if view.property("home") else view.url().toString())
        path = view.url().path().lower()
        self.media.setVisible(path.endswith((".pdf", ".mp3", ".wav", ".ogg", ".jpg", ".jpeg", ".png", ".webp", ".gif")))

    def navigate(self):
        view = self.view()
        if view:
            view.setProperty("home", False)
            view.setUrl(address(self.url.text()))
            view.setFocus()

    def call_view(self, method):
        if self.view():
            getattr(self.view(), method)()

    def focus_url(self):
        self.url.setFocus()
        self.url.selectAll()

    def close_tab(self, index):
        view = self.tabs.widget(index)
        if not view:
            return
        if not self.private:
            self.closed.append("about:home" if view.property("home") else view.url().toString())
        self.tabs.removeTab(index)
        view.deleteLater()
        if not self.tabs.count():
            self.new_tab()
        self.save_session()

    def close_current(self):
        self.close_tab(self.tabs.currentIndex())

    def reopen(self):
        if self.closed:
            self.new_tab(self.closed.pop())

    def save_session(self):
        if self.private or not hasattr(self, "tabs"):
            return
        urls = []
        for i in range(self.tabs.count()):
            view = self.tabs.widget(i)
            urls.append("about:home" if view.property("home") else view.url().toString() or "about:home")
        if urls:
            self.store.data["session"] = urls
            self.store.save()

    def bookmark(self):
        view = self.view()
        if not view or view.url().scheme() not in ("http", "https"):
            return
        url = view.url().toString()
        if not any(b["url"] == url for b in self.store.data["bookmarks"]):
            self.store.data["bookmarks"].append({"title": view.title() or url, "url": url})
            self.store.save()
            for window in self.app_state.windows:
                window.refresh_bookmarks()
            self.refresh_bookmarks()

    def refresh_bookmarks(self):
        while self.bookrow.count():
            item = self.bookrow.takeAt(0)
            if item.widget():
                item.widget().deleteLater()
        for mark in self.store.data["bookmarks"][:12]:
            b = QPushButton(mark["title"][:18])
            b.clicked.connect(lambda checked=False, u=mark["url"]: self.new_tab(u))
            self.bookrow.addWidget(b)
        self.bookrow.addStretch()

    def list_library(self, key, title):
        dialog = QDialog(self)
        dialog.setWindowTitle(title)
        dialog.resize(580, 400)
        layout = QVBoxLayout(dialog)
        items = QListWidget()
        for record in self.store.data[key]:
            item = QListWidgetItem(record["title"] + "\n" + record["url"])
            item.setData(Qt.ItemDataRole.UserRole, record["url"])
            items.addItem(item)
        items.itemDoubleClicked.connect(lambda item: (self.new_tab(item.data(Qt.ItemDataRole.UserRole)), dialog.accept()))
        layout.addWidget(items)
        clear = QPushButton("Clear " + title.lower())
        def clear_list():
            if QMessageBox.question(dialog, "Clear list?", "Remove all entries from this list?") == QMessageBox.StandardButton.Yes:
                self.store.data[key] = []
                self.store.save()
                items.clear()
                self.refresh_bookmarks()
        clear.clicked.connect(clear_list)
        layout.addWidget(clear)
        dialog.exec()

    def find(self):
        from PySide6.QtWidgets import QInputDialog
        text, ok = QInputDialog.getText(self, "Find in page", "Search")
        if ok and self.view():
            self.view().findText(text)

    def download_media(self):
        if self.view():
            self.view().page().download(self.view().url())

    def private_download(self, request):
        self.app_state.downloads.receive(request, private=True)

    def save_group(self):
        from PySide6.QtWidgets import QInputDialog
        if self.private:
            QMessageBox.information(self, "Tab groups", "Private tabs are not saved.")
            return
        name, ok = QInputDialog.getText(self, "Save tab group", "Group name")
        if ok and name.strip():
            urls = ["about:home" if self.tabs.widget(i).property("home") else
                    self.tabs.widget(i).url().toString() for i in range(self.tabs.count())]
            self.store.data["groups"].append({"name": name.strip(), "urls": urls})
            self.store.save()

    def open_group(self, group):
        for url in group["urls"]:
            self.new_tab(url or "about:home")

    def settings(self):
        QMessageBox.information(self, "SPYDER-X Settings",
                                "SPYDER-X stores its browser library on this computer. "
                                "Use the browser menu to manage history and bookmarks.")

    def menu(self):
        m = QMenu(self)
        m.setIcon(QIcon(str(resource("StartLogo.png"))))
        m.addSection("SPYDER-X")
        m.addAction("New tab", lambda: self.new_tab())
        m.addAction("New window", lambda: self.app_state.window())
        m.addAction("Private window", lambda: self.app_state.window(True))
        m.addSeparator()
        m.addAction("History", lambda: self.list_library("history", "History"))
        m.addAction("Downloads", lambda: self.app_state.downloads.show(self))
        marks = m.addMenu("Bookmarks")
        marks.addAction("Bookmark this page", self.bookmark)
        marks.addAction("Show bookmarks", lambda: self.list_library("bookmarks", "Bookmarks"))
        groups = m.addMenu("Tab groups")
        groups.addAction("Save current tabs as a group", self.save_group)
        for group in self.store.data["groups"]:
            groups.addAction(group["name"], lambda checked=False, g=group: self.open_group(g))
        m.addSeparator()
        zoom = m.addMenu("Zoom")
        for label, delta in (("Zoom in", .1), ("Zoom out", -.1), ("Reset", 0)):
            zoom.addAction(label, lambda checked=False, d=delta: self.zoom(d))
        m.addAction("Find in page", self.find)
        m.addAction("Print", self.print_page)
        m.addAction("Settings", self.settings)
        m.exec(self.cursor().pos())

    def zoom(self, delta):
        if self.view():
            self.view().setZoomFactor(max(.5, min(3, self.view().zoomFactor()+delta)) if delta else 1)

    def print_page(self):
        if self.view():
            from PySide6.QtPrintSupport import QPrintDialog, QPrinter
            self.printer = QPrinter()
            if QPrintDialog(self.printer, self).exec():
                self.view().print(self.printer)


class AppState:
    def __init__(self):
        self.store = Store()
        self.profile = QWebEngineProfile("SPYDER-X", QApplication.instance())
        self.downloads = Downloads(self.store)
        self.profile.downloadRequested.connect(lambda request: self.downloads.receive(request))
        self.windows = []

    def private_profile(self):
        return QWebEngineProfile(QApplication.instance())

    def window(self, private=False):
        w = Browser(self, private)
        self.windows.append(w)
        w.show()
        return w


def main():
    QCoreApplication.setOrganizationName("SPYDER-X")
    QCoreApplication.setApplicationName("SPYDER-X")
    app = QApplication(sys.argv)
    app.setWindowIcon(QIcon(str(resource("StartLogo.png"))))
    state = AppState()
    state.window()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
