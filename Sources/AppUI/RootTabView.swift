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
                Label("今日", systemImage: "sun.max.fill")
            }
            .tag(Tab.dashboard)

            NavigationStack {
                WorkoutTabView(store: store)
                    .navigationTitle("训练")
                    .toolbar { settingsToolbarItem }
            }
            .tabItem {
                Label("训练", systemImage: "dumbbell.fill")
            }
            .tag(Tab.workout)

            NavigationStack {
                NutritionView(store: store)
                    .navigationTitle("饮食")
                    .toolbar { settingsToolbarItem }
            }
            .tabItem {
                Label("饮食", systemImage: "fork.knife")
            }
            .tag(Tab.nutrition)

            NavigationStack {
                TrendsView(store: store)
                    .navigationTitle("趋势")
                    .toolbar { settingsToolbarItem }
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
