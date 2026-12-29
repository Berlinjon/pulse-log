import SwiftUI
import CoreDomain

public struct AICoachWorkoutSheet: View {
    @Bindable public var store: AppStore
    public var onOpenSettings: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    public enum Mode: String, CaseIterable, Identifiable, Sendable {
        case plan = "生成计划"
        case chat = "自由对话"

        public var id: String { rawValue }
    }

    struct EquipmentOption: Identifiable, Hashable {
        let id: String
        let label: String
        let canonicalNames: Set<String>
    }

    private let equipmentOptions: [EquipmentOption] = [
        EquipmentOption(id: "all", label: "健身房全器械", canonicalNames: []),
        EquipmentOption(id: "kettlebell", label: "壶铃", canonicalNames: ["Kettlebell"]),
        EquipmentOption(id: "dumbbell", label: "哑铃", canonicalNames: ["Dumbbell"]),
        EquipmentOption(id: "barbell", label: "杠铃", canonicalNames: ["Barbell"]),
        EquipmentOption(id: "band", label: "弹力带", canonicalNames: ["Band"]),
        EquipmentOption(id: "cable", label: "绳索", canonicalNames: ["Cable Machine"]),
        EquipmentOption(id: "machine", label: "固定器械", canonicalNames: ["Machine"]),
        EquipmentOption(id: "bodyweight", label: "自重", canonicalNames: ["Bodyweight"]),
    ]

    @State private var mode: Mode = .plan

    // Plan generator state
    @State private var goal: String = "增肌塑形"
    @State private var focusArea: String = "全身均衡"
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
    @State private var isConvertingChatToPlan: Bool = false
    @State private var chatError: String?

    private let goals = ["增肌塑形", "减脂燃脂", "力量提升", "体态与核心"]
    private let focuses = ["全身均衡", "上肢推", "上肢拉", "下肢臀腿", "核心与灵活性"]
    private let quickPrompts = [
        "今天只有壶铃，练 30 分钟怎么安排？",
        "最近睡得少，训练量要怎么调？",
        "下背有点酸，还能做硬拉吗？",
        "晚饭一碗牛肉面加个蛋大概多少热量？",
    ]

    private let client = OpenAICompatibleAICoachClient()

    public init(
        store: AppStore,
        initialMode: Mode = .plan,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self.store = store
        self._mode = State(initialValue: initialMode)
        self.onOpenSettings = onOpenSettings
    }

    private var selectedEquipmentSummary: String {
        if selectedEquipmentIds.contains("all") || selectedEquipmentIds.isEmpty {
            return "健身房全器械"
        }
        let labels = equipmentOptions
            .filter { selectedEquipmentIds.contains($0.id) }
            .map(\.label)
        return labels.joined(separator: " + ")
    }

    public var body: some View {
        NavigationStack {
            Group {
                if store.isAICoachReady {
                    VStack(spacing: 0) {
                        Picker("模式", selection: $mode) {
                            ForEach(Mode.allCases, id: \.self) { m in
                                Text(m.rawValue).tag(m)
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
                } else {
                    setupGuideView
                }
            }
            .background(AppTheme.pageBackground)
            .navigationTitle("AI 教练")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                if store.isAICoachReady && mode == .chat && !chatMessages.isEmpty {
                    ToolbarItem(placement: .automatic) {
                        Button("清空") {
                            chatMessages.removeAll()
                            chatError = nil
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    private var setupGuideView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 36))
                        .foregroundStyle(AppTheme.coralAccent)
                        .frame(width: 68, height: 68)
                        .background(AppTheme.coralAccent.opacity(0.12))
                        .clipShape(Circle())

                    Text(store.isAICoachEnabled ? "还差一步完成接口配置" : "开启你的私人 AI 教练")
                        .font(.title3.bold())

                    Text(
                        store.isAICoachEnabled
                            ? "你已开启 AI 教练开关，补全模型接口或 API Key 后即可开始对话与生成计划。"
                            : "接入你自己的 OpenAI 兼容接口（DeepSeek / OpenAI / Gemini / Qwen / Ollama），全程按需调用。"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 12) {
                    setupFeatureRow(
                        icon: "dumbbell.fill",
                        title: "智能生成训练计划",
                        detail: "按器械、时长与近期肌群热力图，从 697 个内置动作中起草可执行方案。"
                    )
                    setupFeatureRow(
                        icon: "bubble.left.and.bubble.right.fill",
                        title: "随时自由问答",
                        detail: "结合你的今日热量、睡眠、体重与训练进度，解答动作替代、恢复与饮食问题。"
                    )
                    setupFeatureRow(
                        icon: "lock.shield.fill",
                        title: "本地优先 · 密钥不离机",
                        detail: "API Key 仅存于系统 Keychain，不写入 SQLite 也不随备份导出。"
                    )
                }
                .pulseCard()

                Button {
                    if let onOpenSettings {
                        onOpenSettings()
                    } else {
                        dismiss()
                    }
                    Haptics.light()
                } label: {
                    Label("前往「设置 → AI 教练」配置", systemImage: "gearshape.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(AppTheme.coralAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
    }

    private func setupFeatureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(AppTheme.coralAccent)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Plan Generator Mode

    private var planGeneratorView: some View {
        Form {
            Section("训练偏好（仅向你配置的接口发送脱敏摘要）") {
                Picker("目标", selection: $goal) {
                    ForEach(goals, id: \.self) { Text($0).tag($0) }
                }
                Picker("部位重点", selection: $focusArea) {
                    ForEach(focuses, id: \.self) { Text($0).tag($0) }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("可用器械（可单选或多选）")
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

                Stepper("计划时长：约 \(durationMinutes) 分钟", value: $durationMinutes, in: 20...90, step: 5)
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
                            Text("正在起草训练计划...")
                        } else {
                            Label(draft == nil ? "生成训练计划草稿" : "重新生成", systemImage: "sparkles")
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
                Section("草稿预览（确认后才写入本地计划）") {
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
                                    Text(pair.exercise.nameZh)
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
                        Text("已自动忽略 \(unmatchedSlugs.count) 个未匹配动作：\(unmatchedSlugs.joined(separator: ", "))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        saveDraftToTemplates(draft)
                    } label: {
                        HStack {
                            Spacer()
                            Label("确认保存到我的计划", systemImage: "checkmark.circle.fill")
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
                                Label("已自动附带本地脱敏训练与健康摘要", systemImage: "lock.shield.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)

                                Text("可以试试这样问：")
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
                                Text("正在思考...")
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

            if chatMessages.contains(where: { !$0.isUser }) {
                Divider()
                HStack(spacing: 10) {
                    Button {
                        Task { await convertConversationToPlan() }
                    } label: {
                        HStack(spacing: 6) {
                            if isConvertingChatToPlan {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在整理为可保存的训练计划...")
                            } else {
                                Image(systemName: "wand.and.stars")
                                Text("将对话一键转为训练计划")
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(AppTheme.coralAccent.opacity(0.14))
                        .foregroundStyle(AppTheme.coralAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSendingChat || isConvertingChatToPlan)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(AppTheme.pageBackground)
            }

            Divider()

            HStack(spacing: 8) {
                TextField("向 AI 教练提问...", text: $chatInput, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await sendChatMessage() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(
                            chatInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSendingChat || isConvertingChatToPlan
                                ? Color.secondary.opacity(0.4)
                                : AppTheme.coralAccent
                        )
                }
                .buttonStyle(.plain)
                .disabled(chatInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSendingChat || isConvertingChatToPlan)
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
        let activeMuscles = MuscleGroup.allCases
            .compactMap { m -> String? in
                guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                return "\(m.zhName)\(String(format: "%.1f", s.effectiveSets))组"
            }
            .joined(separator: "、")

        var parts: [String] = []
        parts.append("连续打卡：\(store.currentStreakDays) 天")
        parts.append("每日热量目标：\(store.userProfile.dailyKcalTarget) kcal，今日已摄入 \(store.todaySummary.totalKcal) kcal")
        parts.append("今日饮水：\(store.todayWaterMl) / \(store.userProfile.dailyWaterMlTarget) ml")
        if let w = store.latestWeightKg {
            let bmiText = store.latestBMI.map { String(format: "，BMI %.1f（%@）", $0.value, $0.category.zhLabel) } ?? ""
            parts.append(String(format: "最新体重：%.1f kg%@", w, bmiText))
        }
        if let s = store.latestSleepLog {
            let deep = s.deepMinutes.map { "（深睡 \($0)m）" } ?? ""
            parts.append(String(format: "最近睡眠：%.1f 小时%@", Double(s.totalMinutes) / 60.0, deep))
        }
        parts.append("近 7 天活跃肌群：\(activeMuscles.isEmpty ? "暂无" : activeMuscles)")
        return parts.joined(separator: "\n")
    }

    private func sendChatMessage() async {
        let text = chatInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSendingChat, !isConvertingChatToPlan else { return }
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

    private func convertConversationToPlan() async {
        guard !chatMessages.isEmpty, !isConvertingChatToPlan, !isSendingChat else { return }
        let config = AICoachConfigStore.load()
        let apiKey = AICoachKeychainStore.loadAPIKey()
        isConvertingChatToPlan = true
        chatError = nil
        errorMessage = nil
        defer { isConvertingChatToPlan = false }

        do {
            let all = (try? store.exerciseRepo.search(query: "", muscle: nil, equipment: nil, difficulty: nil, limit: 697)) ?? []
            let inferredIds = inferredEquipmentIds(from: chatMessages)
            if !inferredIds.isEmpty {
                selectedEquipmentIds = inferredIds
            }
            let candidates = buildCandidateSlugs(for: inferredIds.isEmpty ? ["all"] : inferredIds, from: all)

            let generated = try await client.generateWorkoutDraftFromConversation(
                config: config,
                apiKey: apiKey,
                history: chatMessages,
                healthContextSummary: buildHealthContextSummary(),
                candidateSlugs: candidates
            )

            applyDraft(generated, allExercises: all)
            Haptics.success()
            withAnimation {
                mode = .plan
            }
        } catch {
            chatError = error.localizedDescription
        }
    }

    private func inferredEquipmentIds(from history: [AICoachChatMessage]) -> Set<String> {
        let combined = history.suffix(12).map(\.content).joined(separator: "\n").lowercased()
        var matched: Set<String> = []
        let keywordMap: [(id: String, keywords: [String])] = [
            ("kettlebell", ["壶铃", "kettlebell"]),
            ("dumbbell", ["哑铃", "dumbbell"]),
            ("barbell", ["杠铃", "barbell"]),
            ("band", ["弹力带", "阻力带", "band"]),
            ("cable", ["绳索", "龙门架", "拉力器", "cable"]),
            ("machine", ["固定器械", "史密斯", "machine"]),
            ("bodyweight", ["自重", "徒手", "无器械", "bodyweight"]),
        ]
        for entry in keywordMap {
            if entry.keywords.contains(where: { combined.contains($0) }) {
                matched.insert(entry.id)
            }
        }
        return matched
    }

    private func buildCandidateSlugs(for equipmentIds: Set<String>, from all: [Exercise]) -> [(slug: String, nameZh: String)] {
        let filteredByEquip: [Exercise]
        if equipmentIds.contains("all") || equipmentIds.isEmpty {
            filteredByEquip = all
        } else {
            let allowedCanonical = equipmentOptions
                .filter { equipmentIds.contains($0.id) }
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
        return Array((with3D + without3D).prefix(120)).map { (slug: $0.slug, nameZh: $0.nameZh) }
    }

    private func applyDraft(_ generated: AICoachWorkoutDraft, allExercises: [Exercise]) {
        let bySlug = Dictionary(uniqueKeysWithValues: allExercises.map { ($0.slug, $0) })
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
    }

    private func generateDraft() async {
        let config = AICoachConfigStore.load()
        let apiKey = AICoachKeychainStore.loadAPIKey()
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }

        do {
            let all = (try? store.exerciseRepo.search(query: "", muscle: nil, equipment: nil, difficulty: nil, limit: 697)) ?? []
            let candidates = buildCandidateSlugs(for: selectedEquipmentIds, from: all)

            let activeSummary = MuscleGroup.allCases
                .compactMap { m -> String? in
                    guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                    return "\(m.zhName)\(String(format: "%.1f", s.effectiveSets))组"
                }
                .joined(separator: "、")

            let req = AICoachWorkoutRequest(
                goal: goal,
                focusArea: focusArea,
                equipment: selectedEquipmentSummary,
                durationMinutes: durationMinutes,
                recentTrainedMusclesSummary: activeSummary.isEmpty ? "近 7 天暂无记录" : activeSummary
            )

            let generated = try await client.generateWorkoutDraft(
                config: config,
                apiKey: apiKey,
                request: req,
                candidateSlugs: candidates
            )

            applyDraft(generated, allExercises: all)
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
