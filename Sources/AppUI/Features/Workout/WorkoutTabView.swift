import SwiftUI
import CoreDomain

public struct WorkoutTabView: View {
    @Bindable public var store: AppStore

    enum SubTab: String, CaseIterable {
        case plans = "我的计划"
        case library = "697 动作库"
    }

    @State private var subTab: SubTab = .plans
    @State private var showTemplateEditor = false
    @State private var showAICoachSheet = false
    @State private var aiCoachEnabled = AICoachConfigStore.load().isEnabled

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 10) {
            Picker("训练视图", selection: $subTab) {
                ForEach(SubTab.allCases, id: \.self) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            switch subTab {
            case .plans:
                plansView
            case .library:
                ExerciseLibraryView(store: store, onSelectForActiveSession: nil)
            }
        }
        .background(AppTheme.pageBackground)
        .onAppear {
            aiCoachEnabled = AICoachConfigStore.load().isEnabled
        }
        .sheet(isPresented: $showTemplateEditor) {
            TemplateEditorSheet(store: store)
        }
        .sheet(isPresented: $showAICoachSheet) {
            AICoachWorkoutSheet(store: store)
        }
    }

    private var plansView: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let active = store.activeSession {
                    Button {
                        store.isShowingActiveWorkout = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("继续训练：\(active.title)")
                                    .font(.headline)
                                Text("点击返回实时组数记录")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                        }
                        .padding(16)
                        .background(AppTheme.coralAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 12) {
                    Button {
                        try? store.startBlankWorkout()
                    } label: {
                        Label("开始空训练", systemImage: "bolt.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        showTemplateEditor = true
                    } label: {
                        Label("新建计划", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.cardBackground)
                            .foregroundStyle(AppTheme.coralAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if aiCoachEnabled {
                    Button {
                        showAICoachSheet = true
                    } label: {
                        Label("AI 智能生成训练计划草稿", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(AppTheme.coralAccent.opacity(0.12))
                            .foregroundStyle(AppTheme.coralAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(store.templates, id: \.0.id) { template, items in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(template.name)
                                        .font(.headline)
                                    if template.isStarter {
                                        Text("内置")
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.coralAccent.opacity(0.14))
                                            .foregroundStyle(AppTheme.coralAccent)
                                            .clipShape(Capsule())
                                    }
                                }
                                if let notes = template.notes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("开练") {
                                try? store.startWorkout(from: template, items: items)
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }

                        Text("\(items.count) 个动作")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .pulseCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}
