import SwiftUI
import Charts
import CoreDomain

public struct TrendsView: View {
    @Bindable public var store: AppStore
    @State private var aiCoachEnabled = AICoachConfigStore.load().isEnabled
    @State private var isGeneratingDigest = false
    @State private var digest: AICoachWeeklyDigest?
    @State private var digestError: String?

    public init(store: AppStore) {
        self.store = store
    }

    private var gregorianCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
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
                Picker(L10n.t("trends.range.picker"), selection: $store.trendsRangeDays) {
                    Text(L10n.f("trends.range.days", 7)).tag(7)
                    Text(L10n.f("trends.range.days", 30)).tag(30)
                    Text(L10n.f("trends.range.days", 90)).tag(90)
                }
                .pickerStyle(.segmented)
                .onChange(of: store.trendsRangeDays) { _, _ in
                    try? store.reloadTrends()
                }

                muscleHeatmapCard
                weightTrendCard
                sleepTrendCard
                workoutVolumeCard
                if aiCoachEnabled {
                    aiDigestCard
                }
            }
            .padding(16)
        }
        .background(AppTheme.pageBackground)
        .onAppear {
            aiCoachEnabled = AICoachConfigStore.load().isEnabled
        }
    }

    private var muscleHeatmapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L10n.t("trends.heatmap.title"), systemImage: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Text(L10n.t("trends.heatmap.weight_hint"))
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
                Text(L10n.t("trends.heatmap.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 8)], spacing: 8) {
                    ForEach(activeMuscles.prefix(8), id: \.muscle) { score in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(AppTheme.heatColor(level: score.heatLevel))
                                .frame(width: 8, height: 8)
                            Text(score.muscle.localizedName())
                                .font(.caption)
                            Spacer()
                            Text(L10n.f("trends.sets_decimal", score.effectiveSets))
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
                Label(L10n.t("trends.weight.title"), systemImage: "scalemass.fill")
                    .font(.headline)
                Spacer()
                Text(L10n.t("trends.weight.ma7_hint"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let bmi = store.latestBMI {
                HStack(spacing: 8) {
                    Text(L10n.t("trends.weight.current_bmi"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(bmi.formattedValue)
                        .font(.subheadline.bold().monospacedDigit())
                    BMIStatusPill(category: bmi.category)
                    Spacer()
                    if let targetBMI = store.targetBMI {
                        Text(L10n.f("trends.weight.target_bmi", targetBMI.formattedValue))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.t("trends.weight.normal_bmi_range"))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if store.latestWeightKg != nil {
                Text(L10n.t("trends.weight.bmi_missing_height"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            let datedWeights: [(date: Date, point: WeightTrendPoint)] = store.weightTrendPoints.compactMap { pt in
                guard let d = dateFromKey(pt.dateKey) else { return nil }
                return (d, pt)
            }

            if datedWeights.isEmpty {
                Text(L10n.t("trends.weight.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                Chart {
                    ForEach(datedWeights, id: \.point.dateKey) { entry in
                        if datedWeights.count == 1 {
                            PointMark(
                                x: .value(L10n.t("chart.axis.date"), entry.date),
                                y: .value(L10n.t("chart.axis.weight"), entry.point.weightKg)
                            )
                            .foregroundStyle(AppTheme.coralAccent)
                            .symbolSize(60)
                        } else {
                            LineMark(
                                x: .value(L10n.t("chart.axis.date"), entry.date),
                                y: .value(L10n.t("chart.axis.weight"), entry.point.weightKg),
                                series: .value(L10n.t("chart.axis.series"), L10n.t("chart.series.daily_weight"))
                            )
                            .foregroundStyle(AppTheme.waterBlue.opacity(0.6))
                            .symbol(Circle())

                            LineMark(
                                x: .value(L10n.t("chart.axis.date"), entry.date),
                                y: .value(L10n.t("chart.series.ma7"), entry.point.movingAverage7dKg),
                                series: .value(L10n.t("chart.axis.series"), L10n.t("chart.series.ma7"))
                            )
                            .foregroundStyle(AppTheme.coralAccent)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }

                    if let target = store.userProfile.targetWeightKg {
                        RuleMark(y: .value(L10n.t("chart.series.target_weight"), target))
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
                Label(L10n.t("trends.sleep.title"), systemImage: "moon.zzz.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.sleepIndigo)
                Spacer()
                Text(L10n.f("trends.sleep.target_hours", targetHours))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if datedSleeps.isEmpty {
                Text(L10n.t("trends.sleep.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                HStack(spacing: 10) {
                    Text(L10n.t("trends.sleep.period_avg"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(avgMinutes / 60)h \(avgMinutes % 60)m")
                        .font(.subheadline.bold().monospacedDigit())
                    Spacer()
                    Text(L10n.f("trends.sleep.goal_met_nights", metTargetCount, datedSleeps.count))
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
                                x: .value(L10n.t("chart.axis.date"), entry.date, unit: .day),
                                y: .value(L10n.t("chart.axis.hours"), seg.hours),
                                width: barMarkWidth
                            )
                            .foregroundStyle(by: .value(L10n.t("chart.axis.sleep_stage"), seg.stage.localizedLabel()))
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

                    RuleMark(y: .value(L10n.t("chart.axis.target"), targetHours))
                        .foregroundStyle(AppTheme.nutritionGreen)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                }
                .chartForegroundStyleScale([
                    SleepChartStage.deep.localizedLabel(): Self.sleepStageColor(.deep),
                    SleepChartStage.core.localizedLabel(): Self.sleepStageColor(.core),
                    SleepChartStage.rem.localizedLabel(): Self.sleepStageColor(.rem),
                    SleepChartStage.other.localizedLabel(): Self.sleepStageColor(.other),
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
                            Text(stage.localizedLabel())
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
                        Text(L10n.t("trends.sleep.last_night_prefix"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if let deep = latest.deepMinutes {
                            let pct = Int((Double(deep) / Double(denom) * 100.0).rounded())
                            Text(L10n.f("trends.sleep.deep_value", deep, pct))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Self.sleepStageColor(.deep))
                        }
                        if let core = latest.coreMinutes {
                            Text(L10n.f("trends.sleep.core_value", core))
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
                let key = DateKey.from(Date(timeIntervalSince1970: Double(sess.startedAt) / 1000.0))
                sums[key, default: 0] += sess.totalVolumeKg
            }
            return sums.keys.sorted().compactMap { key in
                guard let d = dateFromKey(key) else { return nil }
                return (key, d, sums[key] ?? 0)
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.t("trends.volume.title"), systemImage: "chart.bar.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Text(L10n.f("trends.volume.session_count", store.recentSessions.count))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if volumeByDay.isEmpty {
                Text(L10n.t("trends.volume.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 16)
            } else {
                Chart(volumeByDay, id: \.dateKey) { entry in
                    BarMark(
                        x: .value(L10n.t("chart.axis.date"), entry.date, unit: .day),
                        y: .value(L10n.t("chart.axis.volume"), entry.volumeKg),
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
                Label(L10n.t("trends.ai.title"), systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Button {
                    Task { await generateDigest() }
                } label: {
                    if isGeneratingDigest {
                        ProgressView()
                    } else {
                        Text(digest == nil ? L10n.t("trends.ai.generate") : L10n.t("trends.ai.regenerate"))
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
            }

            if let digestError {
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
                Text(L10n.t("trends.ai.privacy_note"))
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
            return L10n.f("trends.bmi_summary_format", bmi.value, bmi.category.localizedLabel())
        }()

        let sep = L10n.t("common.list_separator")
        let activeMuscles = MuscleGroup.allCases
            .compactMap { m -> String? in
                guard let s = store.sevenDayHeatmap[m], s.effectiveSets > 0 else { return nil }
                return L10n.f("trends.muscle_sets_item", m.localizedName(), s.effectiveSets)
            }
            .joined(separator: sep)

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
            activeMusclesSummary: activeMuscles.isEmpty ? L10n.t("common.none") : activeMuscles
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
