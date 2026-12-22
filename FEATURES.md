# SPYDER-X — browser feature notebook

## Browser essentials
- Address and search field, back, forward, reload, stop, home.
- Multiple tabs, new tab, close tab, select tab, reopen closed tab.
- Local browsing history with search and deletion.
- Bookmarks with add, open and remove.
- Downloads with progress and local file destination.
- Page title, loading indicator, find in page, zoom and printing.
- Restore normal tabs when reopening the app.
- Private windows with temporary website data and no saved history or session.
- Preferences for homepage and search provider.
- Keyboard shortcuts and standard macOS menus.

## Privacy boundaries
SPYDER-X stores its own history, bookmarks and normal session locally. Websites and search providers still receive requests and can collect information. Private windows do not prevent websites or network operators from observing traffic. Downloaded files remain on disk.

## Initial scope
Native macOS interface using Apple WebKit on Apple Silicon. Extensions, account sync, password management and a full developer tools suite are outside this initial release.

## Interface inventory
- Window controls, tab strip, tab selection and close buttons.
- Address field, search, back/forward, reload/stop, home and bookmark controls.
- Loading progress, page title, status, keyboard shortcuts and native menus.
- Start page, preferences, history and bookmark libraries.
- Download destination chooser and current-window download list.
- Find in page, page zoom and printing.

## Additional features to evaluate
- Tab groups, pinned tabs, tab search, drag reordering and split views.
- Rich download queue with speed, pause, resume and persistent records.
- Bookmark folders, import/export and sortable history.
- Per-site preferences, permission prompts and site data management.
- Password manager, autofill, reading list and reader mode.
- Extensions, developer tools, accessibility testing and localization.
- Multiple profiles, session recovery and optional synchronization.
- Distribution approval, updates and comprehensive compatibility testing.

## Implementation status
The initial app implements basic tabs, navigation, local history and bookmarks, downloads, preferences, find, zoom, print, a local start page, and temporary website storage for private tabs. The download list is held in memory for the current window. Normal session restoration stores addresses. The implementation uses system WebKit for page rendering.

## Version 1.1
- Persistent New Tab button and existing File > New Tab command.
- Built-in ad blocker toggle and Extensions panel.
- Common ad-domain rules and cosmetic YouTube display-ad rules. In-stream video ads are not reliably filtered.
- Third-party Chrome extensions are not supported.
