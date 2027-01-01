import SwiftUI

/// Lists all model groups with default badges, and allows creating new groups.
struct ModelGroupsView: View {
    @ObservedObject private var store = ProviderConfigStore.shared
    @State private var showCreateGroup = false
    @State private var newGroupName = ""
    @State private var showAddAgentModels = false
    @State private var showAddAgentGroups = false
    @State private var forceSyncToast: String?
    /// [T-provider-group-swipe-actions] Swipe-to-edit / swipe-to-delete targets.
    /// Edit pushes the same detail screen the row taps into; delete is held here
    /// until the confirmation alert is answered.
    @State private var editingGroupId: String?
    @State private var pendingDeleteGroup: ModelGroup?
    /// [T-ios15-model-groups-edit-mode] Owned explicitly instead of relying
    /// on `EditButton()`: EditButton only toggles the `\.editMode`
    /// environment binding an ancestor provides, and inside the iOS 15
    /// `MinisNavStack` (NavigationView) fallback no such binding reaches a
    /// List section header — the button rendered but tapping it changed
    /// nothing (no red-minus, no drag handles). Owning the `EditMode` here
    /// and injecting it into the List (same pattern as
    /// ModelGroupDetailView) makes the header button and the rows agree on
    /// every OS version.
    @State private var editMode: EditMode = .inactive
    /// Focus for the new-group sheet's name field.
    @FocusState private var newGroupNameFocused: Bool
    @AppStorage("cloudSync.v2.enabled") private var iCloudSyncEnabled: Bool = false

    var body: some View {
        List {
            if store.modelGroups.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 32))
                            .foregroundStyle(.quaternary)
                        Text("No model groups")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Groups let you combine models for fallback or load balancing.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            }

            if !store.modelGroups.isEmpty {
                Section {
                    ForEach(store.modelGroups) { group in
                        NavigationLink {
                            ModelGroupDetailView(groupId: group.id)
                        } label: {
                            GroupRow(group: group)
                        }
                        // [T-provider-group-swipe-actions] Explicit swipe
                        // actions REPLACE the previous `.onDelete`, which gave
                        // a swipe-to-delete with NO confirmation: a group can
                        // be a default/voice/vision target and removing it
                        // silently clears those pointers (see
                        // ProviderConfigStore.removeGroup), so one careless
                        // swipe could reconfigure routing with no undo.
                        // Reordering is unaffected — `.onMove` stays, and UIKit
                        // arbitrates horizontal vs vertical drags itself.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDeleteGroup = group
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                editingGroupId = group.id
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                    .onMove(perform: moveGroups)
                    // Retained so edit mode's red-minus delete still
                    // exists; it now routes through `pendingDeleteGroup` and
                    // therefore asks for confirmation like the swipe does.
                    .onDelete(perform: deleteGroups)
                } header: {
                    HStack {
                        Text("Groups")
                        Spacer()
                        // [T-ios15-model-groups-edit-mode] Custom toggle
                        // driving the owned `editMode` above — see its
                        // declaration for why `EditButton()` was inert here
                        // on iOS 15. Labels match the system's Edit/Done.
                        Button(editMode.isEditing ? AppLocalized("Done") : AppLocalized("Edit")) {
                            withAnimation {
                                editMode = editMode.isEditing ? .inactive : .active
                            }
                        }
                        .font(.caption)
                        .textCase(nil)
                    }
                }
            }

            // Default assignments
            if !store.modelGroups.isEmpty {
                Section {
                    GroupSlotPicker(
                        label: "Default Primary",
                        selection: Binding(
                            get: { store.defaultPrimaryGroupId },
                            set: { store.defaultPrimaryGroupId = $0 }
                        )
                    )
                    GroupSlotPicker(
                        label: "Default Sub",
                        selection: Binding(
                            get: { store.defaultSubGroupId },
                            set: { store.defaultSubGroupId = $0 }
                        )
                    )
                    GroupSlotPicker(
                        label: "Voice Input",
                        selection: Binding(
                            get: { store.voiceInputGroupId },
                            set: { store.voiceInputGroupId = $0 }
                        ),
                        voiceDirection: .input
                    )
                    GroupSlotPicker(
                        label: "Voice Output",
                        selection: Binding(
                            get: { store.voiceOutputGroupId },
                            set: { store.voiceOutputGroupId = $0 }
                        ),
                        voiceDirection: .output
                    )
                    GroupSlotPicker(
                        label: "Vision Input",
                        selection: Binding(
                            get: { store.visionGroupId },
                            set: { store.visionGroupId = $0 }
                        ),
                        isVision: true
                    )
                } header: {
                    Text("Defaults")
                } footer: {
                    Text("Primary is used for main agent tasks. Sub is used for lightweight tasks like title generation. Voice Input/Output pick a group whose audio-capable models drive speech-to-text and text-to-speech; if none is set, the offline System voice is used. Vision Input picks a group whose image-capable models describe images when the chat model cannot see them itself; if none is set, models without vision cannot read images at all.")
                }
            }

            // Agent Loop Models
            AgentLoopModelsSection(showAddModels: $showAddAgentModels,
                                   showAddGroups: $showAddAgentGroups)
        }
        // [T-ios15-model-groups-edit-mode] The List (not just the section)
        // must see the binding: its rows' red-minus / drag-handle
        // affordances read `\.editMode` from the List's environment. This
        // also gives AgentLoopModelsSection's own EditButton a real binding
        // to toggle, so both sections share one edit mode, as they did when
        // the system provided it.
        .environment(\.editMode, $editMode)
        .navigationTitle("Model Groups")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddAgentModels) {
            MinisNavStack {
                UnifiedModelPicker(config: .agentLoopAddModels())
            }
        }
        .sheet(isPresented: $showAddAgentGroups) {
            MinisNavStack {
                AddAgentLoopGroupsSheet()
            }
        }
        .toolbar {
            ToolbarItem(placement: .minisTopBarTrailing) {
                Menu {
                    Button {
                        showCreateGroup = true
                        newGroupName = ""
                    } label: {
                        Label(AppLocalized("New Group"), systemImage: "plus")
                    }
                    if #available(iOS 17.0, *), iCloudSyncEnabled {
                        Divider()
                        Button {
                            Task { await forceSyncGroups() }
                        } label: {
                            Label(AppLocalized("Force iCloud Sync"),
                                  systemImage: "arrow.triangle.2.circlepath.icloud")
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .overlay(alignment: .top) {
            if let msg = forceSyncToast {
                Text(msg)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.accentColor, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3), value: forceSyncToast)
        // [T-provider-group-swipe-actions] Swipe-Edit reuses the row's own
        // destination.
        //
        // [T-swipe-edit-white-screen] Value-driven: the destination is built
        // from the id captured at push time rather than re-read from
        // `editingGroupId`, which could read back empty mid-swipe-retraction
        // and push a blank, inescapable screen. See SwipeEditDestination.swift.
        .swipeEditDestination(item: $editingGroupId) { id in
            ModelGroupDetailView(groupId: id)
        }
        // Names the group and spells out the consequence the store actually
        // has: removeGroup clears any default / voice / vision pointer aimed
        // at it, which is not obvious from "delete a group".
        .alert(
            AppLocalized("Delete Group"),
            isPresented: Binding(
                get: { pendingDeleteGroup != nil },
                set: { if !$0 { pendingDeleteGroup = nil } }
            ),
            presenting: pendingDeleteGroup
        ) { group in
            Button("Delete", role: .destructive) {
                store.removeGroup(group.id)
                pendingDeleteGroup = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteGroup = nil }
        } message: { group in
            Text("Delete \"\(group.name)\"? Any default, voice, or vision selection pointing at this group will be cleared. The models themselves are not deleted.")
        }
        // [T-ios15-model-group-create-sheet] A sheet form, not an alert with
        // a TextField. The upstream alert version rendered on iOS 15.4 with
        // NO text field (title, message, Cancel/Create only), so a group
        // could never be named or created there: SwiftUI's alert TextField
        // support is unreliable on iOS 15, and stacking this alert on the
        // same view as the delete-confirmation alert above compounds it
        // (multiple `.alert` modifiers on one view are a known iOS 15
        // conflict — only one presentation slot really exists). A sheet
        // with a plain TextField has neither problem and matches the app's
        // other create/edit sheets (e.g. SessionEditSheet). All strings
        // reuse the alert's existing localization keys.
        .sheet(isPresented: $showCreateGroup) {
            MinisNavStack {
                List {
                    Section {
                        TextField("Group name", text: $newGroupName)
                            .focused($newGroupNameFocused)
                            .submitLabel(.done)
                            .onSubmit { submitCreateGroup() }
                    } footer: {
                        Text("Enter a name for the new model group.")
                    }
                }
                .navigationTitle("New Group")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showCreateGroup = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") { submitCreateGroup() }
                            .font(.body.weight(.semibold))
                            .disabled(newGroupName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .onAppear { newGroupNameFocused = true }
            }
            .minisPresentationDetents([.medium])
        }
    }

    // MARK: - Actions

    /// [T-ios15-model-group-create-sheet] Create-button / Return-key path
    /// for the sheet: same empty-name guard as the button's disabled state,
    /// then the unchanged `createGroup()` and dismiss.
    private func submitCreateGroup() {
        guard !newGroupName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        createGroup()
        showCreateGroup = false
    }

    private func createGroup() {
        let trimmed = newGroupName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let group = ModelGroup(name: trimmed, memberEntryIds: [])
        store.addGroup(group)
        // Auto-set as primary default if it's the first group
        if store.modelGroups.count == 1 {
            store.defaultPrimaryGroupId = group.id
        }
    }

    /// [T-provider-group-swipe-actions] Edit-mode (red minus) deletion.
    ///
    /// Kept wired to `.onDelete` so the edit-mode path kicks off the SAME
    /// confirmation the swipe does, instead of deleting outright as it used to.
    /// Only the first offset is honoured because the alert names one group;
    /// the list has no multi-select delete, so an IndexSet here is always a
    /// single row in practice.
    private func deleteGroups(at offsets: IndexSet) {
        let groups = store.modelGroups
        guard let index = offsets.first, groups.indices.contains(index) else { return }
        pendingDeleteGroup = groups[index]
    }

    private func moveGroups(from source: IndexSet, to destination: Int) {
        var ids = store.modelGroups.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        store.reorderGroups(ids)
    }

    @available(iOS 17.0, *)
    private func forceSyncGroups() async {
        _ = await ForceSyncHelper.markProvidersDirty()
        await ForceSyncHelper.bidirectionalSync(recordTypes: ["ProviderConfig", "ProviderConfigV2"])
        forceSyncToast = AppLocalized("Syncing model groups via iCloud")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            forceSyncToast = nil
        }
    }
}

// MARK: - Group Row

private struct GroupRow: View {
    let group: ModelGroup
    @ObservedObject private var store = ProviderConfigStore.shared

    private var isPrimaryDefault: Bool {
        store.defaultPrimaryGroupId == group.id
    }

    private var isSubDefault: Bool {
        store.defaultSubGroupId == group.id
    }

    private var memberSummary: String {
        let entries = group.memberEntryIds.compactMap { store.entry(for: $0) }
        if entries.isEmpty { return AppLocalized("No models") }
        let names = entries.prefix(3).map(\.model.displayName)
        let suffix = entries.count > 3 ? " +\(entries.count - 3)" : ""
        return names.joined(separator: ", ") + suffix
    }

    /// [T-ios-modelgroup-modality-icons] The group's TOP-2 most distinctive
    /// modalities (across both inputs AND outputs), shown as icons after the
    /// title so the user can tell at a glance what the group is for (and which to
    /// avoid in a model picker). We aggregate every member model's effective
    /// modality (override else inferred) into one set, then pick the two
    /// highest-priority flags present — generation outputs and special audio/
    /// vision modalities rank above plain text, which is implied for every model.
    ///
    /// Priority (most distinctive first): video-out > image-out > audio-out(TTS)
    /// > audio-in(transcription) > video-in > image-in > pdf-in > text-out.
    /// `textInput` is never shown (universal, pure noise).
    private static let modalityPriority: [ModelModality] = [
        .videoOutput, .imageOutput, .audioOutput,
        .audioInput, .videoInput, .imageInput, .pdfInput,
        .textOutput,
    ]

    private var topModalities: [ModelModality] {
        var combined: ModelModality = []
        for entry in group.memberEntryIds.compactMap({ store.entry(for: $0) }) {
            let model = entry.model
            // Same effective-modality resolution as ProviderInstanceDetailView.
            combined.formUnion(model.modalityOverride ?? model.capabilities.supportedModalities)
        }
        return Self.modalityPriority.filter { combined.contains($0) }.prefix(2).map { $0 }
    }

    /// Icon + accessibility label + color for a single modality flag. Output
    /// (generation) modalities use the "generate"-style glyph + tint; input
    /// modalities use a muted secondary glyph — matching
    /// ProviderInstanceDetailView.modalityIcons.
    @ViewBuilder
    private func modalityIcon(_ modality: ModelModality) -> some View {
        switch modality {
        case .videoOutput:
            Image(systemName: "video.badge.plus")
                .font(.caption).foregroundStyle(.tint)
                .accessibilityLabel(AppLocalized("Video generation"))
        case .imageOutput:
            Image(systemName: "photo.badge.plus")
                .font(.caption).foregroundStyle(.tint)
                .accessibilityLabel(AppLocalized("Image generation"))
        case .audioOutput:
            Image(systemName: "speaker.wave.2")
                .font(.caption).foregroundStyle(.tint)
                .accessibilityLabel(AppLocalized("Speech output"))
        case .audioInput:
            Image(systemName: "waveform.badge.mic")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(AppLocalized("Speech transcription"))
        case .videoInput:
            Image(systemName: "video")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(AppLocalized("Video input"))
        case .imageInput:
            Image(systemName: "photo")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(AppLocalized("Image input"))
        case .pdfInput:
            Image(systemName: "doc")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(AppLocalized("PDF input"))
        case .textOutput:
            Image(systemName: "text.alignleft")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel(AppLocalized("Text generation"))
        default:
            EmptyView()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(group.name)
                    .font(.body.weight(.medium))
                // [T-ios-modelgroup-modality-icons] Mark the group's top-2 most
                // distinctive modalities (inputs + outputs) right after the title,
                // in priority order, for at-a-glance "what is this group for".
                ForEach(topModalities, id: \.rawValue) { modality in
                    modalityIcon(modality)
                }
                Spacer()
                // AppLocalized, not a bare literal: `badge` takes a `String`,
                // so `Text(text)` inside it is the runtime-value initializer
                // and performs NO table lookup. A literal here renders English
                // in every locale — caught on device in id, but it affected
                // all of them equally.
                if isPrimaryDefault {
                    badge(AppLocalized("Primary"), color: .blue)
                }
                if isSubDefault {
                    badge(AppLocalized("Sub"), color: .orange)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: group.strategy == .fallback ? "arrow.down.circle" : "arrow.triangle.branch")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(group.strategy == .fallback ? "Fallback" : "Load Balance")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if group.strategy == .fallback {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.quaternary)
                    Text(group.fallbackStrategy == .always ? AppLocalized("Always") : AppLocalized("Default"))
                        .font(.caption)
                        .foregroundStyle(group.fallbackStrategy == .always ? .orange : .secondary)
                }
                Text("·")
                    .font(.caption)
                    .foregroundStyle(.quaternary)
                Text(AppLocalized("\(group.memberEntryIds.count) models"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(memberSummary)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }
}
