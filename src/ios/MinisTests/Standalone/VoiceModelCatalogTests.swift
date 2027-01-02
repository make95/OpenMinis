// Tests for [batch18]: speech-model listing (OpenAI / ElevenLabs / MiMo /
// Alibaba online lists), Deepgram voice-models + balances, and the new
// per-instance settings fields. Compiles the REAL VoiceVendorCatalog.swift
// against small stubs; no network — parsers and settings only.
//
// Standalone: `swift VoiceModelCatalogTests.swift` from this directory.
import Foundation

var failures = 0
func check(_ label: String, _ ok: Bool) {
    print(ok ? "  ✅ \(label)" : "  ❌ \(label)")
    if !ok { failures += 1 }
}
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let catalog = (try? String(contentsOf: root.appendingPathComponent(
    "Providers/Voice/VoiceVendorCatalog.swift"), encoding: .utf8)) ?? ""
check("catalog source found", !catalog.isEmpty)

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
"""#

let main = #"""
import Foundation
var fails = 0
func CHECK(_ l: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "  ✅ \(l)" : "FAIL \(l)\n     \(detail())"); if !ok { fails += 1 }
}
func json(_ s: String) -> Data { Data(s.utf8) }

// OpenAI: speech models only; a relay with no tts marker keeps its list.
let oa = try! VoiceVendorCatalog.parseOpenAIModels(json(
    #"{"object":"list","data":[{"id":"gpt-5"},{"id":"tts-1"},{"id":"gpt-4o-mini-tts"},{"id":"whisper-1"}]}"#))
CHECK("OpenAI list filtered to speech models", oa.map(\.id) == ["tts-1", "gpt-4o-mini-tts"], "\(oa.map(\.id))")
let relay = try! VoiceVendorCatalog.parseOpenAIModels(json(
    #"{"data":[{"id":"kokoro"},{"id":"chat-1"}]}"#))
CHECK("relay list without tts marker returned whole", relay.map(\.id) == ["kokoro", "chat-1"])

// ElevenLabs: can_do_text_to_speech=false dropped, names kept.
let el = try! VoiceVendorCatalog.parseElevenModels(json(
    #"[{"model_id":"eleven_multilingual_v2","name":"Multilingual v2","can_do_text_to_speech":true},{"model_id":"eleven_voice_changer_v2","name":"Voice Changer","can_do_text_to_speech":false},{"model_id":"eleven_v3","name":"Eleven v3","can_do_text_to_speech":true}]"#))
CHECK("ElevenLabs list keeps TTS models with names",
      el.map(\.id) == ["eleven_multilingual_v2", "eleven_v3"] && el[0].title == "Multilingual v2")

// MiMo: TTS only.
let mimo = try! VoiceVendorCatalog.parseMimoModels(json(
    #"{"data":[{"id":"mimo-v2.5-pro"},{"id":"mimo-v2.5-tts"},{"id":"mimo-v2.5-asr"},{"id":"mimo-v2.5-tts-voiceclone"}]}"#))
CHECK("MiMo list filtered to TTS", mimo.map(\.id) == ["mimo-v2.5-tts", "mimo-v2.5-tts-voiceclone"])

// Alibaba native catalog: cosyvoice / qwen-tts kept, realtime + chat dropped.
let ali = try! VoiceVendorCatalog.parseAlibabaModels(json(
    #"{"output":{"total":4,"models":[{"model":"qwen3-max"},{"model":"cosyvoice-v3-flash"},{"model":"qwen3-tts-flash"},{"model":"qwen3-tts-flash-realtime"}]}}"#))
CHECK("Alibaba list keeps speech models", ali.items.map(\.id) == ["cosyvoice-v3-flash", "qwen3-tts-flash"],
      "\(ali.items.map(\.id))")
CHECK("Alibaba short page has no more pages", ali.hasMore == false)

// Deepgram voice-models + balances.
let dg = try! VoiceVendorCatalog.parseDeepgramVoices(json(
    #"{"stt":[{"canonical_name":"nova-3"}],"tts":[{"canonical_name":"aura-2-thalia-en","name":"Thalia","architecture":"aura-2","languages":["en"],"metadata":{"accent":"American","gender":"Female","use_cases":["Conversational AI"]}},{"canonical_name":"flux-haley-en","name":"Haley","architecture":"flux","languages":["en"]}]}"#))
CHECK("Deepgram TTS voice-models parsed",
      dg.map(\.id) == ["aura-2-thalia-en", "flux-haley-en"] && dg[0].title == "Thalia"
      && dg[0].description.contains("American"), "\(dg)")
CHECK("Deepgram project ids parsed",
      VoiceVendorCatalog.parseDeepgramProjectIds(json(#"{"projects":[{"project_id":"p1"}]}"#)) == ["p1"])
let bal = VoiceVendorCatalog.parseDeepgramBalances(json(
    #"{"balances":[{"amount":12.5,"units":"USD"},{"amount":2.5,"units":"USD"}]}"#))
CHECK("Deepgram balances parsed", bal.count == 2 && bal[0].amount == 12.5 && bal[0].units == "USD")

// Base URL derivation.
CHECK("models URL dedupes /v1",
      VoiceVendorCatalog.modelsURLString(fromBaseURL: "https://api.openai.com/v1", fallback: "x")
        == "https://api.openai.com/v1/models"
      && VoiceVendorCatalog.modelsURLString(fromBaseURL: "https://api.xiaomimimo.com", fallback: "x")
        == "https://api.xiaomimimo.com/v1/models")
CHECK("Deepgram base strips version",
      VoiceVendorCatalog.deepgramBase(fromBaseURL: "https://api.deepgram.com/v1") == "https://api.deepgram.com")
CHECK("Alibaba origin from compatible base",
      VoiceVendorCatalog.alibabaOrigin(fromBaseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1")
        == "https://dashscope.aliyuncs.com")

// Settings: new fields round-trip, clamp, and old blobs still decode.
var settings = VoiceVendorSettings()
settings.minimaxModel = "speech-2.6-turbo"
settings.doubaoModel = "seed-tts-1.0"
settings.doubaoEmotion = "happy"
settings.mimoModel = "mimo-v2.5-tts-voicedesign"
settings.fishModel = "s3-pro"
settings.xunfeiSpeed = 250
settings.deepgramExpressivity = 9
let roundTripped = try! JSONDecoder().decode(
    VoiceVendorSettings.self, from: JSONEncoder().encode(settings.normalized))
CHECK("new model settings round-trip",
      roundTripped.minimaxModel == "speech-2.6-turbo"
      && roundTripped.doubaoModel == "seed-tts-1.0"
      && roundTripped.mimoModel == "mimo-v2.5-tts-voicedesign"
      && roundTripped.fishModel == "s3-pro")
CHECK("new settings clamp to vendor ranges",
      roundTripped.xunfeiSpeed == 100 && roundTripped.deepgramExpressivity == 2)
let oldBlob = try! JSONDecoder().decode(VoiceVendorSettings.self, from: json(#"{"fishModel":"s1"}"#))
CHECK("old settings blob decodes with defaults",
      oldBlob.fishModel == "s1" && oldBlob.minimaxModel == "" && oldBlob.xunfeiSpeed == 50
      && oldBlob.elevenSpeakerBoost == true)
// [batch21-B] Fish s2.1-pro-free, manual/hidden model lists, FineVoice
// library base/language normalisation.
settings.manualModels = ["my-model", " my-model ", ""]
settings.hiddenModels = ["s1", "s1"]
let manualRoundTripped = try! JSONDecoder().decode(
    VoiceVendorSettings.self, from: JSONEncoder().encode(settings.normalized))
CHECK("manual/hidden models round-trip cleaned",
      manualRoundTripped.manualModels == ["my-model"]
      && manualRoundTripped.hiddenModels == ["s1"])
CHECK("FineVoice website base routes to the API host",
      VoiceVendorCatalog.fineVoiceBase(fromBaseURL: "https://finevoice.ai")
        == "https://apis.finevoice.ai"
      && VoiceVendorCatalog.fineVoiceBase(fromBaseURL: "https://apis.finevoice.ai/v1")
        == "https://apis.finevoice.ai")
CHECK("FineVoice bare language expands to a locale",
      VoiceVendorCatalog.fineVoiceLanguage("zh") == "zh-CN"
      && VoiceVendorCatalog.fineVoiceLanguage("en-US") == "en-US")
CHECK("fixed official model lists present",
      VoiceVendorSettings.fishModels.contains("s3-pro")
      && VoiceVendorSettings.fishModels.contains("s2.1-pro-free")
      && VoiceVendorSettings.minimaxModels.contains("speech-01-turbo")
      && VoiceVendorSettings.doubaoModels.contains("seed-icl-2.0")
      && !VoiceVendorCatalog.xunfeiVoices.isEmpty)

// [batch21-E, batch22-A] FineVoice TLS diagnosis: -1202 on any
// FineVoice host maps to the real-cause message (host + code kept,
// no proxy-setup blame); other hosts / non-TLS errors stay generic.
let tls = URLError(.serverCertificateUntrusted)
for host in ["aivoiceover.fineshare.net", "usage.fineshare.net"] {
    let msg = FineVoiceTLSDiagnostic.message(host: host, error: tls) ?? ""
    CHECK("TLS diagnosis for \(host) names the Sectigo R46 root",
          msg.contains(host) && msg.contains("-1202")
            && msg.contains("Sectigo") && msg.contains("R46")
            && !msg.contains("Quantumult"), msg)
}
let finevoiceMsg = FineVoiceTLSDiagnostic.message(host: "apis.finevoice.ai",
                                                  error: tls) ?? ""
CHECK("TLS diagnosis for apis.finevoice.ai names the cross-signed chain",
      finevoiceMsg.contains("apis.finevoice.ai")
        && finevoiceMsg.contains("-1202")
        && finevoiceMsg.contains("cross-signed")
        && !finevoiceMsg.contains("Quantumult"), finevoiceMsg)
// [batch22-A] The R46 anchor only ever applies to fineshare.net hosts.
CHECK("FineShare trust anchor host gate",
      FineShareTrustDelegate.isFineShareHost("aivoiceover.fineshare.net")
        && FineShareTrustDelegate.isFineShareHost("usage.fineshare.net")
        && FineShareTrustDelegate.isFineShareHost("fineshare.net")
        && !FineShareTrustDelegate.isFineShareHost("apis.finevoice.ai")
        && !FineShareTrustDelegate.isFineShareHost("evilfineshare.net")
        && !FineShareTrustDelegate.isFineShareHost("fineshare.net.evil.com")
        && !FineShareTrustDelegate.isFineShareHost(nil))
CHECK("TLS diagnosis nil for other hosts",
      FineVoiceTLSDiagnostic.message(host: "api.openai.com", error: tls) == nil
        && FineVoiceTLSDiagnostic.message(host: "evilfineshare.net", error: tls) == nil)
CHECK("TLS diagnosis nil for non-TLS errors",
      FineVoiceTLSDiagnostic.message(host: "aivoiceover.fineshare.net",
                                     error: URLError(.timedOut)) == nil)
let failing = NSError(domain: NSURLErrorDomain, code: -1203, userInfo: [
    NSURLErrorFailingURLStringErrorKey: "https://usage.fineshare.net/api/getmyusage"])
CHECK("TLS diagnosis resolves host from the failing URL",
      (FineVoiceTLSDiagnostic.message(host: nil, error: failing) ?? "")
        .contains("usage.fineshare.net"))
// [batch21-F] Fish free model is the default and sorts first.
CHECK("Fish default model is s2.1-pro-free, free models first",
      VoiceVendorSettings().fishModel == "s2.1-pro-free"
      && VoiceVendorSettings.fishModels.first == "s2.1-pro-free"
      && VoiceVendorSettings.fishModels.prefix(2).allSatisfy { $0.hasSuffix("-free") })

// [batch21-F] FineVoice error envelopes: success shapes never fail,
// failure shapes always name the vendor's message (never unknown).
func envelope(_ s: String) -> String? {
    VoiceVendorCatalog.errorEnvelopeMessage(in: json(s))
}
CHECK("error envelope success shapes pass",
      envelope(#"{"error":{"code":"0000","message":"success"},"data":[]}"#) == nil
      && envelope(#"{"error":{"code":0},"data":[]}"#) == nil
      && envelope(#"{"error":null,"data":[]}"#) == nil
      && envelope(#"{"error":{},"data":[]}"#) == nil
      && envelope(#"{"error":false,"data":[]}"#) == nil
      && envelope(#"{"error":{"message":"success"},"data":[]}"#) == nil
      && envelope(#"{"success":true,"error":{"code":"x"},"data":[]}"#) == nil)
// [batch22-A] The official FineVoice library's success envelope: code
// and message both null / empty / missing is no error at all.
CHECK("error envelope empty code+message is success",
      envelope(#"{"error":{"code":null,"message":null},"data":{"list":[]}}"#) == nil
      && envelope(#"{"error":{"code":"","message":""},"data":{}}"#) == nil
      && envelope(#"{"error":{"code":null},"data":{}}"#) == nil
      && envelope(#"{"error":{"message":null},"data":{}}"#) == nil
      && envelope(#"{"error":{"code":"  ","message":null},"data":{}}"#) == nil
      && envelope(#"{"error":{"errorCode":null,"errorMessage":""},"data":{}}"#) == nil)
CHECK("error envelope failure shapes carry the vendor message",
      envelope(#"{"error":{"code":"4001","message":"voice not found"}}"#) == "4001: voice not found"
      && envelope(#"{"error":{"errorCode":"E1","errorMessage":"bad voice"}}"#) == "E1: bad voice"
      && envelope(#"{"error":{"description":"quota exceeded"}}"#) == "quota exceeded"
      && envelope(#"{"error":"plain failure"}"#) == "plain failure"
      && envelope(#"{"error":{"weird":1}}"#)?.contains("weird") == true
      && envelope(#"{"error":{"weird":1}}"#)?.contains("unknown") != true)

// [batch22-A] Shared language filter / app-language-first scheme.
CHECK("language code matching",
      VoiceVendorCatalog.languageMatches("zh-CN", code: "zh")
        && VoiceVendorCatalog.languageMatches("zh", code: "zh-CN")
        && VoiceVendorCatalog.languageMatches("en, zh-CN", code: "zh")
        && VoiceVendorCatalog.languageMatches("zh/en", code: "en-US")
        && VoiceVendorCatalog.languageMatches("中文", code: "zh")
        && VoiceVendorCatalog.languageMatches("multi", code: "ja")
        && !VoiceVendorCatalog.languageMatches("en-US", code: "zh")
        && !VoiceVendorCatalog.languageMatches("", code: "zh"))
let langItems = ["en", "zh-CN", "ja, zh", "fr"].map {
    VoiceCatalogItem(id: $0, title: $0, description: "", language: $0,
                     sampleURL: nil)
}
CHECK("app-language voices sort first, stable",
      VoiceVendorCatalog.appLanguageFirst(langItems, appLanguage: "zh")
        .map(\.id) == ["zh-CN", "ja, zh", "en", "fr"])

print(fails == 0 ? "ALL PASS" : "\(fails) FAILURES")
exit(fails == 0 ? 0 : 1)
"""#

// Compile stubs + real catalog + main in one module.
let dir = FileManager.default.temporaryDirectory
    .appendingPathComponent("voice-model-catalog-tests-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let combined = stubs + "\n" + catalog + "\n" + main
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
