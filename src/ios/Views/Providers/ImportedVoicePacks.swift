import Combine
import Foundation

// MARK: - Imported voice packs  [T-voice-pack-import]
//
// User-imported voice lists for Fish Audio / FineVoice, in the JSON shape
// these lists are commonly shared in:
//
//   {
//     "<group name>": {
//       "token": "…", "sort": 1, "desc": "…", "url": "…", "alias": "…",
//       "type": "FineVoice" | "fish.audio",
//       "list": [
//         { "name": "…", "desc": "…", "img": "https://…/cover.jpg",
//           "vid": "<voice id>" }
//       ]
//     },
//     …
//   }
//
// `vid` is the vendor voice id (FineVoice slug/UUID, Fish Audio reference
// id) and is used as-is when a voice is added to Voice Output. The `token`
// field is deliberately never read or stored: synthesis always uses the
// provider instance's own API key.
//
// A group can hold thousands of voices, so packs persist as one JSON file
// under Application Support rather than in UserDefaults. Re-importing a
// group with the same vendor + name merges into it, de-duplicating by
// `vid` (existing voices keep their place, new ones append); the group's
// desc/url/alias refresh from the newer file when present.

// MARK: - Model

enum ImportedVoiceVendor: String, Codable, CaseIterable {
    case fish
    case fine

    /// Classifies a group's `type` value ("FineVoice", "fish.audio", …),
    /// case-insensitively by substring.
    init?(typeString: String) {
        let type = typeString.lowercased()
        if type.contains("fish") {
            self = .fish
        } else if type.contains("finevoice") || type.contains("fine voice") {
            self = .fine
        } else {
            return nil
        }
    }

    var displayName: String {
        switch self {
        case .fish: return "Fish Audio"
        case .fine: return "FineVoice"
        }
    }
}

struct ImportedVoice: Codable, Identifiable, Hashable {
    var name: String
    var desc: String
    /// Cover image URL string; may be empty.
    var img: String
    /// Vendor voice id.
    var vid: String

    var id: String { vid }
}

struct ImportedVoicePack: Codable, Identifiable, Hashable {
    var name: String
    var desc: String
    var url: String
    var alias: String
    var vendor: ImportedVoiceVendor
    var voices: [ImportedVoice]

    /// Stable across imports: same vendor + group name is the same pack.
    var id: String { "\(vendor.rawValue):\(name)" }
}

// MARK: - Parsing

struct ImportedVoicePackParseResult {
    var packs: [ImportedVoicePack]
    /// Groups dropped for an unknown/missing `type` or an empty/missing list.
    var skippedGroups: Int
    /// Voices dropped for a missing `vid` or a duplicate `vid` in the group.
    var skippedVoices: Int

    var voiceCount: Int { packs.reduce(0) { $0 + $1.voices.count } }
}

struct ImportedVoicePackImportError: Error {
    /// Ready to show in an alert.
    var message: String
}

enum ImportedVoicePackParser {
    /// Parses one import file. Throws only when nothing usable is in it;
    /// individual bad groups/voices are skipped and counted instead.
    static func parse(_ data: Data) throws -> ImportedVoicePackParseResult {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ImportedVoicePackImportError(message: AppLocalized(
                "This file is not valid JSON. Choose a voice pack file whose top level maps group names to voice lists.",
                comment: "Voice pack import error: file is not JSON"))
        }
        guard let groups = object as? [String: Any] else {
            throw ImportedVoicePackImportError(message: AppLocalized(
                "This file is not a voice pack. The top level must be an object mapping group names to voice lists, each with a \"type\" of FineVoice or fish.audio and a \"list\" of voices.",
                comment: "Voice pack import error: top level is not a dictionary; keep the quoted field names as is"))
        }

        var skippedGroups = 0
        var skippedVoices = 0
        // Keep the file's own ordering where it provides one (`sort`),
        // falling back to group name so the result is deterministic.
        var parsed: [(sort: Double, pack: ImportedVoicePack)] = []
        for (rawName, rawGroup) in groups {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty,
                  let group = rawGroup as? [String: Any],
                  let type = stringValue(group["type"]),
                  let vendor = ImportedVoiceVendor(typeString: type),
                  let list = group["list"] as? [Any], !list.isEmpty else {
                skippedGroups += 1
                continue
            }

            var voices: [ImportedVoice] = []
            var seenVids = Set<String>()
            for rawVoice in list {
                guard let voice = rawVoice as? [String: Any],
                      let vid = stringValue(voice["vid"])?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !vid.isEmpty, !seenVids.contains(vid) else {
                    skippedVoices += 1
                    continue
                }
                seenVids.insert(vid)
                let voiceName = stringValue(voice["name"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                voices.append(ImportedVoice(
                    name: voiceName.isEmpty ? vid : voiceName,
                    desc: stringValue(voice["desc"]) ?? "",
                    img: stringValue(voice["img"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    vid: vid))
            }
            guard !voices.isEmpty else {
                skippedGroups += 1
                continue
            }
            parsed.append((sort: sortValue(group["sort"]), pack: ImportedVoicePack(
                name: name,
                desc: stringValue(group["desc"]) ?? "",
                url: stringValue(group["url"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                alias: stringValue(group["alias"]) ?? "",
                vendor: vendor,
                voices: voices)))
        }

        guard !parsed.isEmpty else {
            throw ImportedVoicePackImportError(message: AppLocalized(
                "No usable voice groups were found. Each group needs a \"type\" of FineVoice or fish.audio and a non-empty \"list\" whose voices have a \"vid\".",
                comment: "Voice pack import error: no valid groups; keep the quoted field names as is"))
        }
        parsed.sort {
            if $0.sort != $1.sort { return $0.sort < $1.sort }
            return $0.pack.name.localizedStandardCompare($1.pack.name) == .orderedAscending
        }
        return ImportedVoicePackParseResult(
            packs: parsed.map(\.pack),
            skippedGroups: skippedGroups,
            skippedVoices: skippedVoices)
    }

    /// Strings pass through; numbers stringify (a `vid` is occasionally
    /// written unquoted). Anything else is treated as absent.
    private static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let string as String: return string
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    private static func sortValue(_ value: Any?) -> Double {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let string as String: return Double(string) ?? .greatestFiniteMagnitude
        default: return .greatestFiniteMagnitude
        }
    }
}

// MARK: - Persistence

struct ImportedVoicePackMergeSummary {
    var groups: Int
    /// Voices that were not already in their group.
    var voicesAdded: Int
    /// Voices already present (same `vid`) in their group.
    var voicesAlreadyPresent: Int
}

/// All imported packs, persisted as JSON under Application Support.
/// Main-thread only, like the views that drive it.
final class ImportedVoicePackStore: ObservableObject {
    static let shared = ImportedVoicePackStore()

    @Published private(set) var packs: [ImportedVoicePack] = []
    private var didLoad = false

    private init() {}

    /// Pure filters over `packs` — call `loadIfNeeded()` from `onAppear`
    /// first, never from a view body (loading publishes).
    func packs(for vendor: ImportedVoiceVendor) -> [ImportedVoicePack] {
        packs.filter { $0.vendor == vendor }
    }

    func pack(id: String) -> ImportedVoicePack? {
        packs.first { $0.id == id }
    }

    /// Merges parsed packs into the stored ones (see the file header for
    /// the merge rule) and persists. Throws a displayable error when the
    /// file cannot be written; nothing changes in memory in that case.
    @discardableResult
    func importPacks(_ incoming: [ImportedVoicePack]) throws -> ImportedVoicePackMergeSummary {
        loadIfNeeded()
        var merged = packs
        var voicesAdded = 0
        var voicesAlreadyPresent = 0
        for pack in incoming {
            if let index = merged.firstIndex(where: { $0.id == pack.id }) {
                var existing = merged[index]
                if !pack.desc.isEmpty { existing.desc = pack.desc }
                if !pack.url.isEmpty { existing.url = pack.url }
                if !pack.alias.isEmpty { existing.alias = pack.alias }
                var known = Set(existing.voices.map(\.vid))
                for voice in pack.voices {
                    if known.contains(voice.vid) {
                        voicesAlreadyPresent += 1
                    } else {
                        known.insert(voice.vid)
                        existing.voices.append(voice)
                        voicesAdded += 1
                    }
                }
                merged[index] = existing
            } else {
                merged.append(pack)
                voicesAdded += pack.voices.count
            }
        }
        try save(merged)
        packs = merged
        return ImportedVoicePackMergeSummary(
            groups: incoming.count,
            voicesAdded: voicesAdded,
            voicesAlreadyPresent: voicesAlreadyPresent)
    }

    func delete(packId: String) throws {
        loadIfNeeded()
        let remaining = packs.filter { $0.id != packId }
        guard remaining.count != packs.count else { return }
        try save(remaining)
        packs = remaining
    }

    // MARK: File

    private var fileURL: URL {
        AppDirectories.applicationSupport
            .appendingPathComponent("ImportedVoicePacks", isDirectory: true)
            .appendingPathComponent("packs.json")
    }

    func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ImportedVoicePack].self, from: data) else {
            // Missing file is the normal first run. An unreadable one is
            // left in place (not overwritten) until the next import/delete.
            return
        }
        packs = decoded
    }

    private func save(_ packs: [ImportedVoicePack]) throws {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(packs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw ImportedVoicePackImportError(message: AppLocalized(
                "The imported voices could not be saved: \(error.localizedDescription)",
                comment: "Voice pack import error: saving the pack file failed"))
        }
    }
}
