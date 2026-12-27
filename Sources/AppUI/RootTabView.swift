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
                    onOpenSettings: { showSettings = true }
                )
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
            }
            .tabItem {
                Label(L10n.t("tab.today"), systemImage: "sun.max.fill")
            }
            .tag(Tab.dashboard)

            NavigationStack {
                WorkoutTabView(store: store)
                    .navigationTitle(L10n.t("tab.workout"))
                    .toolbar { settingsToolbarItem }
            }
            .tabItem {
                Label(L10n.t("tab.workout"), systemImage: "dumbbell.fill")
            }
            .tag(Tab.workout)

            NavigationStack {
                NutritionView(store: store)
                    .navigationTitle(L10n.t("tab.nutrition"))
                    .toolbar { settingsToolbarItem }
            }
            .tabItem {
                Label(L10n.t("tab.nutrition"), systemImage: "fork.knife")
            }
            .tag(Tab.nutrition)

            NavigationStack {
                TrendsView(store: store)
                    .navigationTitle(L10n.t("tab.trends"))
                    .toolbar { settingsToolbarItem }
            }
            .tabItem {
                Label(L10n.t("tab.trends"), systemImage: "chart.xyaxis.line")
            }
            .tag(Tab.trends)
        }
        .tint(AppTheme.coralAccent)
        .sheet(isPresented: $showSettings) {
            SettingsView(store: store)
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
    private var settingsToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
