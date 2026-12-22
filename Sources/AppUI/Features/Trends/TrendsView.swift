import SwiftUI
import Charts
import CoreDomain

public struct TrendsView: View {
    @Bindable public var store: AppStore

    public init(store: AppStore) {
        self.store = store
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

            if store.weightTrendPoints.isEmpty {
                Text("暂无体重记录，可在首页手动补录或连接 Apple Health 同步。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                Chart {
                    ForEach(store.weightTrendPoints, id: \.dateKey) { point in
                        LineMark(
                            x: .value("日期", point.dateKey),
                            y: .value("体重", point.weightKg),
                            series: .value("类型", "每日体重")
                        )
                        .foregroundStyle(AppTheme.waterBlue.opacity(0.6))
                        .symbol(Circle())

                        LineMark(
                            x: .value("日期", point.dateKey),
                            y: .value("7日均线", point.movingAverage7dKg),
                            series: .value("类型", "7日均线")
                        )
                        .foregroundStyle(AppTheme.coralAccent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    }

                    if let target = store.userProfile.targetWeightKg {
                        RuleMark(y: .value("目标体重", target))
                            .foregroundStyle(AppTheme.nutritionGreen)
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 180)
            }
        }
        .pulseCard()
    }

    private var sleepTrendCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("睡眠时长 (小时)", systemImage: "moon.zzz.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.sleepIndigo)
                Spacer()
                Text(String(format: "目标 %.1fh", Double(store.userProfile.dailySleepMinTarget) / 60.0))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if store.sleepTrendLogs.isEmpty {
                Text("暂无睡眠记录，支持 Apple Health 自动聚合或手动补录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                Chart {
                    ForEach(store.sleepTrendLogs) { log in
                        BarMark(
                            x: .value("日期", log.dateKey),
                            y: .value("小时", Double(log.totalMinutes) / 60.0)
                        )
                        .foregroundStyle(AppTheme.sleepIndigo.gradient)
                        .cornerRadius(4)
                    }

                    RuleMark(y: .value("目标", Double(store.userProfile.dailySleepMinTarget) / 60.0))
                        .foregroundStyle(AppTheme.nutritionGreen)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                }
                .frame(height: 170)

                if let latest = store.latestSleepLog,
                   latest.deepMinutes != nil || latest.remMinutes != nil || latest.coreMinutes != nil {
                    HStack(spacing: 12) {
                        if let deep = latest.deepMinutes {
                            Text("深睡 \(deep)m").font(.caption2).foregroundStyle(.secondary)
                        }
                        if let rem = latest.remMinutes {
                            Text("REM \(rem)m").font(.caption2).foregroundStyle(.secondary)
                        }
                        if let core = latest.coreMinutes {
                            Text("核心 \(core)m").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .pulseCard()
    }

    private var workoutVolumeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("训练总容量趋势 (kg)", systemImage: "chart.bar.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Text("共 \(store.recentSessions.count) 次训练")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if store.recentSessions.isEmpty {
                Text("当前时间范围内暂无力量训练记录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 16)
            } else {
                Chart(store.recentSessions.reversed()) { sess in
                    BarMark(
                        x: .value("训练", DateKey.from(Date(timeIntervalSince1970: Double(sess.startedAt) / 1000.0))),
                        y: .value("容量", sess.totalVolumeKg)
                    )
                    .foregroundStyle(AppTheme.coralAccent.gradient)
                    .cornerRadius(4)
                }
                .frame(height: 160)
            }
        }
        .pulseCard()
    }
}
