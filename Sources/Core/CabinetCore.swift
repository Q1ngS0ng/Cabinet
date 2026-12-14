import AppKit
import OSLog

enum AppIdentity {
    static let bundleIdentifier = "app.local.cabinet"
    static var displayName: String { L10n.text("app.name") }
    static var brandName: String { L10n.text("app.brandName") }
    @MainActor static let brandImage: NSImage = {
        let url = Bundle.cabinetResources.url(forResource: "mark", withExtension: "svg", subdirectory: "Help/assets")!
        let image = NSImage(contentsOf: url)!
        image.size = NSSize(width: 26, height: 26)
        return image
    }()
    @MainActor static let appIcon: NSImage = Bundle.main.url(forResource: "Cabinet", withExtension: "icns")
        .flatMap(NSImage.init(contentsOf:)) ?? brandImage

    @MainActor static func installAppIcon(in app: NSApplication) {
        // Sparkle reads the named application icon, not NSApplication's icon property.
        NSImage(named: NSImage.applicationIconName)?.setName(nil)
        appIcon.setName(NSImage.applicationIconName)
        app.applicationIconImage = appIcon
    }
}

struct DiagnosticLog {
    private let logger: Logger
    init(_ category: String) { logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: category) }
    func note(_ message: String) { logger.notice("\(message, privacy: .public)") }
    func problem(_ message: String) { logger.error("\(message, privacy: .public)") }
}

enum AXFailure: Error, Equatable {
    case apiDisabled, cannotComplete, invalidElement, unsupported, other(Int32)
}
