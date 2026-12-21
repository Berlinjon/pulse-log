# iOS 综合健康管理 App 设计文档（V1）

> **状态**：已完成内部架构审查，待用户审阅确认  
> **目标平台**：iOS 17.0+（纯原生 SwiftUI，面向 App Store 商业化上架，兼顾未来自建后端与 Android 扩展）  
> **数据底座**：Local-First 标准 SQLite（`GRDB.swift`，MIT 协议，零 CloudKit 绑定）  
> **动作库底座**：MoveKit 开源数据（CC BY 4.0）+ `muscle-map` 矢量路径（MIT 协议）  
> **交付节奏**：分两期交付（Phase 1 纯 Swift 核心层本机实测跑通；Phase 2 安装 Xcode 后构建 iOS 界面与 HealthKit 并模拟器联调）

---

## 1. 产品意图与背景（Intent & Why）

从零构建一款**面向未来商业化、架构干净、体验现代**的纯 iOS 原生综合健康管理 App，灵感来源于开源 3D 健身动作库 **MoveKit**（697 个动作、16 块标准肌群、29 种器械、简体中文支持与发力肌群高亮演示）以及 GitHub 上优秀的开源健身/营养项目（Skulpt、Flex、OpenNutriTracker、wger、Gym-Boss）。

核心洞察与约束：
1. **零版权隐患的动作资产底座**：MoveKit `data/exercises.json`、`data/i18n/zh-CN.json`（含 697 条中文名称、别名与中文简介 `description`）及 `data/taxonomies.json` 均为 **CC BY 4.0** 协议，可合法用于商业 App（仅需署名）；配合 **MIT 协议**的 `movekit-dev/muscle-map` 16 肌群正反面矢量路径，可以零成本合法实现高辨识度的“红色高亮发力肌群 + 7 日肌群疲劳热力图”。
2. **避免协议传染与平台锁死**：Skulpt/OpenNutriTracker/wger 为 GPL/AGPL 协议，不可闭源照搬代码；同时后期计划转向自建后端甚至扩展 Android，因此第一版**绝不绑定苹果私有 CloudKit / SwiftData**，改用标准 **Local-First SQLite (`GRDB.swift`)**，让未来迁移自建后端与复用 Android 数据库最平滑。
3. **贴合当前开发环境的分期交付**：本机为 macOS 26.6.2 (Apple Silicon)，已安装 Swift 6.3.3 Command Line Tools，尚未安装 `Xcode.app`。通过将业务逻辑、SQLite 仓储、MoveKit 导入检索与矢量路径解析全部拆为无 iOS SDK 依赖的纯 Swift Package，**Phase 1** 可立刻在本机实现并 100% 跑通 `swift test`；待 Xcode 安装完成后，**Phase 2** 无缝接入 `HealthBridge` 与 `AppUI` 并在 iOS 模拟器编译联调。

---

## 2. 目标、非目标与反目标（Goals, Non-Goals, Anti-Goals）

### Goals（V1 必须达成）
- **四大健康闭环一体化**：健身训练（697 中文动作库 + 计划 + 实时记录 + 组间计时）、轻量饮水打卡、轻量饮食热量/三大营养素记录、体重与睡眠趋势分析。
- **Local-First 标准 SQLite**：所有业务数据落在标准关系型 `.sqlite` 数据库，具备 UUID 主键、时间戳、软删除墓碑与同步状态字段，零网络 100% 离线可用。
- **严格商业化合规**：仅打包 CC BY 4.0 数据与 MIT 代码/矢量图；Release 构建彻底剥离 `previews.movekit.com` 水印媒体 URL，不含未授权的 MoveKit 官网付费指导文案；设置页展示标准署名。
- **克制、可靠的 Apple Health 协同**：自动同步 Apple Health 体重与睡眠进入本地 SQLite；训练、饮水、体重支持写回 Apple Health；**每日热量目标保持固定（不“吃回运动热量”）**；Apple Health 外部运动（如手表跑步）仅作被动展示参考，不混入力量训练容量统计。

### Non-Goals（V1 明确不做，留好扩展口）
- 不做自建云端服务器、用户账号登录与多端同步（预留 `SyncEngineProtocol` 与同步字段，V2 接入）。
- 不做复杂饮食菜谱编辑器、条码扫描或 AI 拍照识图（预留 `FoodLookupProvider` 协议）。
- 不做社区、排行榜、好友分享流。
- 不做 WidgetKit 桌面小组件、Live Activities 灵动岛、Apple Watch 独立端（预留 App Group 共享路径配置，V1.1 扩展）。
- 不做付费墙上线（预留 `EntitlementProvider` 协议，后期接 StoreKit 2）。
- V1 UI 仅支持公制（`kg / cm / ml / kcal`），数据库保留 `unit_system` 字段，英制 UI 切换留作 V1.1 国际化开启。

### Anti-Goals（即使功能跑通也算失败的情况）
- 禁止使用 SwiftData / CloudKit 私有存储格式导致未来迁移自建后端或 Android 困难。
- 禁止 Release 包出现 `previews.movekit.com` 水印视频或未授权商业文案。
- 饮水打卡超过 1 次点击、或记录训练组数需要跳页确认，视为体验失败。
- 用户拒绝 Apple Health 权限时，App 仍必须 100% 可手动记录体重、睡眠与训练，不可报错或阻断。

---

## 3. 方案对比与决策（Approaches）

| 方案 | 核心思路 | 权衡取舍 | 结论 |
| :--- | :--- | :--- | :--- |
| **方案 A（已选定）**：模块化 Local-First SQLite + 原生矢量肌肉图 + 媒体可插拔 | SwiftPM 多模块分层（`CoreDomain` / `LocalDatabase` / `MoveKitCatalog` / `HealthBridge` / `AppUI`）；GRDB 标准 SQLite；MIT 矢量肌肉图；分 Phase 1/2 交付 | 前期模块边界规划略多半天工作量，但商业化、自建后端迁移、Android 复用与无 Xcode 先行实测全面最优 | **采用** |
| **方案 B**：极简单体 MVP | 单一 SwiftUI Target，无模块拆分与肌肉图 | 上手快但丢掉核心视觉卖点，后期重构成本高 | 放弃 |
| **方案 C**：V1 一步到位（含灵动岛 + 桌面小组件） | 方案 A + WidgetKit + ActivityKit 多 Target | 成品感强，但工期约 1.8 倍且强依赖 Xcode 真机调试 | 延至 V1.1 |

---

## 4. 系统架构、分期边界与模块划分

### 分期交付策略（用户已确认：选 A）
- **Phase 1（当前环境立即可完成并 100% 实测）**：构建根 `Package.swift` 中的 3 个跨平台纯 Swift 模块——`CoreDomain`、`LocalDatabase`、`MoveKitCatalog`（含 MoveKit 697 动作离线数据 + `zh-CN.json` + 150+ 中文食物种子 + MIT `muscle-map` 矢量路径数据），编写完整单元测试并在本机执行 `swift test` 验证通过。
- **Phase 2（安装 Xcode.app 后立即推进）**：构建 iOS 专属模块 `HealthBridge`、`AppUI` 以及 `XcodeGen` (`project.yml`) iOS App 壳，接入 Swift Charts 与 HealthKit，通过 `xcodebuild` 编译并在 iOS 模拟器中完成全流程验证。

```mermaid
graph TD
    subgraph Phase2 ["Phase 2: iOS App (需 Xcode)"]
        App["VitalPulse iOS App 壳 (XcodeGen)"]
        UI["AppUI (SwiftUI + Swift Charts)"]
        Health["HealthBridge (HealthKit 适配器)"]
        App --> UI
        App --> Health
    end

    subgraph Phase1 ["Phase 1: 跨平台纯 Swift 核心 (本机 swift test 可测)"]
        Core["CoreDomain (模型 / 算法 / 协议)"]
        DB["LocalDatabase (GRDB.swift SQLite)"]
        Catalog["MoveKitCatalog (697中文动作 / FTS5 / MIT矢量肌肉图)"]
        DB --> Core
        Catalog --> Core
        Catalog --> DB
    end

    UI --> Core
    UI --> DB
    UI --> Catalog
    UI --> Health
    Health --> Core
    Health --> DB
```

### 模块职责清单
1. **`CoreDomain`（纯 Swift，零第三方依赖）**：
   - 全部领域实体与枚举（含 16 肌群枚举 `MuscleGroup`、4 种动作记录模式 `ExerciseTrackingType`）。
   - 纯函数算法引擎：
     - **训练指标（按记录模式适配）**：
       - `weighted_reps`（负重次数）：容量 `Volume = weight_kg × reps`，估算 1RM（Epley：`weight × (1 + reps / 30)`，reps = 1 时直接为 `weight`）；
       - `bodyweight_reps`（自重次数）：记录 `reps` + 可选负重 `weight_kg`，PR 按最高次数 / 最高附加重量统计；
       - `duration`（静态/计时，如平板支撑、拉伸）：记录 `duration_sec`，PR 按最长坚持秒数统计；
       - `cardio`（有氧）：记录 `duration_sec`（+ 可选 `distance_m`），PR 按最长时长/距离统计。
     - **7 日肌群疲劳热力图（跨全动作统一规则）**：按近 7 天已完成的**非热身组数**累计——每组为主练肌群记 `1.0` 权重、次练肌群记 `0.5` 权重，映射为 0–4 级热度色阶（覆盖全部 697 个动作，无论负重还是自重）。
     - **每日热量与三大营养素汇总** + **Mifflin-St Jeor BMR/TDEE 目标推荐算法**（固定每日摄入目标，不累加外部运动消耗）。
   - 扩展协议：`SyncEngineProtocol`、`HealthDataSourceProtocol`、`ExerciseMediaProvider`、`EntitlementProvider`、`FoodLookupProvider`。

2. **`LocalDatabase`（GRDB.swift，MIT 协议）**：
   - `DatabasePool`（WAL 模式 + 外键约束）与版本化 `DatabaseMigrator`。
   - 全量 Repository 实现 + `ValueObservation` 响应式订阅接口。
   - 统一软删除（写 `deleted_at`）、自动刷新 `updated_at` 与标记 `sync_status = 'pending'`。
   - **备份与恢复服务**：
     - `.sqlite` 文件：支持完整备份导出与**原子替换恢复**（恢复前校验 SQLite 完整性与 Schema 版本号，安全关闭并重建 `DatabasePool`）；
     - `.json` 文件：支持全量可读数据导出（便于迁移/归档；V1 不做本地 JSON 冲突合并，合并留给 V2 `SyncEngine`）。

3. **`MoveKitCatalog`（离线数据、FTS5 检索与原生肌肉图）**：
   - **合规资产清单（严格区分授权）**：
     - 随包打包 `movekit-dev/exercise-database` 的 `data/exercises.json`、`data/i18n/zh-CN.json`、`data/taxonomies.json`（均为 **CC BY 4.0**）。
     - 仅解析 CC BY 4.0 字段：`id`, `slug`, `name`, `aliases`, `primaryMuscles`, `secondaryMuscles`, `equipment`, `movementPattern`, `difficulty`, `met`, `mechanic`, `forceType`, `isUnilateral` 以及 `zh-CN.json` 中的中文 `name`、`aliases`、`description`。
     - **严禁打包与发布**：Release 构建导入时强制忽略 `poster` / `preview`（`previews.movekit.com` 水印链接），且不爬取/内置 MoveKit 官网付费指导文案。
   - **自动推断 `tracking_type`**：冷启动幂等导入 SQLite 时，根据 `equipment` 与 `movementPattern` 自动映射为 `weighted_reps` / `bodyweight_reps` / `duration` / `cardio`（允许用户自建动作自由指定）。
   - **FTS5 全文检索**：支持中文名、英文名、健身房俗称别名（`aliases`）瞬时模糊搜索 + 肌群/器械/难度组合筛选。
   - **原生 16 肌群矢量路径**：从 **MIT 协议**的 `movekit-dev/muscle-map/src/paths.ts` 提取正反面 16 肌群 SVG 路径，在 `MoveKitCatalog` 中以纯 Swift 归一化路径数据暴露，供 `AppUI` 渲染原生 SwiftUI `Shape`（支持点击筛选、红色主练/浅橙次练高亮、7 日热力图着色）。
   - **`ExerciseMediaProvider` 可插拔协议**：
     - Release 默认 `VectorAnatomyMediaProvider`（展示原生 16 肌群高亮图 + CC BY 4.0 中文简介，零版权风险）；
     - 预留 `BundledPackMediaProvider`（后期买断 MoveKit 无水印 MP4 包后一键开启本地循环播放）；
     - `DebugPreviewMediaProvider` 严格包裹在 `#if DEBUG` 编译宏内，Release 编译期物理移除。

4. **`HealthBridge`（Phase 2，Apple HealthKit 适配器）**：
   - **权限与降级**：按需请求读写权限；用户拒绝或未授权时所有调用安全降级为空操作，绝不阻断本地功能。
   - **体重与体脂同步**：通过 `HKAnchoredObjectQuery` 拉取并按 `(source, external_id)` 去重 `UPSERT` 到 `body_metrics`。
   - **睡眠聚合规则（解决跨午夜与多设备碎片问题）**：
     - 归属窗口为**前一日 18:00 至当日 18:00**，统一归属到醒来日期 `date_key`；
     - 合并重叠时间段时按数据源优先级去重：**Apple Watch > 第三方穿戴设备 > iPhone**；
     - 以 `("healthkit", "sleep-\(dateKey)")` 作为合成唯一键 `UPSERT` 到 `sleep_logs`，同时汇总 `total_minutes` 及 `deep / rem / core` 分期时长。
   - **外部运动（被动展示）**：拉取非本 App 写入的外部 `HKWorkout`（如 Apple Watch 跑步、骑行）存入独立轻表 `external_activities`，仅在今日/趋势页作被动打卡参考，**不混入 `workout_sessions` 力量吨位统计，不改变每日饮食热量目标**。
   - **防回环与本地编辑同步**：
     - 本 App 写入 HealthKit 的训练/饮水/体重记录会保存返回的 `HKObject.uuid` 到 `external_id`；
     - 拉取 HealthKit 样本时直接过滤 `sample.sourceRevision.source.bundleIdentifier == Bundle.main.bundleIdentifier`，杜绝自写自读死循环；
     - 用户在 App 内编辑或软删除已写回 HealthKit 的记录时，同步尝试删除（编辑则删除后重建）对应 `HKObject`（无写权限时静默跳过）。

5. **`AppUI`（Phase 2，SwiftUI + Swift Charts）**：
   - 底部 4 Tab 导航（`今日 / 训练 / 饮食 / 趋势`）+ 设置页。

---

## 5. Local-First SQLite 数据库设计

所有用户业务表统一包含同步基础字段：
`id TEXT PRIMARY KEY` (UUIDv4), `created_at INTEGER NOT NULL` (Unix ms), `updated_at INTEGER NOT NULL`, `deleted_at INTEGER NULL`, `sync_status TEXT NOT NULL DEFAULT 'pending'`。

```mermaid
erDiagram
    exercises ||--o{ workout_template_items : "referenced_by"
    workout_templates ||--o{ workout_template_items : "contains"
    workout_templates ||--o{ workout_sessions : "instantiates"
    workout_sessions ||--o{ workout_sets : "logs"
    exercises ||--o{ workout_sets : "performed_as"
    food_items ||--o{ meal_entries : "logged_in"

    user_profile {
        TEXT id PK
        TEXT biological_sex
        INTEGER birth_year
        REAL height_cm
        TEXT activity_level
        TEXT goal_type
        REAL target_weight_kg
        INTEGER daily_kcal_target
        INTEGER protein_target_g
        INTEGER carbs_target_g
        INTEGER fat_target_g
        INTEGER daily_water_ml_target
        INTEGER daily_sleep_min_target
        INTEGER default_rest_sec
        TEXT unit_system
        INTEGER onboarding_dismissed
    }

    exercises {
        TEXT id PK
        TEXT slug UK
        TEXT name_zh
        TEXT name_en
        TEXT aliases_text
        TEXT description_zh
        TEXT primary_muscles_json
        TEXT secondary_muscles_json
        TEXT equipment_json
        TEXT movement_pattern_json
        TEXT difficulty
        TEXT tracking_type
        REAL met
        INTEGER is_custom
    }

    workout_sessions {
        TEXT id PK
        TEXT template_id FK
        TEXT title
        INTEGER started_at
        INTEGER ended_at
        REAL total_volume_kg
        INTEGER estimated_kcal
        TEXT notes
        TEXT external_id
        TEXT sync_status
    }

    workout_sets {
        TEXT id PK
        TEXT session_id FK
        TEXT exercise_id FK
        INTEGER order_index
        INTEGER set_number
        TEXT set_type
        REAL weight_kg
        INTEGER reps
        INTEGER duration_sec
        REAL distance_m
        REAL rpe
        INTEGER is_completed
        TEXT sync_status
    }

    food_items {
        TEXT id PK
        TEXT name
        TEXT category
        REAL kcal_per_100g
        REAL protein_g
        REAL carbs_g
        REAL fat_g
        TEXT default_serving_label
        REAL default_serving_g
        INTEGER is_favorite
        INTEGER is_custom
    }

    meal_entries {
        TEXT id PK
        TEXT date_key
        TEXT meal_type
        TEXT food_item_id FK
        TEXT food_name_snapshot
        REAL serving_grams
        REAL kcal
        REAL protein_g
        REAL carbs_g
        REAL fat_g
        TEXT sync_status
    }

    water_logs {
        TEXT id PK
        TEXT date_key
        INTEGER amount_ml
        INTEGER logged_at
        TEXT external_id
        TEXT sync_status
    }

    body_metrics {
        TEXT id PK
        TEXT date_key
        TEXT metric_type
        REAL value
        TEXT unit
        TEXT source
        TEXT external_id
        TEXT sync_status
    }

    sleep_logs {
        TEXT id PK
        TEXT date_key
        INTEGER start_at
        INTEGER end_at
        INTEGER total_minutes
        INTEGER deep_minutes
        INTEGER rem_minutes
        INTEGER core_minutes
        TEXT source
        TEXT external_id
        TEXT sync_status
    }

    external_activities {
        TEXT id PK
        TEXT date_key
        TEXT activity_type
        INTEGER duration_sec
        INTEGER active_kcal
        REAL distance_m
        TEXT source
        TEXT external_id
        INTEGER started_at
    }
```

### 食物种子数据来源与合规性
- V1 随包内置一份 **150–200 种常见中式与健身基础食物** 的离线种子 JSON（米饭、面条、全麦面包、鸡胸肉、鸡蛋、牛肉、鱼虾、牛奶、豆浆、豆腐、常见绿叶菜与水果、蛋白粉等），营养素基准值采自 **USDA FoodData Central（CC0 公共领域）** 与公开通用基础营养成分常识，不抓取任何受版权保护的商业食物库，确保商业上架零风险。

---

## 6. 核心交互设计（4 Tab 蓝图）

- **首次启动（零阻断引导）**：直接进入 Tab 1，预置合理默认目标（2000 kcal / 2000 ml / 7.5h 睡眠）；顶部展示一张可关闭的**“30 秒定制你的热量目标 & 连接 Apple Health”**卡片，点开填写性别、出生年份、身高、当前体重、活动量与目标方向（减脂/维持/增肌），自动通过 Mifflin-St Jeor 算出推荐热量与三大营养素，并引导授权 HealthKit（随时可跳过，也可在设置页重算）。
- **Tab 1 今日概览**：
  - 固定热量目标环 + 蛋白/碳水/脂肪进度条；
  - **轻量饮水卡**：大号进度 + 一键 `+200ml / +250ml / +500ml` + 撤销按钮（单次点击完成 + 触觉反馈）；
  - 今日待练计划（或“继续未完成训练”横幅）；
  - 体重/昨晚睡眠速览卡 + 外部活动被动提示条（如有 Apple Watch 跑步等记录）。
- **Tab 2 健身训练**：
  - 预置 3 套中文训练模板（全身入门 / 上下肢分化 / 推拉腿）+ 自由建模板/空训练；
  - MoveKit 697 中文动作库：FTS5 中英文/俗称瞬时搜索 + **交互式正反面 16 肌群矢量过滤图** + 器械/难度筛选；
  - 活跃训练页：内联编辑重量/次数/时长（按 `tracking_type` 自动适配输入列），自动显示上次同动作参考值，支持组类型标记（`W/工作/D/F`），勾选完成自动启动顶部组间倒计时胶囊（`+15s / -15s / 跳过` + 本地通知）。
- **Tab 3 饮食与饮水（轻量级）**：
  - 按早/中/晚/加餐分组，支持切换历史日期；
  - 3 种极速录入：① **收藏单品**一键添加、② **“复制昨日/上次同餐”**一键复记整顿固定搭配（无需维护复杂菜谱表）、③ **内置中文食物库搜索**或**3 秒纯快速记热量**；
  - 下方附当日饮水明细流，支持左滑删除与自定义毫升数。
- **Tab 4 健康趋势（Swift Charts，7 / 30 / 90 天）**：
  - **7 日肌群训练热力图**（16 肌群正反面矢量图，按有效组数浅灰→深红着色）；
  - 体重曲线（含 7 日移动平均线与目标虚线）；
  - 睡眠时长柱状图（含目标线及深睡/REM/核心睡眠分期展开）；
  - 周训练总容量趋势与月度训练打卡日历。
- **设置与合规页**：目标与个人档案、HealthKit 权限诊断、`.sqlite` 完整备份/原子恢复 + `.json` 可读导出、CC BY 4.0（MoveKit）与 MIT 开源组件致谢页。

---

## 7. 系统默认决策汇总（供审阅核对）

以下 8 项为本设计中的工程/产品默认决策，如你有不同偏好可直接提出修改：
1. **暂定名称与视觉**：内部代号 `VitalPulse`（中文暂定 `轻练健康`）；Apple 原生极简健康风，支持深浅模式，主强调色采用活力珊瑚红（与发力肌群高亮一致）。
2. **最低系统版本**：iOS 17.0+；V1 UI 默认公制（`kg / ml / kcal`），数据库预留 `unit_system` 字段，英制切换留作 V1.1。
3. **动作记录模式与热力图统一算法**：自动从 MoveKit 映射 4 种记录模式（负重/自重/计时/有氧）；7 日肌群热力图统一按有效完成组数计分（主练 `1.0`、次练 `0.5`，排除热身组）。
4. **轻量“常用餐”实现方式**：不做多表菜谱编辑器，改为**收藏单个常用食物 + 一键“复制历史某顿餐”**，保持饮食表扁平轻量。
5. **饮食种子库来源**：基于 USDA FoodData Central (CC0) 与公开基础营养常识整理 150–200 种常见中式/健身食物离线 JSON，杜绝版权风险。
6. **HealthKit 睡眠归属与防回环**：18:00–次日 18:00 窗口归属到醒来日，按 Apple Watch > 第三方 > iPhone 去重合并；通过 `bundleIdentifier` 过滤自身写入防止死循环。
7. **备份/恢复语义**：`.sqlite` 支持完整原子替换恢复；`.json` 仅作可读导出归档，V1 不引入本地 JSON 冲突合并引擎。
8. **首次启动体验**：零阻断直接进首页 + 顶部可关闭的“30 秒定制目标 & 连接 Apple Health”卡片（Mifflin-St Jeor 自动算 TDEE）。

---

## 8. 留给实施阶段（Builder）自主决定的事项
- SwiftPM 模块内部目录与文件粒度划分；
- GRDB 具体 Record 编码风格、索引细节与迁移脚本编号；
- 单元测试夹具与 Mock 构造细节；
- SwiftUI 动效参数、间距与字号微调（遵循 Apple HIG）。
