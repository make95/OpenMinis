#!/usr/bin/env swift
// [batch24] ChatStore.keywordSnippet crash (1.16-3 EXC_BREAKPOINT):
// indices from a lowercased copy were used on the original string;
// lowercasing changes scalar layout (İ, ligatures, combining marks,
// emoji), so distance(from:to:) trapped in String.index(after:).
// Compiles the REAL function extracted between its markers.
//
// Run: swift Batch24KeywordSnippetTests.swift
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool, _ detail: String = "") {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label) \(detail)")
    if !cond { failures += 1 }
}
let iosRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let src = (try? String(contentsOf: iosRoot.appendingPathComponent(
    "Agent/Chat/ChatStore+SessionQueries.swift"), encoding: .utf8)) ?? ""
guard let a = src.range(of: "// BEGIN keywordSnippet"),
      let b = src.range(of: "// END keywordSnippet", range: a.upperBound..<src.endIndex)
else {
    print("❌ keywordSnippet markers not found"); exit(1)
}
let fn = String(src[a.upperBound..<b.lowerBound])
check("no lowercased-copy indices", !fn.contains("lowercased()"))
check("case-insensitive search on original", fn.contains("options: .caseInsensitive"))

let harness = """
import Foundation
enum ChatStore {
\(fn)
    static func run(_ text: String, _ kws: [String], _ max: Int) -> String {
        keywordSnippet(from: text, keywords: kws, maxLength: max)
    }
}
var fails = 0
func CHECK(_ label: String, _ cond: Bool, _ detail: String = "") {
    print(cond ? "  ✅ \\(label)" : "  ❌ \\(label) \\(detail)")
    if !cond { fails += 1 }
}
// İ lowercases to two scalars (i + combining dot): the crash shape.
let dotted = String(repeating: "İstanbul ", count: 80) + "needle here"
let s1 = ChatStore.run(dotted, ["needle"], 60)
CHECK("İ-heavy text, keyword found, no trap", s1.contains("needle"), s1)
CHECK("snippet bounded", s1.count <= 62, "\\(s1.count)")
// ZWJ emoji + combining marks before the match.
let emoji = String(repeating: "👨‍👩‍👧‍👦cafe\\u{301} ", count: 60) + "Target word"
let s2 = ChatStore.run(emoji, ["target"], 50)
CHECK("ZWJ emoji + combining, case-insensitive hit", s2.contains("Target"), s2)
// Ligature + ß before the match.
let lig = String(repeating: "ﬀ Straße ", count: 60) + "ENDMARK"
let s3 = ChatStore.run(lig, ["endmark"], 40)
CHECK("ligature/ß text, hit at end", s3.contains("ENDMARK"), s3)
// Keyword at the very start / no match / empty inputs.
CHECK("hit at start", ChatStore.run("hello world", ["hello"], 5).hasPrefix("hello"))
CHECK("no match returns head", ChatStore.run("abcdef", ["zzz"], 3) == "abc")
CHECK("empty text", ChatStore.run("", ["x"], 10) == "")
CHECK("empty keyword ignored", ChatStore.run("abcdef", [""], 3) == "abc")
CHECK("zero maxLength", ChatStore.run("abcdef", ["b"], 0) == "")
print(fails == 0 ? "ALL PASS" : "\\(fails) FAILURES")
exit(fails == 0 ? 0 : 1)
"""
let dir = FileManager.default.temporaryDirectory
    .appendingPathComponent("batch24-snippet-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let file = dir.appendingPathComponent("main.swift")
try! harness.write(to: file, atomically: true, encoding: .utf8)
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
