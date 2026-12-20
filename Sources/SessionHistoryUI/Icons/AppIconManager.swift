import AppKit
import SessionHistoryCore

/// Applies and remembers the icon chosen in Settings.
///
/// The choice is shown in two places:
/// - the Dock while the app runs (`NSApplication.applicationIconImage`), and
/// - the .app bundle itself (`NSWorkspace.setIcon`), so Finder, Launchpad and the Dock
///   show it while the app is closed. Choosing the bundled icon removes the custom one.
@MainActor
public enum AppIconManager {
    static let defaultsKey = "appIconStyle"
    /// `AppIconStyle.artworkRevision` of the icon last written to the bundle.
    static let revisionKey = "appIconRevision"

    public static var current: AppIconStyle {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(AppIconStyle.init(rawValue:)) ?? .bundled
    }

    /// Call once at launch: the Dock shows the saved choice, and the bundle's icon is set
    /// again if it no longer matches (a rebuild or reinstall replaces the bundle, an update
    /// can bring new drawings).
    public static func applySavedIcon() {
        let style = current
        showInDock(style)
        guard let bundle = appBundle else { return }
        let isCustom = style != .bundled
        let isOutdated = isCustom && UserDefaults.standard.integer(forKey: revisionKey) != AppIconStyle.artworkRevision
        guard isOutdated || isCustom != hasCustomIcon(bundle) else { return }
        Task { _ = await writeBundleIcon(style, bundle: bundle) }
    }

    /// Switches to `style`. Returns a message when the bundle's icon could not be changed
    /// (the Dock still shows the new icon while the app is open).
    public static func select(_ style: AppIconStyle) async -> String? {
        UserDefaults.standard.set(style.rawValue, forKey: defaultsKey)
        showInDock(style)
        guard let bundle = appBundle else { return nil } // started with `swift run`: no bundle
        if await writeBundleIcon(style, bundle: bundle) {
            return nil
        }
        return tr("無法變更 app 檔案上的圖示（可能沒有寫入 \(bundle.deletingLastPathComponent().path) 的權限），目前只有 app 開著時，Dock 會顯示新圖示。", "Could not change the icon on the app file (writing to \(bundle.deletingLastPathComponent().path) may not be allowed). The Dock shows the new icon only while the app is open.")
    }

    private static func showInDock(_ style: AppIconStyle) {
        // nil restores the icon named in the bundle's Info.plist.
        NSApplication.shared.applicationIconImage = style == .bundled ? nil : style.image()
    }

    private static var appBundle: URL? {
        let bundle = Bundle.main.bundleURL
        return bundle.pathExtension == "app" ? bundle : nil
    }

    /// Writing the icon into the bundle takes about a second, so it runs off the main thread.
    private static func writeBundleIcon(_ style: AppIconStyle, bundle: URL) async -> Bool {
        let written = await Task.detached(priority: .userInitiated) {
            let image: NSImage? = (style == .bundled) ? nil : style.bitmap(pixels: 1024).map {
                NSImage(cgImage: $0, size: NSSize(width: 512, height: 512))
            }
            return NSWorkspace.shared.setIcon(image, forFile: bundle.path, options: [])
        }.value
        if written { UserDefaults.standard.set(AppIconStyle.artworkRevision, forKey: revisionKey) }
        return written
    }

    /// Whether Finder shows a custom icon on the bundle: the "has custom icon" bit
    /// (0x0400 in the folder's Finder flags, bytes 8–9 of com.apple.FinderInfo).
    private static func hasCustomIcon(_ bundle: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        let size = getxattr(bundle.path, "com.apple.FinderInfo", &info, info.count, 0, 0)
        return size >= 10 && info[8] & 0x04 != 0
    }
}
