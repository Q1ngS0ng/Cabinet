import Foundation
import Observation

/// One editable JSON file per language, shared by native views and the help window.
struct LanguagePack: Codable {
    struct Guide: Codable {
        struct Chapter: Codable {
            let title: String
            let markdown: String
        }
        let source: String
        let chapters: [Chapter]
    }
    struct Release: Codable {
        let version: String?
        let date: String?
        let changes: [String]
    }
    let name: String
    let strings: [String: String]
    let guide: Guide?
    let changelog: [Release]?
}

struct LocalizationCatalog {
    struct Language: Identifiable {
        let id: String
        let name: String
    }
    let packs: [String: LanguagePack]
    let languages: [Language]
    private let english: LanguagePack
    private static let placeholder = try! NSRegularExpression(pattern: #"\{(\d+)\}"#)

    init(directory: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var packs: [String: LanguagePack] = [:]
        for file in files where file.pathExtension == "json" {
            packs[file.deletingPathExtension().lastPathComponent] = try JSONDecoder().decode(LanguagePack.self, from: Data(contentsOf: file))
        }
        guard let english = packs["en"] else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Localization/en.json is required"))
        }
        self.packs = packs
        self.english = english
        languages = packs.map { Language(id: $0.key, name: $0.value.name) }.sorted { $0.id < $1.id }
    }

    /// Honor an exact locale first, then its script/base language, then the next preference.
    func resolve(_ preferences: [String]) -> String {
        for preference in preferences {
            let normalized = preference.replacingOccurrences(of: "_", with: "-").lowercased()
            if let exact = languages.first(where: { $0.id.lowercased() == normalized }) { return exact.id }
            let base = normalized.split(separator: "-").first
            let candidates = languages.filter { $0.id.lowercased().split(separator: "-").first == base }
            let script = Locale.Language(identifier: preference).script
            if let match = candidates.first(where: { Locale.Language(identifier: $0.id).script == script }) { return match.id }
            if let match = candidates.first { return match.id }
        }
        return "en"
    }

    func text(_ key: String, language: String, arguments: [String] = []) -> String {
        let template = packs[language]?.strings[key] ?? english.strings[key] ?? key
        var result = template
        // Replace only tokens in the template; user text containing braces or % remains literal.
        for match in Self.placeholder.matches(in: template, range: NSRange(template.startIndex..., in: template)).reversed() {
            guard let token = Range(match.range(at: 1), in: template), let index = Int(template[token]),
                  arguments.indices.contains(index), let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: arguments[index])
        }
        return result
    }

    func content(for language: String) -> LanguagePack {
        let pack = packs[language] ?? english
        let releases = (english.changelog ?? []).map { original in
            pack.changelog?.first(where: { $0.version == original.version }) ?? original
        }
        return LanguagePack(name: pack.name, strings: english.strings.merging(pack.strings) { _, translated in translated },
                            guide: pack.guide ?? english.guide, changelog: releases)
    }
}

/// The shared selection is observable so mounted pages redraw without losing their state.
@Observable final class L10n {
    static let catalog = try! LocalizationCatalog(directory: Bundle.cabinetResources.url(forResource: "Localization", withExtension: nil)!)
    private static let shared = L10n()
    private var selection = L10n.catalog.resolve(UserDefaults.standard.string(forKey: "language").map { [$0] } ?? Locale.preferredLanguages)
    private init() {}

    static var language: String {
        get { shared.selection }
        set {
            let resolved = catalog.resolve([newValue])
            shared.selection = resolved
            UserDefaults.standard.set(resolved, forKey: "language")
        }
    }
    static var locale: Locale { Locale(identifier: language) }
    static var languages: [LocalizationCatalog.Language] { catalog.languages }
    static func text(_ key: String, _ arguments: String...) -> String {
        catalog.text(key, language: language, arguments: arguments)
    }
    static func helpContent(language: String) -> [String: Any] {
        let data = try! JSONEncoder().encode(catalog.content(for: language))
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }
}
