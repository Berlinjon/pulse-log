import SwiftUI
import CoreDomain

public struct AICoachWorkoutSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable {
        case plan
        case chat

        var title: String {
            switch self {
            case .plan: return L10n.t("ai_sheet.mode.plan")
            case .chat: return L10n.t("ai_sheet.mode.chat")
            }
        }
    }

    struct EquipmentOption: Identifiable, Hashable {
        let id: String
        let label: String
        let canonicalNames: Set<String>
    }

    private var equipmentOptions: [EquipmentOption] {
        [
            EquipmentOption(id: "all", label: L10n.t("equip.all_gym"), canonicalNames: []),
            EquipmentOption(id: "kettlebell", label: L10n.t("equip.kettlebell"), canonicalNames: ["Kettlebell"]),
            EquipmentOption(id: "dumbbell", label: L10n.t("equip.dumbbell"), canonicalNames: ["Dumbbell"]),
            EquipmentOption(id: "barbell", label: L10n.t("equip.barbell"), canonicalNames: ["Barbell"]),
            EquipmentOption(id: "band", label: L10n.t("equip.band"), canonicalNames: ["Band"]),
            EquipmentOption(id: "cable", label: L10n.t("equip.cable"), canonicalNames: ["Cable Machine"]),
            EquipmentOption(id: "machine", label: L10n.t("equip.machine"), canonicalNames: ["Machine"]),
            EquipmentOption(id: "bodyweight", label: L10n.t("equip.bodyweight"), canonicalNames: ["Bodyweight"]),
        ]
    }

    @State private var mode: Mode = .plan

    // Plan generator state
    @State private var goal: String = L10n.t("ai_sheet.goal.hypertrophy")
    @State private var focusArea: String = L10n.t("ai_sheet.focus.full_body")
    @State private var selectedEquipmentIds: Set<String> = ["all"]
    @State private var durationMinutes: Int = 45

    @State private var isGenerating: Bool = false
    @State private var errorMessage: String?
    @State private var draft: AICoachWorkoutDraft?
    @State private var resolvedExercises: [(draft: AICoachDraftItem, exercise: Exercise)] = []
    @State private var unmatchedSlugs: [String] = []

    // Free chat state
    @State private var chatMessages: [AICoachChatMessage] = []
    @State private var chatInput: String = ""
    @State private var isSendingChat: Bool = false
    @State private var chatError: String?

    private var goals: [String] {
        [
            L10n.t("ai_sheet.goal.hypertrophy"),
            L10n.t("ai_sheet.goal.fat_loss"),
            L10n.t("ai_sheet.goal.strength"),
            L10n.t("ai_sheet.goal.posture_core"),
        ]
    }

    private var focuses: [String] {
        [
            L10n.t("ai_sheet.focus.full_body"),
            L10n.t("ai_sheet.focus.upper_push"),
            L10n.t("ai_sheet.focus.upper_pull"),
            L10n.t("ai_sheet.focus.lower_body"),
            L10n.t("ai_sheet.focus.core_mobility"),
        ]
    }

    private var quickPrompts: [String] {
        [
            L10n.t("ai_sheet.quick_prompt.1"),
            L10n.t("ai_sheet.quick_prompt.2"),
            L10n.t("ai_sheet.quick_prompt.3"),
            L10n.t("ai_sheet.quick_prompt.4"),
        ]
    }

    private let client = OpenAICompatibleAICoachClient()

    public init(store: AppStore) {
        self.store = store
    }

    private var selectedEquipmentSummary: String {
        if selectedEquipmentIds.contains("all") || selectedEquipmentIds.isEmpty {
            return L10n.t("equip.all_gym")
        }
        let labels = equipmentOptions
            .filter { selectedEquipmentIds.contains($0.id) }
            .map(\.label)
        return labels.joined(separator: " + ")
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(L10n.t("ai_sheet.mode_picker"), selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        Text(m.title).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(AppTheme.pageBackground)

                switch mode {
                case .plan:
                    planGeneratorView
                case .chat:
                    chatView
                }
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(L10n.t("ai_sheet.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.close")) { dismiss() }
                }
                if mode == .chat && !chatMessages.isEmpty {
                    ToolbarItem(placement: .automatic) {
                        Button(L10n.t("common.clear")) {
                            chatMessages.removeAll()
                            chatError = nil
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    // MARK: - Plan Generator Mode

    private var planGeneratorView: some View {
        Form {
            Section(L10n.t("ai_sheet.prefs.section")) {
                Picker(L10n.t("ai_sheet.prefs.goal"), selection: $goal) {
                    ForEach(goals, id: \.self) { Text($0).tag($0) }
                }
                Picker(L10n.t("ai_sheet.prefs.focus"), selection: $focusArea) {
                    ForEach(focuses, id: \.self) { Text($0).tag($0) }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.t("ai_sheet.prefs.equipment"))
                        Spacer()
                        Text(selectedEquipmentSummary)
                            .font(.caption)
                            .foregroundStyle(AppTheme.coralAccent)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(equipmentOptions) { opt in
                            let isSelected = selectedEquipmentIds.contains(opt.id)
                            Button {
                                toggleEquipment(opt.id)
                                Haptics.light()
                            } label: {
                                Text(opt.label)
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(isSelected ? AppTheme.coralAccent : AppTheme.subtleFill)
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)

                Stepper(L10n.f("ai_sheet.prefs.duration", durationMinutes), value: $durationMinutes, in: 20...90, step: 5)
            }

            Section {
                Button {
                    Task { await generateDraft() }
                } label: {
                    HStack {
                        Spacer()
                        if isGenerating {
                            ProgressView()
                                .padding(.trailing, 6)
                            Text(L10n.t("ai_sheet.generating"))
                        } else {
                            Label(draft == nil ? L10n.t("ai_sheet.generate_draft") : L10n.t("trends.ai.regenerate"), systemImage: "sparkles")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                    .foregroundStyle(AppTheme.coralAccent)
                }
                .disabled(isGenerating)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(AppTheme.coralAccent)
                }
            }

            if let draft {
                Section(L10n.t("ai_sheet.draft.section")) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(draft.title)
                            .font(.headline)
                        if !draft.notes.isEmpty {
                            Text(draft.notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)

                    ForEach(Array(resolvedExercises.enumerated()), id: \.offset) { _, pair in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(pair.exercise.localizedName())
                                        .font(.subheadline.weight(.medium))
                                    if case .local3DModel = store.mediaProvider.media(for: pair.exercise) {
                                        Text("3D")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(AppTheme.coralAccent.opacity(0.14))
                                            .foregroundStyle(AppTheme.coralAccent)
                                            .clipShape(Capsule())
                                    }
                                }
                                if let note = pair.draft.note, !note.isEmpty {
                                    Text(note)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text("\(pair.draft.sets)×\(pair.draft.reps)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !unmatchedSlugs.isEmpty {
                        Text(L10n.f("ai_sheet.draft.unmatched", unmatchedSlugs.count, unmatchedSlugs.joined(separator: ", ")))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        saveDraftToTemplates(draft)
                    } label: {
                        HStack {
                            Spacer()
                            Label(L10n.t("ai_sheet.draft.save_button"), systemImage: "checkmark.circle.fill")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(.vertical, 6)
                        .background(AppTheme.coralAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(resolvedExercises.isEmpty)
                }
            }
        }
    }

    // MARK: - Free Chat Mode

    private var chatView: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if chatMessages.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label(L10n.t("ai_sheet.chat.context_badge"), systemImage: "lock.shield.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)

                                Text(L10n.t("ai_sheet.chat.try_asking"))
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.top, 4)

                                ForEach(quickPrompts, id: \.self) { prompt in
                                    Button {
                                        chatInput = prompt
                                        Task { await sendChatMessage() }
                                    } label: {
                                        Text(prompt)
                                            .font(.caption)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .background(AppTheme.cardBackground)
                                            .foregroundStyle(.primary)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.top, 8)
                        }

                        ForEach(chatMessages) { msg in
                            HStack {
                                if msg.isUser { Spacer(minLength: 40) }
                                Text(msg.content)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(msg.isUser ? AppTheme.coralAccent : AppTheme.cardBackground)
                                    .foregroundStyle(msg.isUser ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                if !msg.isUser { Spacer(minLength: 40) }
                            }
                            .id(msg.id)
                        }

                        if isSendingChat {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(L10n.t("ai_sheet.chat.thinking"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(AppTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .id("loading")
                        }

                        if let chatError {
                            Text(chatError)
                                .font(.caption)
                                .foregroundStyle(AppTheme.coralAccent)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.coralAccent.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .padding(16)
                }
                .onChange(of: chatMessages.count) { _, _ in
                    if let last = chatMessages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .onChange(of: isSendingChat) { _, sending in
                    if sending {
                        withAnimation { proxy.scrollTo("loading", anchor: .bottom) }
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                TextField(L10n.t("ai_sheet.chat.input_placeholder"), text: $chatInput, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await sendChatMessage() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(
                            chatInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSendingChat
                                ? Color.secondary.opacity(0.4)
                                : AppTheme.coralAccent
                        )
                }
                .buttonStyle(.plain)
                .disabled(chatInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSendingChat)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.cardBackground)
        }
    }

    // MARK: - Actions & Context Helpers

    private func toggleEquipment(_ id: String) {
        if id == "all" {
            selectedEquipmentIds = ["all"]
            return
        }
        selectedEquipmentIds.remove("all")
        if selectedEquipmentIds.contains(id) {
            selectedEquipmentIds.remove(id)
            if selectedEquipmentIds.isEmpty {
                selectedEquipmentIds = ["all"]
            }
        } else {
            selectedEquipmentIds.insert(id)
        }
    }

    private func buildHealthContextSummary() -> String {
        let sep = L10n.t("common.list_separator")
        let activeMuscles = MuscleGroup.allCases
            .compactMap { m -> String? in
                guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                return L10n.f("trends.muscle_sets_item", m.localizedName(), s.effectiveSets)
            }
            .joined(separator: sep)

        var parts: [String] = []
        parts.append(L10n.f("ai_sheet.context.streak", store.currentStreakDays))
        parts.append(L10n.f("ai_sheet.context.calories", store.userProfile.dailyKcalTarget, store.todaySummary.totalKcal))
        parts.append(L10n.f("ai_sheet.context.water", store.todayWaterMl, store.userProfile.dailyWaterMlTarget))
        if let w = store.latestWeightKg {
            let bmiText = store.latestBMI.map { L10n.f("ai_sheet.context.bmi_suffix", $0.value, $0.category.localizedLabel()) } ?? ""
            parts.append(L10n.f("ai_sheet.context.weight", w, bmiText))
        }
        if let s = store.latestSleepLog {
            let deep = s.deepMinutes.map { L10n.f("ai_sheet.context.sleep_deep_suffix", $0) } ?? ""
            parts.append(L10n.f("ai_sheet.context.sleep", Double(s.totalMinutes) / 60.0, deep))
        }
        parts.append(L10n.f("ai_sheet.context.active_muscles", activeMuscles.isEmpty ? L10n.t("common.none") : activeMuscles))
        return parts.joined(separator: "\n")
    }

    private func sendChatMessage() async {
        let text = chatInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSendingChat else { return }
        chatInput = ""
        chatError = nil
        chatMessages.append(AICoachChatMessage(isUser: true, content: text))
        isSendingChat = true
        defer { isSendingChat = false }

        do {
            let reply = try await client.sendConversation(
                config: AICoachConfigStore.load(),
                apiKey: AICoachKeychainStore.loadAPIKey(),
                history: chatMessages,
                healthContextSummary: buildHealthContextSummary()
            )
            chatMessages.append(AICoachChatMessage(isUser: false, content: reply))
            Haptics.light()
        } catch {
            chatError = error.localizedDescription
        }
    }

    private func generateDraft() async {
        let config = AICoachConfigStore.load()
        let apiKey = AICoachKeychainStore.loadAPIKey()
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }

        do {
            let all = (try? store.exerciseRepo.search(query: "", muscle: nil, equipment: nil, difficulty: nil, limit: 697)) ?? []

            // Filter by selected equipment strictly when specific items are chosen (e.g. only Kettlebell!).
            let filteredByEquip: [Exercise]
            if selectedEquipmentIds.contains("all") || selectedEquipmentIds.isEmpty {
                filteredByEquip = all
            } else {
                let allowedCanonical = equipmentOptions
                    .filter { selectedEquipmentIds.contains($0.id) }
                    .reduce(into: Set<String>()) { $0.formUnion($1.canonicalNames) }
                let strict = all.filter { ex in
                    let exEquip = Set(ex.equipment)
                    return !exEquip.isDisjoint(with: allowedCanonical)
                }
                filteredByEquip = strict.isEmpty ? all : strict
            }

            // Prefer 3D-enabled movements first so plans come with 3D demos when available.
            let with3D = filteredByEquip.filter {
                if case .local3DModel = store.mediaProvider.media(for: $0) { return true }
                return false
            }
            let without3D = filteredByEquip.filter {
                if case .local3DModel = store.mediaProvider.media(for: $0) { return false }
                return true
            }
            let ordered = with3D + without3D
            let candidates = Array(ordered.prefix(120)).map { (slug: $0.slug, nameZh: $0.localizedName()) }

            let sep = L10n.t("common.list_separator")
            let activeSummary = MuscleGroup.allCases
                .compactMap { m -> String? in
                    guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                    return L10n.f("trends.muscle_sets_item", m.localizedName(), s.effectiveSets)
                }
                .joined(separator: sep)

            let req = AICoachWorkoutRequest(
                goal: goal,
                focusArea: focusArea,
                equipment: selectedEquipmentSummary,
                durationMinutes: durationMinutes,
                recentTrainedMusclesSummary: activeSummary.isEmpty ? L10n.t("ai_sheet.context.no_7d_records") : activeSummary
            )

            let generated = try await client.generateWorkoutDraft(
                config: config,
                apiKey: apiKey,
                request: req,
                candidateSlugs: candidates
            )

            let bySlug = Dictionary(uniqueKeysWithValues: all.map { ($0.slug, $0) })
            var matched: [(AICoachDraftItem, Exercise)] = []
            var missed: [String] = []
            var seen = Set<String>()
            for item in generated.exercises {
                guard seen.insert(item.slug).inserted else { continue }
                if let ex = bySlug[item.slug] {
                    matched.append((item, ex))
                } else {
                    missed.append(item.slug)
                }
            }

            draft = generated
            resolvedExercises = matched
            unmatchedSlugs = missed
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveDraftToTemplates(_ draft: AICoachWorkoutDraft) {
        let now = DateKey.nowUnixMs()
        let templateId = "ai-\(UUID().uuidString.prefix(8))"
        let template = WorkoutTemplate(
            id: templateId,
            name: draft.title,
            notes: draft.notes,
            isStarter: false,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            syncStatus: .pending
        )
        let items = resolvedExercises.enumerated().map { idx, pair in
            WorkoutTemplateItem(
                id: "\(templateId)-item-\(idx)",
                templateId: templateId,
                exerciseId: pair.exercise.id,
                orderIndex: idx,
                defaultSets: max(1, min(10, pair.draft.sets)),
                defaultReps: max(1, min(60, pair.draft.reps)),
                defaultRestSec: max(15, min(300, pair.draft.restSec)),
                createdAt: now,
                updatedAt: now,
                deletedAt: nil,
                syncStatus: .pending
            )
        }
        try? store.workoutRepo.saveTemplate(template, items: items)
        try? store.reloadAll()
        Haptics.success()
        dismiss()
    }
}
