/// Recognizing the host alone does not establish that it owns one controllable menu.
enum InputMenuHost {
    static let bundleID = "com.apple.TextInputMenuAgent"
    static let selectionKey = bundleID + ":single"

    static func matches(_ identifier: String?) -> Bool {
        identifier?.lowercased() == bundleID.lowercased()
    }
}
