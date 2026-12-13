import Cocoa
import FlutterMacOS

/// Native side of the "open this file" channel. Queues a path until Dart
/// asks for it (cold start), then pushes later paths directly (warm start).
final class FileOpenBridge {
  static let shared = FileOpenBridge()

  private var channel: FlutterMethodChannel?
  private var queuedPath: String?
  private var isDartReady = false

  func install(on messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.hob.markdown/file_open",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "getInitialFile" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.isDartReady = true
      let path = self.queuedPath
      self.queuedPath = nil
      result(path)
    }
    self.channel = channel
  }

  func open(_ path: String) {
    if isDartReady, let channel = channel {
      channel.invokeMethod("onFileOpened", arguments: path)
    } else {
      queuedPath = path
    }
  }
}

/// Keeps macOS from adding Edit menu items the app can't support.
///
/// AppKit adds Writing Tools and AutoFill to any menu titled "Edit", and
/// adds them again each time Flutter rebuilds the menu bar. Both only work
/// with AppKit's own text views, so in a Flutter app they are always greyed
/// out. Dictation and Emoji & Symbols insert text the ordinary way and
/// work, so they stay.
///
/// The items are recognised by AppKit's identifiers for them (checked on
/// macOS 27). If a future macOS renames them, they simply show up again.
final class EditMenuCleaner {
  static let shared = EditMenuCleaner()

  private static let unwanted: Set<String> = [
    "__NSTextViewContextSubmenuIdentifierWritingTools",
    "_NSMenuItemLegacyWritingToolsSeparatorIdentifier",
    "_NSMenuItemAutoFillIdentifier",
  ]

  private var observer: NSObjectProtocol?

  func install() {
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: NSMenu.didAddItemNotification, object: nil, queue: .main
    ) { note in
      guard let menu = note.object as? NSMenu,
        let index = note.userInfo?["NSMenuItemIndex"] as? Int,
        index < menu.items.count,
        Self.isUnwanted(menu.items[index])
      else { return }
      // Not while AppKit is still adding to the menu.
      DispatchQueue.main.async { Self.prune(menu) }
    }
  }

  private static func isUnwanted(_ item: NSMenuItem) -> Bool {
    unwanted.contains(item.identifier?.rawValue ?? "")
  }

  private static func prune(_ menu: NSMenu) {
    for item in menu.items.reversed() where isUnwanted(item) {
      menu.removeItem(item)
    }
    // Tidy the separators the removed items leave behind: none at either
    // end and never two in a row.
    var previousWasSeparator = true
    for item in menu.items {
      if item.isSeparatorItem && previousWasSeparator {
        menu.removeItem(item)
        continue
      }
      previousWasSeparator = item.isSeparatorItem
    }
    if let last = menu.items.last, last.isSeparatorItem {
      menu.removeItem(last)
    }
  }
}

@main
class AppDelegate: FlutterAppDelegate {
  override func application(_ application: NSApplication, open urls: [URL]) {
    if let url = urls.first(where: { $0.isFileURL }) {
      handleOpenFile(url.path)
    }
    super.application(application, open: urls)
  }

  override func application(_ sender: NSApplication, openFile filename: String) -> Bool {
    handleOpenFile(filename)
    return true
  }

  override func application(_ sender: NSApplication, openFiles filenames: [String]) {
    if let first = filenames.first {
      handleOpenFile(first)
    }
    sender.reply(toOpenOrPrint: .success)
  }

  private func handleOpenFile(_ path: String) {
    FileOpenBridge.shared.open(path)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
