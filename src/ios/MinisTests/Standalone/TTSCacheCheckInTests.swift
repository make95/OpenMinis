#!/usr/bin/env swift
// [batch19] TTS audio cache + voice check-in scheduling.
//
//   [1] TTSAudioCache compiled whole against a temp root: key sensitivity
//       (interface/model/voice/parameters/text), short-sentence policy,
//       folder sanitization, store/lookup, corrupt-entry rejection,
//       marker-guarded clear (a foreign directory is never emptied),
//       symlink safety, LRU eviction past the limit.
//   [2] VoiceCheckInLogic block: first-open, scheduled catch-up, the one
//       cold-start retry, unsupported/disabled/done all stay silent.
//   [3] Source guards: the player consults the cache per candidate and
//       stores whole units; no vendor is registered as having a real
//       check-in API; the notice is the top 2-second capsule.
//
// Run: swift TTSCacheCheckInTests.swift   (needs swiftc)
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool) {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label)")
    if !cond { failures += 1 }
}
let iosRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func source(_ rel: String) -> String {
    (try? String(contentsOf: iosRoot.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}
func between(_ s: String, _ a: String, _ b: String) -> String? {
    guard let r0 = s.range(of: a), let r1 = s.range(of: b, range: r0.upperBound..<s.endIndex) else { return nil }
    return String(s[r0.upperBound..<r1.lowerBound])
}
func run(_ exe: String, _ args: [String]) -> (Int32, String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return (p.terminationStatus, String(decoding: d, as: UTF8.self))
}

let cacheSource = source("Providers/Voice/TTSAudioCache.swift")
let checkInSource = source("Views/Providers/VoiceCheckInView.swift")
let player = source("Providers/Voice/VoiceOutputPlayer.swift")
let toast = source("Shared/Platform/MinisToast.swift")
let strings = source("Localizable.xcstrings")
guard let logic = between(checkInSource, "// BEGIN VoiceCheckInLogic", "// END VoiceCheckInLogic") else {
    print("❌ VoiceCheckInLogic block not found"); exit(1)
}

// The cache file as-is, except the UI-store notification (the harness has
// no settings UI to refresh, and must not touch the real cache directory).
let cacheCode = cacheSource.replacingOccurrences(
    of: "TTSAudioCacheStore.notifyChanged()", with: "()")

let harness = """
import Foundation
import CryptoKit
import Combine
\(cacheCode)
\(logic)

func out(_ k: String, _ v: Any) { print("R \\(k)=\\(v)") }
let fm = FileManager.default
let base = fm.temporaryDirectory.appendingPathComponent("ttscache-test-\\(UUID().uuidString)")
let root = base.appendingPathComponent("MinisTTSCache").appendingPathComponent("v1")
defer { try? fm.removeItem(at: base) }

func material(text: String = "好的，没问题。", model: String = "s2-pro",
              voice: String = "voice-1", params: String = "p1",
              instance: String = "inst-1") -> TTSAudioCacheKeyMaterial {
    TTSAudioCacheKeyMaterial(instanceId: instance, interfaceName: "Fish Audio",
        endpoint: "https://api.fish.audio", credentialFingerprint: "cred",
        model: model, voice: voice, parametersFingerprint: params,
        responseFormat: "mp3", text: text)
}
let mp3 = Data([0x49, 0x44, 0x33, 0x03]) + Data(repeating: 0x11, count: 2000)

let cache = TTSAudioCache(root: root)
cache.isEnabledProvider = { true }
cache.autoCleanProvider = { true }
cache.limitBytesProvider = { 100_000 }

out("missFirst", cache.lookup(material()) == nil)
cache.store(mp3, for: material())
out("hitSame", cache.lookup(material()) == mp3)
out("missDifferentText", cache.lookup(material(text: "好的，没问题！")) == nil)
out("missDifferentVoice", cache.lookup(material(voice: "voice-2")) == nil)
out("missDifferentModel", cache.lookup(material(model: "s1")) == nil)
out("missDifferentParams", cache.lookup(material(params: "p2")) == nil)
out("missDifferentInstance", cache.lookup(material(instance: "inst-2")) == nil)
out("pathShape", cache.fileURL(for: material()).path.contains("/MinisTTSCache/v1/Fish_Audio-")
    && cache.fileURL(for: material()).path.contains("/s2-pro/voice-1/")
    && cache.fileURL(for: material()).pathExtension == "audio")
out("stats", cache.stats().fileCount == 1 && cache.stats().totalBytes == Int64(mp3.count))

// Short-sentence policy: 120 chars cached, 121 not stored nor read.
let atLimit = String(repeating: "好", count: TTSAudioCache.maxCachedChars)
let overLimit = String(repeating: "好", count: TTSAudioCache.maxCachedChars + 1)
cache.store(mp3, for: material(text: atLimit))
cache.store(mp3, for: material(text: overLimit))
out("shortPolicy", cache.lookup(material(text: atLimit)) != nil
    && cache.lookup(material(text: overLimit)) == nil)

// Folder sanitization cannot escape the root.
out("folderEscape", TTSAudioCache.folderComponent("../../etc") != ".."
    && !TTSAudioCache.folderComponent("a/b").contains("/")
    && TTSAudioCache.folderComponent("..") == "default"
    && TTSAudioCache.folderComponent("") == "default")

// Corrupt entry: rejected, deleted, reported as a miss.
let corruptURL = cache.fileURL(for: material(text: "损坏的条目"))
try? fm.createDirectory(at: corruptURL.deletingLastPathComponent(),
                        withIntermediateDirectories: true)
try? Data("not audio at all".utf8).write(to: corruptURL)
out("corruptRejected", cache.lookup(material(text: "损坏的条目")) == nil
    && !fm.fileExists(atPath: corruptURL.path))

// LRU eviction: three ~2 KB files, limit 5 KB -> oldest goes first.
let lruRoot = base.appendingPathComponent("lru/MinisTTSCache/v1")
let lru = TTSAudioCache(root: lruRoot)
lru.isEnabledProvider = { true }
lru.autoCleanProvider = { true }
lru.limitBytesProvider = { 5_000 }
lru.store(mp3, for: material(text: "第一句"))
Thread.sleep(forTimeInterval: 0.05)
lru.store(mp3, for: material(text: "第二句"))
Thread.sleep(forTimeInterval: 0.05)
// Touch the first so the second becomes least-recently-used.
_ = lru.lookup(material(text: "第一句"))
Thread.sleep(forTimeInterval: 0.05)
lru.store(mp3, for: material(text: "第三句"))
out("lruEvictsOldest", lru.lookup(material(text: "第二句")) == nil
    && lru.lookup(material(text: "第一句")) != nil
    && lru.lookup(material(text: "第三句")) != nil)

// Clear: only inside the marked root; marker and root survive.
let outside = base.appendingPathComponent("keep-me.txt")
try? Data("precious".utf8).write(to: outside)
let linkInside = root.appendingPathComponent("evil-link")
try? fm.createSymbolicLink(at: linkInside, withDestinationURL: outside)
let removed = cache.clearAll()
out("clearGuarded", removed != nil && cache.stats().fileCount == 0
    && fm.fileExists(atPath: outside.path)
    && fm.fileExists(atPath: root.appendingPathComponent(TTSAudioCache.markerName).path))

// A foreign directory at the root path (no marker) is never emptied.
let foreignRoot = base.appendingPathComponent("foreign/MinisTTSCache/v1")
try? fm.createDirectory(at: foreignRoot, withIntermediateDirectories: true)
let foreignFile = foreignRoot.appendingPathComponent("not-ours.txt")
try? Data("x".utf8).write(to: foreignFile)
let foreign = TTSAudioCache(root: foreignRoot)
foreign.isEnabledProvider = { true }
out("foreignRefused", foreign.clearAll() == nil && fm.fileExists(atPath: foreignFile.path))

// Check-in scheduling [batch21-C state machine: max 2 auto attempts/day].
typealias L = VoiceCheckInLogic
func st(_ mutate: (inout L.State) -> Void) -> L.State {
    var s = L.State(); s.enabled = true; mutate(&s); return s
}
out("ciFirstOpenCold", L.action(support: .api, state: st { _ in },
    nowMinutes: 480, trigger: .coldStart) == .attempt)
out("ciFirstOpenForeground", L.action(support: .api, state: st { _ in },
    nowMinutes: 480, trigger: .foreground) == .none)
out("ciScheduledBefore", L.action(support: .api,
    state: st { $0.mode = .scheduled; $0.scheduledMinutes = 540 },
    nowMinutes: 480, trigger: .coldStart) == .none)
out("ciScheduledCatchUp", L.action(support: .api,
    state: st { $0.mode = .scheduled; $0.scheduledMinutes = 540 },
    nowMinutes: 600, trigger: .coldStart) == .attempt)
out("ciScheduledForegroundFirstAttempt", L.action(support: .api,
    state: st { $0.mode = .scheduled; $0.scheduledMinutes = 540 },
    nowMinutes: 600, trigger: .foreground) == .attempt)
out("ciScheduledTimer", L.action(support: .api,
    state: st { $0.mode = .scheduled; $0.scheduledMinutes = 540 },
    nowMinutes: 540, trigger: .timer) == .attempt)
// One retry, cold start only, after a failure with no manual try.
out("ciRetryOnce", L.action(support: .api,
    state: st { $0.attemptsToday = 1; $0.failedToday = true },
    nowMinutes: 600, trigger: .coldStart) == .retry
    && L.action(support: .api,
        state: st { $0.attemptsToday = 2; $0.failedToday = true },
        nowMinutes: 700, trigger: .coldStart) == .none)
out("ciNoRetryOnForeground", L.action(support: .api,
    state: st { $0.attemptsToday = 1; $0.failedToday = true },
    nowMinutes: 600, trigger: .foreground) == .none
    && L.action(support: .api,
        state: st { $0.attemptsToday = 1; $0.failedToday = true },
        nowMinutes: 600, trigger: .timer) == .none)
out("ciNoRetryAfterManual", L.action(support: .api,
    state: st { $0.attemptsToday = 1; $0.failedToday = true
                $0.manualAttemptedToday = true },
    nowMinutes: 600, trigger: .coldStart) == .none)
out("ciDoneSilent", L.action(support: .api,
    state: st { $0.attemptsToday = 1; $0.doneToday = true; $0.failedToday = true },
    nowMinutes: 600, trigger: .coldStart) == .none)
out("ciUnsupportedSilent", L.action(support: .unsupported, state: st { _ in },
    nowMinutes: 600, trigger: .coldStart) == .none)
out("ciDisabledSilent", L.action(support: .api,
    state: st { $0.enabled = false },
    nowMinutes: 600, trigger: .coldStart) == .none)
"""

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ttscachecheckin_\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
let mainFile = tmp.appendingPathComponent("main.swift")
try? harness.write(to: mainFile, atomically: true, encoding: .utf8)
let exe = tmp.appendingPathComponent("t").path
let (cs, cout) = run("/usr/bin/xcrun", ["swiftc", "-swift-version", "5", mainFile.path, "-o", exe])
guard cs == 0 else { print("❌ compile failed\n\(cout)"); exit(1) }
let (_, rout) = run(exe, [])
var r: [String: String] = [:]
for line in rout.split(separator: "\n") where line.hasPrefix("R ") {
    let kv = line.dropFirst(2).split(separator: "=", maxSplits: 1)
    if kv.count == 2 { r[String(kv[0])] = String(kv[1]) }
}

print("1. Cache key + reuse")
for k in ["missFirst", "hitSame", "missDifferentText", "missDifferentVoice",
          "missDifferentModel", "missDifferentParams", "missDifferentInstance",
          "pathShape", "stats", "shortPolicy", "folderEscape", "corruptRejected"] {
    check(k, r[k] == "true")
}
print("2. Eviction + deletion safety")
for k in ["lruEvictsOldest", "clearGuarded", "foreignRefused"] {
    check(k, r[k] == "true")
}
print("3. Check-in scheduling")
for k in ["ciFirstOpenCold", "ciFirstOpenForeground", "ciScheduledBefore",
          "ciScheduledCatchUp", "ciScheduledForegroundFirstAttempt",
          "ciScheduledTimer", "ciRetryOnce", "ciNoRetryOnForeground",
          "ciNoRetryAfterManual", "ciDoneSilent", "ciUnsupportedSilent",
          "ciDisabledSilent"] {
    check(k, r[k] == "true")
}
print("4. Source guards")
check("player consults cache per candidate before synthesizing",
      player.contains("TTSAudioCache.shared.lookup(material)"))
check("player stores the whole unit after synthesis",
      player.contains("TTSAudioCache.shared.store(data, for: material)"))
check("only FineVoice registered as having a real check-in API",
      checkInSource.contains("case .fineVoice: return FineVoiceCheckInProvider()")
      && checkInSource.contains("default: return nil"))
check("attempt budget persisted before the request",
      checkInSource.contains("e.attemptCount = attempts + 1"))
check("page entry never alerts for the account query",
      !checkInSource.contains(".alert(AppLocalized(\"Error\""))
check("manual button opens the official page, labelled as such",
      checkInSource.contains("Open Official Check-in / Rewards Page"))
check("top notice defaults to 2 seconds",
      toast.contains("static func showTop(_ message: String, duration: TimeInterval = 2,"))
check("zh-Hans present for the new pages",
      strings.contains("语音缓存") && strings.contains("自动签到"))

print(failures == 0 ? "\n✅ ALL PASSED" : "\n❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
