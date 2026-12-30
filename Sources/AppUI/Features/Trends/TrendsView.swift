import SwiftUI
import Charts
import CoreDomain

public struct TrendsView: View {
    @Bindable public var store: AppStore
    public var onOpenSettings: (() -> Void)?
    @State private var isGeneratingDigest = false
    @State private var digest: AICoachWeeklyDigest?
    @State private var digestError: String?

    public init(store: AppStore, onOpenSettings: (() -> Void)? = nil) {
        self.store = store
        self.onOpenSettings = onOpenSettings
    }

    private var gregorianCalendar: Calendar {
        store.statsCalendar
    }

    private var chartDateDomain: ClosedRange<Date> {
        let cal = gregorianCalendar
        let todayStart = cal.startOfDay(for: Date())
        let startDay = cal.date(byAdding: .day, value: -(max(7, store.trendsRangeDays) - 1), to: todayStart) ?? todayStart
        let endEdge = cal.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        return startDay...endEdge
    }

    private var xAxisStrideDays: Int {
        switch store.trendsRangeDays {
        case ...7: return 1
        case ...30: return 6
        default: return 18
        }
    }

    private var barMarkWidth: MarkDimension {
        switch store.trendsRangeDays {
        case ...7: return .fixed(20)
        case ...30: return .fixed(7)
        default: return .fixed(3)
        }
    }

    private func dateFromKey(_ key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        return gregorianCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("时间范围", selection: $store.trendsRangeDays) {
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                    Text("90 天").tag(90)
                }
                .pickerStyle(.segmented)
                .onChange(of: store.trendsRangeDays) { _, _ in
                    try? store.reloadTrends()
                }

                muscleHeatmapCard
                weightTrendCard
                sleepTrendCard
                workoutVolumeCard
                aiDigestCard
            }
            .padding(16)
        }
        .background(AppTheme.pageBackground)
    }

    private var muscleHeatmapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("近 7 日肌群训练热力图", systemImage: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Text("主练 1.0 · 次练 0.5")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let map = store.muscleMap {
                MuscleMapView(
                    geometry: map,
                    mode: .heatmap(store.sevenDayHeatmap),
                    showBothSides: true
                )
                .frame(height: 210)
            }

            let activeMuscles = MuscleGroup.allCases
                .compactMap { m -> MuscleHeatScore? in
                    guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                    return s
                }
                .sorted { $0.effectiveSets > $1.effectiveSets }

            if activeMuscles.isEmpty {
                Text("近 7 天暂无有效力量训练组，完成一次训练后自动点亮对应肌群。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 8)], spacing: 8) {
                    ForEach(activeMuscles.prefix(8), id: \.muscle) { score in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(AppTheme.heatColor(level: score.heatLevel))
                                .frame(width: 8, height: 8)
                            Text(score.muscle.zhName)
                                .font(.caption)
                            Spacer()
                            Text(String(format: "%.1f组", score.effectiveSets))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(AppTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .pulseCard()
    }

    private var weightTrendCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("体重趋势 (kg)", systemImage: "scalemass.fill")
                    .font(.headline)
                Spacer()
                Text("含 7 日移动均线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let bmi = store.latestBMI {
                HStack(spacing: 8) {
                    Text("当前 BMI")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(bmi.formattedValue)
                        .font(.subheadline.bold().monospacedDigit())
                    BMIStatusPill(category: bmi.category)
                    Spacer()
                    if let targetBMI = store.targetBMI {
                        Text("目标 BMI \(targetBMI.formattedValue)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("正常 18.5–23.9")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if store.latestWeightKg != nil {
                Text("填写身高后自动展示 BMI 数值与状态（可在首页体重卡或设置中补填）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            let datedWeights: [(date: Date, point: WeightTrendPoint)] = store.weightTrendPoints.compactMap { pt in
                guard let d = dateFromKey(pt.dateKey) else { return nil }
                return (d, pt)
            }

            if datedWeights.isEmpty {
                Text("暂无体重记录，可在首页手动补录或连接 Apple Health 同步。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                Chart {
                    ForEach(datedWeights, id: \.point.dateKey) { entry in
                        if datedWeights.count == 1 {
                            PointMark(
                                x: .value("日期", entry.date),
                                y: .value("体重", entry.point.weightKg)
                            )
                            .foregroundStyle(AppTheme.coralAccent)
                            .symbolSize(60)
                        } else {
                            LineMark(
                                x: .value("日期", entry.date),
                                y: .value("体重", entry.point.weightKg),
                                series: .value("类型", "每日体重")
                            )
                            .foregroundStyle(AppTheme.waterBlue.opacity(0.6))
                            .symbol(Circle())

                            LineMark(
                                x: .value("日期", entry.date),
                                y: .value("7日均线", entry.point.movingAverage7dKg),
                                series: .value("类型", "7日均线")
                            )
                            .foregroundStyle(AppTheme.coralAccent)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }

                    if let target = store.userProfile.targetWeightKg {
                        RuleMark(y: .value("目标体重", target))
                            .foregroundStyle(AppTheme.nutritionGreen)
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    }
                }
                .chartXScale(domain: chartDateDomain)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 180)
            }
        }
        .pulseCard()
    }

    private var sleepTrendCard: some View {
        let targetHours = Double(store.userProfile.dailySleepMinTarget) / 60.0
        let datedSleeps: [(date: Date, log: SleepLog)] = store.sleepTrendLogs.compactMap { log in
            guard let d = dateFromKey(log.dateKey) else { return nil }
            return (d, log)
        }
        let avgMinutes = datedSleeps.isEmpty
            ? 0
            : datedSleeps.reduce(0) { $0 + $1.log.totalMinutes } / datedSleeps.count
        let metTargetCount = datedSleeps.filter { $0.log.totalMinutes >= store.userProfile.dailySleepMinTarget }.count
        let maxSleepHours = datedSleeps.map { Double($0.log.totalMinutes) / 60.0 }.max() ?? 0
        let yMax = max(10.0, ceil(max(targetHours, maxSleepHours)) + 1.0)
        let segmentedSleeps: [(date: Date, log: SleepLog, segments: [SleepStageSegment])] = datedSleeps.map { entry in
            (entry.date, entry.log, BodyMetricsCalculator.sleepStageSegments(for: entry.log))
        }
        let visibleStages: [SleepChartStage] = {
            let present = Set(segmentedSleeps.flatMap { $0.segments.map(\.stage) })
            return SleepChartStage.allCases.filter { present.contains($0) }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("睡眠时长 (小时)", systemImage: "moon.zzz.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.sleepIndigo)
                Spacer()
                Text(String(format: "目标 %.1fh", targetHours))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if datedSleeps.isEmpty {
                Text("暂无睡眠记录，支持通过首页手动补录或快捷指令自动同步。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                HStack(spacing: 10) {
                    Text("区间平均")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(avgMinutes / 60)h \(avgMinutes % 60)m")
                        .font(.subheadline.bold().monospacedDigit())
                    Spacer()
                    Text("达标 \(metTargetCount) / \(datedSleeps.count) 晚")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            (metTargetCount == datedSleeps.count ? AppTheme.nutritionGreen : AppTheme.sleepIndigo)
                                .opacity(0.15)
                        )
                        .foregroundStyle(
                            metTargetCount == datedSleeps.count ? AppTheme.nutritionGreen : AppTheme.sleepIndigo
                        )
                        .clipShape(Capsule())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Chart {
                    ForEach(segmentedSleeps, id: \.log.id) { entry in
                        let totalHours = Double(entry.log.totalMinutes) / 60.0
                        ForEach(entry.segments) { seg in
                            let isTop = seg.stage == entry.segments.last?.stage
                            let bar = BarMark(
                                x: .value("日期", entry.date, unit: .day),
                                y: .value("小时", seg.hours),
                                width: barMarkWidth
                            )
                            .foregroundStyle(by: .value("睡眠分期", seg.stage.zhLabel))
                            .cornerRadius(isTop ? 4 : 0)

                            if isTop && store.trendsRangeDays <= 7 {
                                bar.annotation(position: .top, spacing: 3) {
                                    Text(String(format: "%.1f", totalHours))
                                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                bar
                            }
                        }
                    }

                    RuleMark(y: .value("目标", targetHours))
                        .foregroundStyle(AppTheme.nutritionGreen)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                }
                .chartForegroundStyleScale([
                    SleepChartStage.deep.zhLabel: Self.sleepStageColor(.deep),
                    SleepChartStage.core.zhLabel: Self.sleepStageColor(.core),
                    SleepChartStage.rem.zhLabel: Self.sleepStageColor(.rem),
                    SleepChartStage.other.zhLabel: Self.sleepStageColor(.other),
                ])
                .chartLegend(.hidden)
                .chartXScale(domain: chartDateDomain)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                    }
                }
                .chartYScale(domain: 0...yMax)
                .frame(height: 175)

                // Color legend matching the stacked bars
                HStack(spacing: 12) {
                    ForEach(visibleStages, id: \.self) { stage in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Self.sleepStageColor(stage))
                                .frame(width: 8, height: 8)
                            Text(stage.zhLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }

                if let latest = store.latestSleepLog,
                   latest.deepMinutes != nil || latest.remMinutes != nil || latest.coreMinutes != nil {
                    let denom = max(1, latest.totalMinutes)
                    HStack(spacing: 10) {
                        Text("最近一晚：")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if let deep = latest.deepMinutes {
                            let pct = Int((Double(deep) / Double(denom) * 100.0).rounded())
                            Text("深睡 \(deep)m (\(pct)%)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Self.sleepStageColor(.deep))
                        }
                        if let core = latest.coreMinutes {
                            Text("核心 \(core)m")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let rem = latest.remMinutes {
                            Text("REM \(rem)m")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .pulseCard()
    }

    private static func sleepStageColor(_ stage: SleepChartStage) -> Color {
        switch stage {
        case .deep:
            return Color(red: 0.22, green: 0.21, blue: 0.72)
        case .core:
            return AppTheme.sleepIndigo
        case .rem:
            return Color(red: 0.34, green: 0.70, blue: 0.98)
        case .other:
            return AppTheme.sleepIndigo.opacity(0.42)
        }
    }

    private var workoutVolumeCard: some View {
        let volumeByDay: [(dateKey: String, date: Date, volumeKg: Double)] = {
            var sums: [String: Double] = [:]
            for sess in store.recentSessions {
                let key = DateKey.from(
                    Date(timeIntervalSince1970: Double(sess.startedAt) / 1000.0),
                    timeZone: store.statsTimeZone
                )
                sums[key, default: 0] += sess.totalVolumeKg
            }
            return sums.keys.sorted().compactMap { key in
                guard let d = dateFromKey(key) else { return nil }
                return (key, d, sums[key] ?? 0)
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("训练总容量趋势 (kg)", systemImage: "chart.bar.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Text("共 \(store.recentSessions.count) 次训练")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if volumeByDay.isEmpty {
                Text("当前时间范围内暂无力量训练记录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 16)
            } else {
                Chart(volumeByDay, id: \.dateKey) { entry in
                    BarMark(
                        x: .value("日期", entry.date, unit: .day),
                        y: .value("容量", entry.volumeKg),
                        width: barMarkWidth
                    )
                    .foregroundStyle(AppTheme.coralAccent.gradient)
                    .cornerRadius(4)
                }
                .chartXScale(domain: chartDateDomain)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                    }
                }
                .frame(height: 160)
            }
        }
        .pulseCard()
    }

    private var aiDigestCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("AI 趋势小结", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                if store.isAICoachReady {
                    Button {
                        Task { await generateDigest() }
                    } label: {
                        if isGeneratingDigest {
                            ProgressView()
                        } else {
                            Text(digest == nil ? "生成小结" : "重新生成")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(AppTheme.coralAccent.opacity(0.14))
                                .foregroundStyle(AppTheme.coralAccent)
                                .clipShape(Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isGeneratingDigest)
                } else if let onOpenSettings {
                    Button {
                        onOpenSettings()
                        Haptics.light()
                    } label: {
                        Text("去配置")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppTheme.coralAccent.opacity(0.14))
                            .foregroundStyle(AppTheme.coralAccent)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !store.isAICoachReady {
                Text("在「设置 → AI 教练」启用并填写个人接口后，可一键生成本周期的训练、睡眠与体重脱敏小结。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let digestError {
                Text(digestError)
                    .font(.caption)
                    .foregroundStyle(AppTheme.coralAccent)
            } else if let digest {
                Text(digest.headline)
                    .font(.subheadline.weight(.semibold))
                if !digest.highlights.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(digest.highlights, id: \.self) { item in
                            Label(item, systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(AppTheme.nutritionGreen)
                        }
                    }
                }
                if !digest.suggestions.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(digest.suggestions, id: \.self) { item in
                            Label(item, systemImage: "lightbulb.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("仅将本周期的脱敏统计汇总发送给你配置的模型接口，生成精简中文建议。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .pulseCard()
    }

    private func generateDigest() async {
        let config = AICoachConfigStore.load()
        let apiKey = AICoachKeychainStore.loadAPIKey()
        isGeneratingDigest = true
        digestError = nil
        defer { isGeneratingDigest = false }

        let totalVolume = store.recentSessions.reduce(0.0) { $0 + $1.totalVolumeKg }
        let sleepValues = store.sleepTrendLogs.map(\.totalMinutes)
        let avgSleep: Int? = sleepValues.isEmpty ? nil : Int((Double(sleepValues.reduce(0, +)) / Double(sleepValues.count)).rounded())
        let deepPairs = store.sleepTrendLogs.compactMap { m -> (Int, Int)? in
            guard m.totalMinutes > 0, let d = m.deepMinutes else { return nil }
            return (m.totalMinutes, d)
        }
        let deepPct: Int? = {
            guard !deepPairs.isEmpty else { return nil }
            let totalT = deepPairs.reduce(0) { $0 + $1.0 }
            let totalD = deepPairs.reduce(0) { $0 + $1.1 }
            guard totalT > 0 else { return nil }
            return Int((Double(totalD) / Double(totalT) * 100.0).rounded())
        }()

        let weights = store.weightTrendPoints.map(\.weightKg)
        let latestWeight = weights.last
        let weightDelta: Double? = (weights.count >= 2) ? (weights.last! - weights.first!) : nil
        let bmiSummary: String? = {
            guard let w = latestWeight,
                  let h = store.userProfile.heightCm,
                  let bmi = BodyMetricsCalculator.bmi(weightKg: w, heightCm: h) else {
                return nil
            }
            return String(format: "%.1f（%@）", bmi.value, bmi.category.zhLabel)
        }()

        let activeMuscles = MuscleGroup.allCases
            .compactMap { m -> String? in
                guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                return "\(m.zhName)\(String(format: "%.1f", s.effectiveSets))组"
            }
            .joined(separator: "、")

        let input = AICoachWeeklyDigestInput(
            rangeDays: store.trendsRangeDays,
            workoutSessionCount: store.recentSessions.count,
            totalVolumeKg: totalVolume,
            averageSleepMinutes: avgSleep,
            deepSleepPercent: deepPct,
            latestWeightKg: latestWeight,
            weightDeltaKg: weightDelta,
            bmiSummary: bmiSummary,
            dailyKcalTarget: store.userProfile.dailyKcalTarget,
            activeMusclesSummary: activeMuscles.isEmpty ? "暂无" : activeMuscles
        )

        do {
            let client = OpenAICompatibleAICoachClient()
            digest = try await client.generateWeeklyDigest(config: config, apiKey: apiKey, input: input)
            Haptics.success()
        } catch {
            digestError = error.localizedDescription
        }
    }
}
