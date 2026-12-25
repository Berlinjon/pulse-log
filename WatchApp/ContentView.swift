import SwiftUI
import CoreDomain

private let coralAccent = Color(red: 1.0, green: 0.30, blue: 0.31)
private let waterBlue = Color(red: 0.14, green: 0.62, blue: 0.96)
private let greenDone = Color(red: 0.18, green: 0.76, blue: 0.45)

struct ContentView: View {
    @Bindable var manager: WatchSessionManager

    var body: some View {
        TabView {
            todaySummaryPage
            workoutRemotePage
            quickWaterPage
        }
        .tabViewStyle(.verticalPage)
        .onAppear {
            manager.requestRefresh()
        }
    }

    // MARK: - Page 1: Today Summary

    private var todaySummaryPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text("Pulse Log")
                        .font(.caption2.bold())
                        .foregroundStyle(coralAccent)
                    Spacer()
                    Image(systemName: manager.isPhoneReachable ? "iphone.radiowaves.left.and.right" : "iphone.slash")
                        .font(.caption2)
                        .foregroundStyle(manager.isPhoneReachable ? greenDone : .secondary)
                }

                if let snap = manager.snapshot {
                    VStack(spacing: 2) {
                        Text("\(snap.todayKcalRemaining)")
                            .font(.system(.title2, design: .rounded).bold().monospacedDigit())
                            .foregroundStyle(snap.todayKcalRemaining >= 0 ? .primary : coralAccent)
                        Text("剩余 kcal / 目标 \(snap.todayKcalTarget)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Label("\(snap.todayWaterMl)ml", systemImage: "drop.fill")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(waterBlue)
                        Label("\(snap.streakDays)天", systemImage: "flame.fill")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(coralAccent)
                    }
                    .padding(.top, 2)

                    if let w = snap.activeWorkout {
                        Text("训练中：\(w.completedSetsCount)/\(w.totalSetsCount) 组")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(coralAccent.opacity(0.22))
                            .foregroundStyle(coralAccent)
                            .clipShape(Capsule())
                    }
                } else {
                    ProgressView()
                        .padding(.vertical, 6)
                    Text("请在 iPhone 打开 Pulse Log 同步")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button("刷新") {
                    manager.requestRefresh()
                }
                .font(.caption2)
                .buttonStyle(.bordered)
                .padding(.top, 2)
            }
            .padding(.horizontal, 6)
        }
    }

    // MARK: - Page 2: Workout Remote Control

    private var workoutRemotePage: some View {
        ScrollView {
            VStack(spacing: 8) {
                if manager.localRestRemainingSec > 0 {
                    VStack(spacing: 4) {
                        Text("组间休息")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("\(manager.localRestRemainingSec)s")
                            .font(.system(.title, design: .rounded).bold().monospacedDigit())
                            .foregroundStyle(coralAccent)
                        HStack(spacing: 6) {
                            Button("-15") { manager.adjustRestTimer(deltaSec: -15) }
                                .font(.caption2)
                            Button("+15") { manager.adjustRestTimer(deltaSec: 15) }
                                .font(.caption2)
                            Button("跳过") { manager.skipRestTimer() }
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if let workout = manager.snapshot?.activeWorkout {
                    VStack(spacing: 4) {
                        Text(workout.activeExerciseNameZh ?? workout.sessionTitle)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)

                        Text("已完成 \(workout.completedSetsCount) / \(workout.totalSetsCount) 组")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)

                        if let nextLabel = workout.nextSetLabel, workout.nextSetId != nil {
                            Text(nextLabel)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(coralAccent)
                                .multilineTextAlignment(.center)

                            Button {
                                manager.completeNextSet()
                            } label: {
                                Label("完成这一组", systemImage: "checkmark.circle.fill")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                            }
                            .tint(coralAccent)
                            .buttonStyle(.borderedProminent)
                        } else {
                            Label("全部组已完成", systemImage: "trophy.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(greenDone)
                                .padding(.top, 4)
                        }
                    }
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "dumbbell.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("当前无进行中训练")
                            .font(.caption.weight(.medium))
                        Text("在 iPhone 点「开练」后，这里自动变身遥控器。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    // MARK: - Page 3: Quick Water

    private var quickWaterPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "drop.fill")
                    .font(.title3)
                    .foregroundStyle(waterBlue)

                if let snap = manager.snapshot {
                    Text("\(snap.todayWaterMl) / \(snap.todayWaterTargetMl) ml")
                        .font(.caption.bold().monospacedDigit())
                } else {
                    Text("饮水记录")
                        .font(.caption.bold())
                }

                HStack(spacing: 6) {
                    Button("+250") { manager.addWater(250) }
                        .tint(waterBlue)
                        .buttonStyle(.borderedProminent)
                    Button("+500") { manager.addWater(500) }
                        .tint(waterBlue)
                        .buttonStyle(.bordered)
                }

                Button("撤销上一杯") {
                    manager.undoLastWater()
                }
                .font(.caption2)
                .buttonStyle(.bordered)

                if let banner = manager.statusBanner {
                    Text(banner)
                        .font(.system(size: 10))
                        .foregroundStyle(greenDone)
                }
            }
            .padding(.horizontal, 6)
        }
    }
}
