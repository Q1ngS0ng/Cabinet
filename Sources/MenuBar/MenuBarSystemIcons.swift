import AppKit
import Carbon
import UniformTypeIdentifiers

/// System menu extras share host processes, but their artwork belongs to each control.
@MainActor
enum MenuBarSystemIcons {
    struct Icon {
        let key: String
        let image: NSImage
    }

    struct InputSource {
        let id: String
        let image: NSImage
    }

    private static var symbols: [String: NSImage] = [:]
    private static var settingsImages: [String: NSImage] = [:]
    private static var lastInputSource: InputSource?
    private static let bluetoothArtwork = NSImage(named: NSImage.bluetoothTemplateName)
    nonisolated static func isSystemItem(_ item: MenuBarItem) -> Bool {
        let bundle = item.bundleID.lowercased()
        if item.systemIdentifier != nil || InputMenuHost.matches(bundle) { return true }
        return ["com.apple.controlcenter", "com.apple.menubaragent",
            "com.apple.systemuiserver", "com.apple.siri",
            "com.apple.sirincservice", "com.apple.spotlight", "com.apple.weather.menu", "com.apple.campo"].contains(bundle)
            || bundle.hasPrefix("com.apple.menuextra.")
    }
    private static let extraSymbols = [
        "controlcenter": "switch.2",
        "display": "display",
        "screen-mirroring": "rectangle.on.rectangle",
        "sound": "speaker.wave.2.fill",
        "wifi": "wifi",
        "clock": "clock",
        "battery": "battery.100percent",
        "keyboard-brightness": "keyboard",
        "audiovideo": "video.fill",
        "timer": "timer",
        "focus": "moon.fill",
        "spotlight": "magnifyingglass",
        "timemachine": "clock.arrow.circlepath",
        "user": "person.crop.circle"
    ]
    // These are the registered artwork types used by the Menu Bar settings extension.
    private static let settingsTypes = [
        "controlcenter": "control-center", "display": "display", "sound": "sound",
        "wifi": "wifi", "battery": "battery", "bluetooth": "bluetooth",
        "keyboard-brightness": "keyboard", "timer": "timer", "focus": "focus",
        "user": "account", "vpn": "vpn", "airdrop": "airdrop", "accessibility": "accessibility"
    ]

    static func icon(for item: MenuBarItem) -> Icon? {
        icon(for: item, inputSource: currentInputSource, siriImage: { siriArtwork }, settingsImage: settingsArtwork)
    }

    /// Inject external artwork sources; proxy routing remains the production path.
    static func icon(for item: MenuBarItem, inputSource: () -> InputSource?,
                     siriImage: () -> NSImage?, settingsImage: (String) -> NSImage? = { _ in nil }) -> Icon? {
        let bundle = item.bundleID.lowercased()
        if let extra = NativeMenuExtra.identify(item) {
            if extra == .vpn, let image = settingsImage("com.apple.graphic-icon.vpn") {
                return Icon(key: extra.identifier + ":settings-icon-v1", image: image)
            }
            return symbol(extra == .vpn ? "network" : "clock.arrow.circlepath", title: item.title).map {
                Icon(key: extra.identifier + ":native-symbol-v1", image: $0)
            }
        }
        if bundle == "com.apple.campo" {
            // Campo's application name and icon are Siri; its menu extra is Spotlight search.
            return symbol("magnifyingglass", title: item.title).map {
                Icon(key: "com.apple.campo:native-symbol-v2:search", image: $0)
            }
        }
        if bundle == "com.apple.weather.menu" {
            return symbol("cloud.sun.fill", title: item.title).map {
                Icon(key: "com.apple.weather.menu:native-symbol-v2", image: $0)
            }
        }
        if InputMenuHost.matches(bundle) {
            guard let source = inputSource(), !source.id.isEmpty else { return nil }
            return Icon(key: InputMenuHost.bundleID + ":input:" + source.id, image: source.image)
        }
        let identifier = item.systemIdentifier ?? item.id.components(separatedBy: ":id:").last ?? ""
        if ["com.apple.controlcenter", "com.apple.menubaragent"].contains(bundle),
           identifier.hasPrefix("com.apple.menuextra.") {
            let name = String(identifier.dropFirst("com.apple.menuextra.".count))
            if let type = settingsTypes[name], let image = settingsImage("com.apple.graphic-icon." + type) {
                return Icon(key: "com.apple.controlcenter:settings-icon-v1:" + name, image: image)
            }
            if name == "bluetooth" {
                return bluetoothArtwork.map { Icon(key: "com.apple.controlcenter:native-symbol-v2:bluetooth", image: $0) }
            }
            guard let symbol = extraSymbols[name] else { return nil }
            guard let image = Self.symbol(symbol, title: item.title) else { return nil }
            // A captured clock or dark menu-bar glyph is not suitable for the native icon tray.
            return Icon(key: "com.apple.controlcenter:native-symbol-v2:" + name, image: image)
        }
        if bundle == "com.apple.siri" || bundle == "com.apple.sirincservice"
            || (bundle == "com.apple.systemuiserver" && (item.title.caseInsensitiveCompare("Siri") == .orderedSame
                || item.selectionKey.lowercased() == "com.apple.systemuiserver:label:siri")) {
            // The legacy host key can contain a padded menu-bar capture, not app artwork.
            return siriImage().map { Icon(key: "com.apple.siri:native-artwork-v1", image: $0) }
        }
        return nil
    }

    private static func settingsArtwork(_ identifier: String) -> NSImage? {
        if let image = settingsImages[identifier] { return image }
        // importedAs: would manufacture unknown types and return a generic document icon.
        guard let type = UTType(identifier) else { return nil }
        let image = NSWorkspace.shared.icon(for: type)
        settingsImages[identifier] = image
        return image
    }

    private static func symbol(_ name: String, title: String) -> NSImage? {
        if let cached = symbols[name] { return cached }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: title)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.white]))
        symbols[name] = image
        return image
    }

    private static let siriArtwork: NSImage? = {
        for path in ["/System/Library/CoreServices/Siri.app", "/System/Applications/Siri.app"] {
            if let image = NSImage(contentsOfFile: path + "/Contents/Resources/AppIcon.icns") { return image }
        }
        return AppIconProvider.shared.icon(bundleID: "com.apple.Siri")
    }()

    /// Read the selected input mode each time: one host can display many different keyboards.
    private static func currentInputSource() -> InputSource? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let rawID = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        let id = Unmanaged<CFString>.fromOpaque(rawID).takeUnretainedValue() as String
        if let previous = lastInputSource, previous.id == id { return previous }
        func remember(_ image: NSImage) -> InputSource {
            let current = InputSource(id: id, image: inputSourceArtwork(image))
            lastInputSource = current
            return current
        }
        if let rawURL = TISGetInputSourceProperty(source, kTISPropertyIconImageURL) {
            let url = Unmanaged<CFURL>.fromOpaque(rawURL).takeUnretainedValue() as URL
            if let image = NSImage(contentsOf: url) { return remember(image) }
        }
        // Keyboard layouts can expose only IconRef; their host's app icon is unrelated.
        if let rawIcon = TISGetInputSourceProperty(source, kTISPropertyIconRef) {
            return remember(NSImage(iconRef: OpaquePointer(rawIcon)))
        }
        if let rawBundle = TISGetInputSourceProperty(source, kTISPropertyBundleID) {
            let bundle = Unmanaged<CFString>.fromOpaque(rawBundle).takeUnretainedValue() as String
            if let image = AppIconProvider.shared.icon(bundleID: bundle) {
                return remember(image)
            }
        }
        return nil
    }

    /// Input modes may supply black template PDFs. Keep their alpha edges and any colored artwork.
    static func inputSourceArtwork(_ image: NSImage) -> NSImage {
        guard let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: pixels.width, height: pixels.height,
                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return image }
        context.draw(pixels, in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        var visible = false
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let offset = y * context.bytesPerRow + x * 4
                guard data[offset + 3] > 0 else { continue }
                visible = true
                if data[offset] != 0 || data[offset + 1] != 0 || data[offset + 2] != 0 { return image }
            }
        }
        guard visible else { return image }
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let offset = y * context.bytesPerRow + x * 4
                let alpha = data[offset + 3]
                data[offset] = alpha; data[offset + 1] = alpha; data[offset + 2] = alpha
            }
        }
        guard let white = context.makeImage() else { return image }
        return NSImage(cgImage: white, size: image.size)
    }
}
