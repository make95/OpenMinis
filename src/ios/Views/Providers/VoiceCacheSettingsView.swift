import SwiftUI

// MARK: - Voice (TTS) cache settings  [batch19-A]
//
// Live size, one-tap clear, automatic cleanup switch + size limit for
// TTSAudioCache. The cache itself (directory layout, key, reuse policy,
// deletion safety) lives in Providers/Voice/TTSAudioCache.swift; this page
// only displays and controls it.

/// Row for the Voice Services section: title + live cache size.
struct VoiceCacheSettingsLinkRow: View {
    @ObservedObject private var cacheStore = TTSAudioCacheStore.shared

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.fill")
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(AppLocalized("Voice Cache", comment: "Voice cache settings row"))
                .foregroundStyle(Color(UIColor.label))
            Spacer()
            Text(VoiceCacheSettingsView.formatBytes(cacheStore.stats.totalBytes))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .onAppear { cacheStore.refresh() }
    }
}

struct VoiceCacheSettingsView: View {
    @ObservedObject private var cacheStore = TTSAudioCacheStore.shared
    @State private var cacheEnabled = TTSAudioCachePreferences.isEnabled
    @State private var autoClean = TTSAudioCachePreferences.autoCleanEnabled
    @State private var limitMB = TTSAudioCachePreferences.limitMB
    @State private var showClearConfirm = false
    @State private var clearResult: String?

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        List {
            Section {
                Toggle(isOn: $cacheEnabled) {
                    Text(AppLocalized("Cache Synthesized Speech",
                                      comment: "Voice cache enable toggle"))
                }
                .onChange(of: cacheEnabled) { TTSAudioCachePreferences.isEnabled = $0 }

                MinisLabeledContent {
                    HStack(spacing: 8) {
                        if cacheStore.isRefreshing {
                            ProgressView().controlSize(.small)
                        }
                        Text(Self.formatBytes(cacheStore.stats.totalBytes))
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label(AppLocalized("Cache Size", comment: "Voice cache size row"),
                          systemImage: "externaldrive")
                }

                MinisLabeledContent {
                    Text("\(cacheStore.stats.fileCount)")
                        .foregroundStyle(.secondary)
                } label: {
                    Label(AppLocalized("Cached Sentences", comment: "Voice cache file count row"),
                          systemImage: "waveform")
                }

                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label(AppLocalized("Clear Voice Cache", comment: "Voice cache clear button"),
                          systemImage: "trash")
                }
                .disabled(cacheStore.stats.fileCount == 0)
            } header: {
                Text(AppLocalized("Voice Cache", comment: "Voice cache section header"))
            } footer: {
                Text(AppLocalized("When the same interface, model, voice and parameters synthesize the same complete short sentence (up to \(TTSAudioCache.maxCachedChars) characters) again, the cached audio plays directly with no new request. Longer text is always synthesized fresh. Playback speed and volume are applied while playing, so they never invalidate the cache.",
                                  comment: "Voice cache policy footer"))
            }

            Section {
                Toggle(isOn: $autoClean) {
                    Text(AppLocalized("Clean Up Automatically",
                                      comment: "Voice cache auto-clean toggle"))
                }
                .onChange(of: autoClean) { enabled in
                    TTSAudioCachePreferences.autoCleanEnabled = enabled
                    if enabled {
                        Task.detached(priority: .utility) {
                            TTSAudioCache.shared.enforceLimit()
                            await MainActor.run { TTSAudioCacheStore.shared.refresh() }
                        }
                    }
                }

                Picker(selection: $limitMB) {
                    ForEach(TTSAudioCachePreferences.limitChoicesMB, id: \.self) { mb in
                        Text(mb >= 1024 ? "1 GB" : "\(mb) MB").tag(mb)
                    }
                } label: {
                    Text(AppLocalized("Size Limit", comment: "Voice cache limit picker label"))
                }
                .disabled(!autoClean)
                .onChange(of: limitMB) { mb in
                    TTSAudioCachePreferences.limitMB = mb
                    Task.detached(priority: .utility) {
                        TTSAudioCache.shared.enforceLimit()
                        await MainActor.run { TTSAudioCacheStore.shared.refresh() }
                    }
                }
            } header: {
                Text(AppLocalized("Automatic Cleanup", comment: "Voice cache auto-clean header"))
            } footer: {
                Text(AppLocalized("When the cache grows past the limit, the least recently played sentences are deleted first. Cleanup only ever deletes inside the dedicated voice-cache folder.",
                                  comment: "Voice cache auto-clean footer"))
            }
        }
        .navigationTitle(AppLocalized("Voice Cache", comment: "Voice cache page title"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { cacheStore.refresh() }
        .alert(AppLocalized("Clear Voice Cache", comment: "Voice cache clear confirm title"),
               isPresented: $showClearConfirm) {
            Button(AppLocalized("Clear", comment: "Voice cache clear confirm button"),
                   role: .destructive) {
                Task.detached(priority: .utility) {
                    let removed = TTSAudioCache.shared.clearAll()
                    await MainActor.run {
                        TTSAudioCacheStore.shared.refresh()
                        clearResult = removed == nil
                            ? AppLocalized("The cache folder could not be verified, so nothing was deleted.",
                                           comment: "Voice cache clear refused message")
                            : AppLocalized("Voice cache cleared.",
                                           comment: "Voice cache cleared message")
                    }
                }
            }
            Button(AppLocalized("Cancel", comment: "Voice cache clear cancel button"),
                   role: .cancel) {}
        } message: {
            Text(AppLocalized("Delete all \(cacheStore.stats.fileCount) cached sentences (\(Self.formatBytes(cacheStore.stats.totalBytes)))? Only the dedicated voice-cache folder is emptied; nothing else is touched. Sentences will be synthesized again next time.",
                              comment: "Voice cache clear confirm message"))
        }
        .alert(AppLocalized("Voice Cache", comment: "Voice cache result alert title"),
               isPresented: Binding(
                get: { clearResult != nil },
                set: { if !$0 { clearResult = nil } })) {
            Button(AppLocalized("OK", comment: "Voice cache result dismiss")) {
                clearResult = nil
            }
        } message: {
            Text(clearResult ?? "")
        }
    }
}
