#!/usr/bin/env swift
// [batch23-B] Sent-media grid + FineVoice library readability.
//
// 5. Sent images/videos stacked vertically on iOS 15 (the FlowLayout
//    branch needs iOS 16): now one chunked grid on every version, at
//    most four tiles per row, a lone image/video large (168pt) instead
//    of a quarter-row thumbnail. The grid height is pure geometry in
//    (count, singleIsMedia, width) shared with the height estimators,
//    so cell height and rendered height agree at every row count.
// 6. FineVoice names are English slugs and the documented pagevoices
//    API has no display-locale parameter (`language` filters by the
//    voice's language). No Chinese name is invented: a localised
//    name/description field is preferred when a row carries one
//    (Chinese description first for a Chinese app), and description /
//    category / gender / age / style / tags surface as the subtitle,
//    which search also covers (server keyword = names only, so an
//    empty reply falls back to local filtering over displayed fields).
//
// Compiles the REAL UserAttachmentTileMetrics (extracted) and the REAL
// VoiceVendorCatalog.swift against small stubs; source guards for the
// SwiftUI wiring. No network.
//
// Run: swift Batch23BMediaGridFineVoiceTests.swift   (needs swiftc)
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
func slice(_ s: String, from: String, to: String) -> String {
    guard let a = s.range(of: from), let b = s.range(of: to, range: a.upperBound..<s.endIndex)
    else { return "" }
    return String(s[a.lowerBound..<b.lowerBound])
}

let bar = source("Views/Chat/ChatInputBar.swift")
let catalog = source("Providers/Voice/VoiceVendorCatalog.swift")
let sections = source("Views/Providers/VoiceServiceVendorSections.swift")
let estimation = source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+HeightEstimation.swift")
let measurement = source("Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+HeightMeasurement.swift")

print("[1] Media grid wiring (source guards)")
let userList = slice(bar, from: "struct UserAttachmentList: View {",
                     to: "/// Build a `[GalleryItem]`")
let queued = slice(bar, from: "struct QueuedAttachmentPreview: View {",
                   to: "/// Async image tile for local cache URLs")
check("sent attachments render through the chunked grid, no FlowLayout/VStack fallback",
      userList.contains("AttachmentTileGrid(")
      && !userList.contains("FlowLayout(")
      && !userList.contains("userAttachmentTiles"))
check("queued attachments use the same grid (no shape change on drain)",
      queued.contains("AttachmentTileGrid(") && !queued.contains("FlowLayout("))
check("grid caps at four per row and chunks rows deterministically",
      bar.contains("static let maxColumns = 4")
      && bar.contains("min(maxColumns, max(1, Int((availableWidth + gap) / (tile + gap))))")
      && bar.contains("stride(from: 0, to: items.count, by: perRow)"))
check("tap-to-view preserved (gallery for images, openURL for video/file)",
      userList.contains("openGallery(startingAt: meta)")
      && bar.contains("AsyncVideoTile(meta: meta, tileSize: tileSize)"))
check("estimators measure through the shared kind-aware metrics",
      estimation.contains("UserAttachmentTileMetrics.blockHeight(\n                        attachments: msg.attachments,")
      && measurement.contains("UserAttachmentTileMetrics.blockHeight(\n                attachments: message.attachments,"))
check("height cache keys carry the lone-media flag",
      estimation.contains("singleMedia ? \"m\" : \"\"")
      && measurement.contains("singleMedia ? \"m\" : \"\""))

print("[2] FineVoice wiring (source guards)")
let fineVoices = slice(catalog, from: "static func fineVoices(",
                       to: "/// `POST {base}/v1/voice/train`")
check("no invented locale/display-language query parameter",
      !fineVoices.contains("(\"locale\"") && !fineVoices.contains("(\"lang\"")
      && fineVoices.contains("(\"language\", fineVoiceLanguage(language))"))
check("local-search fallback over displayed fields is wired",
      sections.contains("fineVoiceLocalSearch")
      && sections.contains("vendor == .fineVoice && fineVoiceLocalSearch")
      && sections.contains("localizedLanguageName("))

// MARK: - Compile the real metrics + catalog and exercise them

let metrics = slice(bar, from: "enum UserAttachmentTileMetrics {",
                    to: "/// [batch23-B] The sent-attachment grid")
check("metrics extracted for compilation", metrics.contains("static func blockHeight"))

let stubs = #"""
import Foundation
func AppLocalized(_ key: String.LocalizationValue, comment: StaticString? = nil) -> String { String(localized: key) }
enum NetworkSessionFactory {
    static func session(_ n: String, tag: String, delegate: URLSessionDelegate? = nil,
                        make: () -> URLSessionConfiguration) -> URLSession {
        URLSession(configuration: make(), delegate: delegate, delegateQueue: nil)
    }
    static func tag(forProvider: String) -> String { "" }
    static var ambientTag: String { "" }
}
struct AttachmentMeta {
    var isImage: Bool
    var isVideo: Bool
}
struct InputAttachment {
    enum Kind { case image, video, document }
    var kind: Kind
}
"""#

let main = #"""
import Foundation
var fails = 0
func CHECK(_ l: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "  ✅ \(l)" : "FAIL \(l)\n     \(detail())"); if !ok { fails += 1 }
}
func json(_ s: String) -> Data { Data(s.utf8) }

// Grid geometry: avail 298 = 390pt phone - 32 padding - 60 spacer.
typealias M = UserAttachmentTileMetrics
CHECK("no attachments, no height", M.blockHeight(count: 0, availableWidth: 298) == 0)
CHECK("lone image/video is the large tile (168 + spacing)",
      M.blockHeight(count: 1, singleIsMedia: true, availableWidth: 298) == 174)
CHECK("lone file keeps the regular tile",
      M.blockHeight(count: 1, singleIsMedia: false, availableWidth: 298) == 70)
CHECK("2-4 in one row",
      [2, 3, 4].allSatisfy { M.blockHeight(count: $0, availableWidth: 298) == 70 })
CHECK("5-8 wrap to two rows, 9 to three",
      M.blockHeight(count: 5, availableWidth: 298) == 140
      && M.blockHeight(count: 8, availableWidth: 298) == 140
      && M.blockHeight(count: 9, availableWidth: 298) == 210)
CHECK("four-per-row cap holds on a wide (iPad) column",
      M.tilesPerRow(availableWidth: 808) == 4
      && M.blockHeight(count: 5, availableWidth: 808) == 140)
CHECK("narrow column fits three per row instead of overflowing",
      M.tilesPerRow(availableWidth: 228) == 3
      && M.blockHeight(count: 4, availableWidth: 228) == 140)
CHECK("lone media shrinks only below the column width",
      M.blockHeight(count: 1, singleIsMedia: true, availableWidth: 100) == 106)
CHECK("kind-aware overload mirrors renderer precedence",
      M.blockHeight(attachments: [AttachmentMeta(isImage: true, isVideo: false)],
                    inputAttachments: [], availableWidth: 298) == 174
      && M.blockHeight(attachments: [],
                       inputAttachments: [InputAttachment(kind: .document)],
                       availableWidth: 298) == 70
      && M.isSingleMedia(attachments: [],
                         inputAttachments: [InputAttachment(kind: .video)]))

// FineVoice parsing: English slug name, readable subtitle fields.
let fine = try! VoiceVendorCatalog.parseFineVoiceVoices(json(
    #"{"data":{"list":[{"vid":"annie2","name":"Annie2","description":"Warm female narrator","desc":"温暖的女声旁白","primary_category":"narrative-and-story","gender":"female","age":"middle-aged","style":"calm","tags":["warm","voice-actor"],"language":"zh-CN"}]}}"#),
    appLanguage: "zh")
CHECK("one voice parsed, id is the vid", fine.count == 1 && fine[0].id == "annie2")
// [batch24] No official Chinese name exists, so the title is a
// readable distillation of the row's own fields and the vendor name
// is kept as originalTitle — never presented as an official name.
CHECK("derived Chinese title, vendor name kept small",
      fine[0].title == "温柔中年女声" && fine[0].originalTitle == "Annie2",
      "\(fine[0].title) / \(fine[0].originalTitle)")
CHECK("Chinese description preferred for a Chinese app",
      fine[0].description.hasPrefix("温暖的女声旁白"), fine[0].description)
CHECK("category/gender/age/style/tags in the subtitle",
      fine[0].description.contains("Narrative and Story")
      && fine[0].description.contains("Female")
      && fine[0].description.contains("Middle Aged")
      && fine[0].description.contains("Calm")
      && fine[0].description.contains("Voice Actor"), fine[0].description)

let fineEN = try! VoiceVendorCatalog.parseFineVoiceVoices(json(
    #"[{"name":"Annie2","description":"Warm female narrator","desc":"温暖的女声旁白","gender":"female","language":"en-US"}]"#),
    appLanguage: "en")
CHECK("English app keeps the English description first",
      fineEN[0].description.hasPrefix("Warm female narrator"), fineEN[0].description)

let fineLocal = try! VoiceVendorCatalog.parseFineVoiceVoices(json(
    #"[{"vid":"annie2","name":"Annie2","name_zh":"小安","description_zh":"温暖旁白","description":"Warm narration","language":"zh-CN"}]"#),
    appLanguage: "zh")
CHECK("localised name/description preferred when the row carries them",
      fineLocal[0].title == "小安"
      && fineLocal[0].description.contains("温暖旁白")
      && fineLocal[0].description.contains("Annie2"), "\(fineLocal)")

// [batch24] Subtitle search: Chinese terms match English fields and
// vice versa; multi-term queries require every term.
CHECK("search 女 matches Female field",
      VoiceVendorCatalog.catalogItemMatches(fine[0], query: "女", appLanguage: "zh"))
CHECK("search 温柔 matches Warm tag/description",
      VoiceVendorCatalog.catalogItemMatches(fine[0], query: "温柔", appLanguage: "zh"))
CHECK("search 温柔 女声 matches both terms",
      VoiceVendorCatalog.catalogItemMatches(fine[0], query: "温柔 女声", appLanguage: "zh"))
CHECK("search 男 does not match a female voice",
      !VoiceVendorCatalog.catalogItemMatches(fine[0], query: "男", appLanguage: "zh"))
CHECK("search original slug still matches",
      VoiceVendorCatalog.catalogItemMatches(fine[0], query: "annie2", appLanguage: "zh"))

CHECK("language code shown as a name in the app language",
      VoiceVendorCatalog.localizedLanguageName("zh-CN", appLanguage: "zh").contains("中文")
      && VoiceVendorCatalog.localizedLanguageName("en-US", appLanguage: "en").contains("English")
      && VoiceVendorCatalog.localizedLanguageName("English", appLanguage: "zh") == "English")

print(fails == 0 ? "ALL PASS" : "\(fails) FAILURES")
exit(fails == 0 ? 0 : 1)
"""#

let dir = FileManager.default.temporaryDirectory
    .appendingPathComponent("batch23b-tests-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let combined = stubs + "\n" + metrics + "\n" + catalog + "\n" + main
let file = dir.appendingPathComponent("main.swift")
try! combined.write(to: file, atomically: true, encoding: .utf8)
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
process.arguments = ["swift", file.path]
let pipe = Pipe()
process.standardOutput = pipe
process.standardError = pipe
try! process.run()
let data = pipe.fileHandleForReading.readDataToEndOfFile()
process.waitUntilExit()
print(String(decoding: data, as: UTF8.self))
check("harness exits clean", process.terminationStatus == 0)
print(failures == 0 ? "ALL PASS" : "\(failures) FAILURES")
exit(failures == 0 ? 0 : 1)
