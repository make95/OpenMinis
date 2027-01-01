import Foundation
import CryptoKit
import Combine

// MARK: - TTS audio cache  [batch19-A]
//
// Before this, the read-aloud pipeline had NO cache at all: every queued
// unit went to the vendor's synthesize endpoint, so the same short sentence
// ("好的", a tool announcement, a greeting) was re-synthesized — and
// re-billed — every single time.
//
// Layout (dedicated directory, nothing else lives here):
//
//   Library/Caches/MinisTTSCache/v1/
//     .minis-tts-cache            marker proving the directory is ours
//     <interface>/<model>/<voice>/<sha256>.audio
//
// The file name is a SHA-256 over everything that can change the audio:
// instance id, endpoint, a hash of the API key (never the key itself),
// model, voice, the full normalized vendor-parameter fingerprint (speed /
// emotion / pitch / style / instructions / clone sample … — any parameter
// change produces a different key), the response format, and the exact
// text. Playback speed and volume are NOT in the key: synthesis always
// happens at 1× and those are applied by AVAudioPlayer, so one cached file
// serves every playback speed.
//
// Reuse policy: only COMPLETE SHORT units (<= `maxCachedChars` characters)
// are looked up and stored. A short sentence is what actually repeats, is
// cheap to keep, and is a whole utterance, so replaying it verbatim sounds
// right. Longer units are neither read from nor written to the cache: they
// almost never repeat verbatim, each file is large, and a long reply
// re-read later should be synthesized fresh with current parameters rather
// than replayed from a stale render. The offline System voice is excluded
// by the caller (no request to save, and its WAVs are bulky).
//
// Safety: every deletion (manual clear, LRU eviction) goes through
// `validatedFiles()`, which refuses to touch anything unless the root is
// exactly the expected dedicated directory, is not a symlink, and carries
// our marker file; each candidate file must additionally resolve inside
// the root. A symlink found inside is removed as a link only — its target
// is never followed or deleted.

enum TTSAudioCachePreferences {
    private static let enabledKey = "voice.ttsCache.enabled"
    private static let autoCleanKey = "voice.ttsCache.autoClean"
    private static let limitMBKey = "voice.ttsCache.limitMB"

    /// Master switch for lookup + store. Default ON.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// Evict oldest-first when the cache grows past `limitBytes`. Default ON.
    static var autoCleanEnabled: Bool {
        get { UserDefaults.standard.object(forKey: autoCleanKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoCleanKey) }
    }

    static let limitChoicesMB = [50, 100, 200, 500, 1024]
    static let defaultLimitMB = 200

    static var limitMB: Int {
        get {
            let v = UserDefaults.standard.object(forKey: limitMBKey) as? Int ?? defaultLimitMB
            return limitChoicesMB.contains(v) ? v : defaultLimitMB
        }
        set { UserDefaults.standard.set(newValue, forKey: limitMBKey) }
    }

    static var limitBytes: Int64 { Int64(limitMB) * 1024 * 1024 }
}

/// Everything that identifies one synthesized utterance. Built by
/// VoiceOutputPlayer from the candidate it is about to synthesize with.
struct TTSAudioCacheKeyMaterial {
    /// Provider instance id (the "interface" identity).
    let instanceId: String
    /// Human-readable interface name, used for the top folder only.
    let interfaceName: String
    /// Endpoint the audio came from (a relay and the official host differ).
    let endpoint: String
    /// SHA-256 hex of the API key, or "" when keyless. Never the key.
    let credentialFingerprint: String
    let model: String
    let voice: String
    /// SHA-256 hex of the normalized vendor parameters (speed, emotion, …).
    let parametersFingerprint: String
    let responseFormat: String
    let text: String
}

final class TTSAudioCache {
    static let shared = TTSAudioCache()

    /// Short-sentence threshold, in characters. 120 chars is roughly a
    /// 15–25 s utterance — comfortably a whole sentence or two (the
    /// pipeline's own batch ceiling is 220), and the size class that
    /// actually repeats verbatim.
    static let maxCachedChars = 120

    static let directoryName = "MinisTTSCache"
    static let versionName = "v1"
    static let markerName = ".minis-tts-cache"

    /// Test seam: production uses Library/Caches; tests pass a temp dir.
    let root: URL
    /// Preference providers (test seams; production reads UserDefaults).
    var isEnabledProvider: () -> Bool = { TTSAudioCachePreferences.isEnabled }
    var autoCleanProvider: () -> Bool = { TTSAudioCachePreferences.autoCleanEnabled }
    var limitBytesProvider: () -> Int64 = { TTSAudioCachePreferences.limitBytes }
    private let lock = NSLock()

    init(root: URL? = nil) {
        if let root {
            self.root = root
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.root = caches
                .appendingPathComponent(Self.directoryName, isDirectory: true)
                .appendingPathComponent(Self.versionName, isDirectory: true)
        }
    }

    // MARK: Key / path

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isCacheable(text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= maxCachedChars
    }

    /// Length-prefixed fields, so no two different field splits can collide.
    static func digest(for m: TTSAudioCacheKeyMaterial) -> String {
        let fields = [m.instanceId, m.endpoint, m.credentialFingerprint,
                      m.model, m.voice, m.parametersFingerprint,
                      m.responseFormat, m.text]
        var canonical = "minis-tts-cache-v1"
        for f in fields { canonical += "\n\(f.utf8.count):\(f)" }
        return sha256Hex(Data(canonical.utf8))
    }

    /// A folder component that is safe on disk and cannot escape the root:
    /// only [A-Za-z0-9._-] survive, "." / ".." / empty become "default",
    /// and anything that had to be rewritten (or truncated) gains a short
    /// hash suffix so two different ids never share a folder by accident.
    static func folderComponent(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var safe = ""
        var rewritten = false
        for scalar in trimmed.unicodeScalars {
            let ok = (scalar >= "a" && scalar <= "z") || (scalar >= "A" && scalar <= "Z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "." || scalar == "_" || scalar == "-"
            if ok { safe.unicodeScalars.append(scalar) } else { safe.append("_"); rewritten = true }
        }
        if safe.isEmpty || safe == "." || safe == ".." { return "default" }
        if safe.count > 64 {
            safe = String(safe.prefix(64))
            rewritten = true
        }
        if rewritten {
            safe += "-" + String(sha256Hex(Data(trimmed.utf8)).prefix(8))
        }
        return safe
    }

    func fileURL(for m: TTSAudioCacheKeyMaterial) -> URL {
        root
            .appendingPathComponent(Self.folderComponent(m.interfaceName), isDirectory: true)
            .appendingPathComponent(Self.folderComponent(m.model), isDirectory: true)
            .appendingPathComponent(Self.folderComponent(m.voice), isDirectory: true)
            .appendingPathComponent(Self.digest(for: m) + ".audio", isDirectory: false)
    }

    // MARK: Lookup / store

    /// Cached audio for this exact configuration + text, or nil. A hit
    /// refreshes the file's modification date, which is the LRU clock.
    /// Corrupt entries (empty, or not recognizable audio) are deleted and
    /// reported as a miss so the caller synthesizes fresh.
    func lookup(_ m: TTSAudioCacheKeyMaterial) -> Data? {
        guard isEnabledProvider(), Self.isCacheable(text: m.text) else { return nil }
        lock.lock(); defer { lock.unlock() }
        let url = fileURL(for: m)
        guard isInsideRoot(url),
              let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        guard Self.looksLikeAudio(data) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    /// Store freshly synthesized audio, then enforce the size limit.
    /// No-op for long text, empty/non-audio data, or when disabled.
    func store(_ data: Data, for m: TTSAudioCacheKeyMaterial) {
        guard isEnabledProvider(), Self.isCacheable(text: m.text),
              !data.isEmpty, Self.looksLikeAudio(data) else { return }
        lock.lock(); defer { lock.unlock() }
        let url = fileURL(for: m)
        guard isInsideRoot(url), ensureRootLocked() else { return }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                // Atomic-ish: write beside the target, then move into place,
                // so a crash mid-write never leaves a truncated entry that
                // a later lookup would play.
                let tmp = url.deletingLastPathComponent()
                    .appendingPathComponent(".tmp-\(UUID().uuidString)")
                try data.write(to: tmp, options: .atomic)
                do { try fm.moveItem(at: tmp, to: url) }
                catch { try? fm.removeItem(at: tmp) }
            }
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        } catch {
            return
        }
        enforceLimitLocked()
        TTSAudioCacheStore.notifyChanged()
    }

    /// Basic container sniff: MP3 (ID3 / frame sync), WAV, Ogg, MP4/M4A,
    /// FLAC, ADTS AAC. Enough to reject an error page or truncated write
    /// that a vendor handed back with a 200.
    static func looksLikeAudio(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b = [UInt8](data.prefix(12))
        if b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 { return true }              // ID3
        if b[0] == 0xFF, (b[1] & 0xE0) == 0xE0 { return true }                    // MP3/ADTS sync
        if Array(b[0..<4]) == Array("RIFF".utf8) { return true }                  // WAV
        if Array(b[0..<4]) == Array("OggS".utf8) { return true }                  // Ogg/Opus
        if Array(b[0..<4]) == Array("fLaC".utf8) { return true }                  // FLAC
        if b.count >= 8, Array(b[4..<8]) == Array("ftyp".utf8) { return true }    // MP4/M4A
        return false
    }

    // MARK: Size / clear / evict

    struct Stats: Equatable {
        var totalBytes: Int64 = 0
        var fileCount: Int = 0
    }

    func stats() -> Stats {
        lock.lock(); defer { lock.unlock() }
        var s = Stats()
        for f in validatedFilesLocked() {
            s.totalBytes += f.size
            s.fileCount += 1
        }
        return s
    }

    /// Delete every cached file. Only ever deletes inside the validated
    /// dedicated root (see `validatedFilesLocked`); the root and its
    /// marker stay, empty subfolders are pruned. Returns files removed,
    /// or nil when the directory failed validation and nothing was touched.
    @discardableResult
    func clearAll() -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard rootIsOursLocked() else { return nil }
        var removed = 0
        for f in validatedFilesLocked() {
            if (try? FileManager.default.removeItem(at: f.url)) != nil { removed += 1 }
        }
        pruneEmptyDirectoriesLocked()
        TTSAudioCacheStore.notifyChanged()
        return removed
    }

    /// Auto-clean entry point (after store, on foreground, when the limit
    /// changes). Oldest-accessed first, down to 90% of the limit so the
    /// next few stores don't each trigger another eviction pass.
    func enforceLimit() {
        lock.lock(); defer { lock.unlock() }
        enforceLimitLocked()
    }

    private func enforceLimitLocked() {
        guard autoCleanProvider(), rootIsOursLocked() else { return }
        let limit = limitBytesProvider()
        var files = validatedFilesLocked()
        var total = files.reduce(Int64(0)) { $0 + $1.size }
        guard total > limit else { return }
        let target = limit * 9 / 10
        files.sort { $0.modified < $1.modified }   // LRU: oldest first
        for f in files where total > target {
            if (try? FileManager.default.removeItem(at: f.url)) != nil {
                total -= f.size
            }
        }
        pruneEmptyDirectoriesLocked()
        TTSAudioCacheStore.notifyChanged()
    }

    // MARK: Validation (anti-accidental-deletion)

    private struct CachedFile { let url: URL; let size: Int64; let modified: Date }

    /// The root must be exactly …/MinisTTSCache/v1, must not be a symlink,
    /// and must carry our marker. If a directory exists there without the
    /// marker it is not ours to delete from — clear/evict refuse.
    private func rootIsOursLocked() -> Bool {
        let fm = FileManager.default
        let standardized = root.standardizedFileURL
        guard standardized.lastPathComponent == Self.versionName,
              standardized.deletingLastPathComponent().lastPathComponent == Self.directoryName
        else { return false }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir), isDir.boolValue
        else { return false }
        if (try? standardized.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return false
        }
        return fm.fileExists(atPath: standardized.appendingPathComponent(Self.markerName).path)
    }

    /// Create the root + marker on first store. Refuses when something
    /// already sits at the root path that is not our marked directory.
    private func ensureRootLocked() -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: root.path) { return rootIsOursLocked() }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try Data("Minis TTS audio cache. Safe to delete this whole directory.\n".utf8)
                .write(to: root.appendingPathComponent(Self.markerName))
            return rootIsOursLocked()
        } catch {
            return false
        }
    }

    private func isInsideRoot(_ url: URL) -> Bool {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(rootPath + "/")
    }

    /// Every deletable file: regular files and symlinks (link only) whose
    /// standardized path is strictly inside the validated root. The marker
    /// is excluded. Anything else — a path escaping the root, a directory —
    /// is never returned, so no caller can delete it through this type.
    private func validatedFilesLocked() -> [CachedFile] {
        guard rootIsOursLocked() else { return [] }
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root.standardizedFileURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                                         .fileSizeKey, .contentModificationDateKey],
            options: []) else { return [] }
        var out: [CachedFile] = []
        for case let url as URL in enumerator {
            guard isInsideRoot(url), url.lastPathComponent != Self.markerName else { continue }
            let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                          .fileSizeKey, .contentModificationDateKey])
            let isLink = values?.isSymbolicLink == true
            guard isLink || values?.isRegularFile == true else { continue }
            out.append(CachedFile(
                url: url,
                size: isLink ? 0 : Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate ?? .distantPast))
        }
        return out
    }

    /// Remove now-empty interface/model/voice folders (deepest first).
    /// Only directories strictly inside the root, only when empty.
    private func pruneEmptyDirectoriesLocked() {
        guard rootIsOursLocked() else { return }
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root.standardizedFileURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]) else { return }
        var dirs: [URL] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isDirectory == true, values?.isSymbolicLink != true, isInsideRoot(url) {
                dirs.append(url)
            }
        }
        for dir in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            if let contents = try? fm.contentsOfDirectory(atPath: dir.path), contents.isEmpty {
                try? fm.removeItem(at: dir)
            }
        }
    }
}

/// Live size for the settings UI: refreshed on appear, after every store /
/// clear / eviction, so the displayed capacity is never stale.
@MainActor
final class TTSAudioCacheStore: ObservableObject {
    static let shared = TTSAudioCacheStore()

    @Published private(set) var stats = TTSAudioCache.Stats()
    @Published private(set) var isRefreshing = false

    private init() {}

    nonisolated static func notifyChanged() {
        Task { @MainActor in TTSAudioCacheStore.shared.refresh() }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task.detached(priority: .utility) {
            let s = TTSAudioCache.shared.stats()
            await MainActor.run {
                TTSAudioCacheStore.shared.stats = s
                TTSAudioCacheStore.shared.isRefreshing = false
            }
        }
    }
}
