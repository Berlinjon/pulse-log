import SwiftUI

public struct RootTabView: View {
    @Bindable public var store: AppStore

    public enum Tab: Int, Hashable {
        case dashboard = 0
        case workout = 1
        case nutrition = 2
        case trends = 3
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: Tab = .dashboard
    @State private var showSettings = false
    @State private var aiCoachSheetMode: AICoachWorkoutSheet.Mode?
    @State private var openSettingsAfterAICoachDismiss = false

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                DashboardView(
                    store: store,
                    onSwitchToNutrition: { selectedTab = .nutrition },
                    onSwitchToWorkout: { selectedTab = .workout },
                    onOpenSettings: { showSettings = true },
                    onOpenAICoach: { aiCoachSheetMode = .chat }
                )
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
            }
            .tabItem {
                Label("今日", systemImage: "sun.max.fill")
            }
            .tag(Tab.dashboard)

            NavigationStack {
                WorkoutTabView(
                    store: store,
                    onOpenAICoachPlan: { aiCoachSheetMode = .plan }
                )
                    .navigationTitle("训练")
                    .toolbar { topBarItems }
            }
            .tabItem {
                Label("训练", systemImage: "dumbbell.fill")
            }
            .tag(Tab.workout)

            NavigationStack {
                NutritionView(store: store)
                    .navigationTitle("饮食")
                    .toolbar { topBarItems }
            }
            .tabItem {
                Label("饮食", systemImage: "fork.knife")
            }
            .tag(Tab.nutrition)

            NavigationStack {
                TrendsView(
                    store: store,
                    onOpenSettings: { showSettings = true }
                )
                    .navigationTitle("趋势")
                    .toolbar { topBarItems }
            }
            .tabItem {
                Label("趋势", systemImage: "chart.xyaxis.line")
            }
            .tag(Tab.trends)
        }
        .tint(AppTheme.coralAccent)
        .sheet(isPresented: $showSettings) {
            SettingsView(store: store)
        }
        .sheet(item: $aiCoachSheetMode, onDismiss: {
            if openSettingsAfterAICoachDismiss {
                openSettingsAfterAICoachDismiss = false
                showSettings = true
            }
        }) { mode in
            AICoachWorkoutSheet(
                store: store,
                initialMode: mode,
                onOpenSettings: {
                    openSettingsAfterAICoachDismiss = true
                    aiCoachSheetMode = nil
                }
            )
        }
        .sheet(item: $store.lastCompletedSummary) { summary in
            WorkoutSummarySheet(summary: summary, muscleMap: store.muscleMap)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.refreshRestTimerFromClock()
                Task { await store.refreshPedometerIfAvailable() }
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $store.isShowingActiveWorkout) {
            ActiveWorkoutView(store: store)
        }
        #else
        .sheet(isPresented: $store.isShowingActiveWorkout) {
            ActiveWorkoutView(store: store)
        }
        #endif
    }

    @ToolbarContentBuilder
    private var topBarItems: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            HStack(spacing: 12) {
                Button {
                    aiCoachSheetMode = .chat
                    Haptics.light()
                } label: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(store.isAICoachReady ? AppTheme.coralAccent : .secondary)
                }
                .accessibilityLabel("AI 教练")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("设置")
            }
        }
    }
}
