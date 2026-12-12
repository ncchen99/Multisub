//
//  GeneralSettingsView.swift
//  MultiSub
//
//  Minimalist 一般設定:
//  - Conditional dismissible top banner when the Safari extension isn't enabled
//  - Card 1: 字幕偏好 (default mode, target language, vocab difficulty)
//  - Card 2: AI 引擎 (MultiSub 免費內建 AI hero + quota progress + test/refresh +
//            collapsed DisclosureGroup for BYOK API Key & local MLX models)
//  - Card 3: Collapsed DisclosureGroup for 快取與維護 (cache stats/clear + updates)
//

import AppKit
import SwiftUI

@MainActor
struct GeneralSettingsView: View {
    private enum PendingMemoryAction {
        case select(String)
        case download(String)

        var modelID: String {
            switch self {
            case .select(let id), .download(let id): return id
            }
        }
    }

    @Environment(ConfigStore.self) private var configStore
    @Environment(ModelDownloadManager.self) private var downloadManager
    @Environment(AppRouter.self) private var router
    #if !APP_STORE
    @Environment(UpdateChecker.self) private var updateChecker
    @Environment(UpdateDownloadManager.self) private var updateDownloadManager
    #endif

    // Safari extension banner
    @State private var extensionState: SafariExtensionState = .checking
    @State private var bannerDismissed = false
    @State private var safariOpenError: String?

    // Hosted AI & Engine status
    @State private var engineStatus: EngineStatus?
    @State private var quota: HostedQuota? = HostedLLM.readCachedQuota()
    @State private var refreshingQuota = false
    @State private var testingHosted = false
    @State private var hostedFeedback: String?
    @State private var hostedFeedbackIsError = false

    // Collapsible advanced sections
    @State private var showAdvancedEngine = false
    @State private var showCacheMaintenance = false
    @State private var showCacheDetailSheet = false

    // Local MLX model management (inside advanced engine disclosure)
    @State private var selectedModelID = ""
    @State private var extraModelEntries: [ModelCatalogEntry] = []
    @State private var diskSizes: [String: Int64] = [:]
    @State private var unfinishedSizes: [String: Int64] = [:]
    @State private var showsDownloadableModels = false
    @State private var loadedModelID: String?
    @State private var pendingMemoryAction: PendingMemoryAction?
    @State private var showForceConfirm = false
    @State private var deleteBlockedMessage = ""
    @State private var showDeleteBlocked = false
    @State private var idleUnloadMinutes = MultiSubConfig.defaultIdleUnloadMinutes

    // Cache maintenance summary (inside cache & maintenance disclosure)
    @State private var cacheEntries: [CacheEntry] = []
    @State private var cacheSyncedAt: Date?
    @State private var cacheNote: String?
    @State private var showClearAllCacheConfirm = false

    private var prefs: SharedPrefs { configStore.config.prefs ?? SharedPrefs() }
    private var mode: SubtitleMode { SubtitleMode(rawValue: prefs.effectiveMode) ?? .netflix }
    private var targetLang: String { prefs.effectiveTargetLang }
    private var level: String { prefs.effectiveAnnotateLevel }

    private var isHostedActive: Bool {
        (engineStatus?.active ?? "hosted") == "hosted"
    }

    var body: some View {
        Form {
            if !bannerDismissed && extensionState != .enabled && extensionState != .checking {
                safariBannerSection
            }

            subtitlePrefsSection
            aiEngineSection
            cacheMaintenanceSection
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showCacheDetailSheet) {
            VStack(spacing: 0) {
                HStack {
                    Text("快取明細")
                        .font(.headline)
                    Spacer()
                    Button("完成") {
                        showCacheDetailSheet = false
                        reloadCacheSummary()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding()
                Divider()
                CacheManagementView()
            }
            .frame(minWidth: 640, minHeight: 420)
        }
        .onChange(of: idleUnloadMinutes) { _, _ in commitIdleUnload() }
        .onChange(of: selectedModelID) { oldValue, newValue in handleModelSelection(oldValue: oldValue, newValue: newValue) }
        .onChange(of: configStore.config) { _, newValue in
            selectedModelID = newValue.modelID
            idleUnloadMinutes = newValue.idleUnloadMinutes
            Task { await refreshEngineStatus() }
        }
        .onChange(of: downloadManager.activeDownloadIDs) { _, _ in refreshDiskSizes() }
        .onChange(of: router.requestedExpandAdvancedEngine) { _, expand in
            if expand {
                showAdvancedEngine = true
                router.requestedExpandAdvancedEngine = false
            }
        }
        .onChange(of: router.requestedExpandCacheMaintenance) { _, expand in
            if expand {
                showCacheMaintenance = true
                router.requestedExpandCacheMaintenance = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                extensionState = await SafariExtensionState.fetch()
                quota = HostedLLM.readCachedQuota()
                await refreshEngineStatus()
                reloadCacheSummary()
            }
        }
        .task {
            selectedModelID = configStore.config.modelID
            idleUnloadMinutes = configStore.config.idleUnloadMinutes
            if router.requestedExpandAdvancedEngine {
                showAdvancedEngine = true
                router.requestedExpandAdvancedEngine = false
            }
            if router.requestedExpandCacheMaintenance {
                showCacheMaintenance = true
                router.requestedExpandCacheMaintenance = false
            }
            extensionState = await SafariExtensionState.fetch()
            await refreshEngineStatus()
            refreshAllModels()
            reloadCacheSummary()
            if downloadableEntries.contains(where: { downloadManager.downloads[$0.id] != nil }) {
                showsDownloadableModels = true
            }
            if quota == nil {
                await refreshQuotaFromServer()
            }
            while !Task.isCancelled {
                await refreshLoadedModelState()
                refreshDiskSizes()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    // MARK: - Conditional Safari Banner

    private var safariBannerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "safari")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("啟用 Safari 擴充功能即可在 Netflix 立即使用免費雙語字幕")
                            .font(.subheadline.weight(.semibold))
                        Text("在 Safari「設定 › 延伸功能」勾選 MultiSub，並在 Netflix 選擇「永遠允許」。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("前往 Safari 啟用") {
                        Task { safariOpenError = await SafariLauncher.openExtensionSettings() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button {
                        bannerDismissed = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("關閉提示")
                }
                if let guidance = safariOpenError ?? extensionState.guidance {
                    Text(guidance)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Card 1: 字幕偏好

    private var subtitlePrefsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Picker("預設模式", selection: modeBinding) {
                    Text("Netflix 雙語").tag(SubtitleMode.netflix)
                    Text("AI 翻譯").tag(SubtitleMode.translate)
                    Text("生字標註").tag(SubtitleMode.annotate)
                }
                .pickerStyle(.segmented)

                Text(mode.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("目標語言", selection: targetLangBinding) {
                ForEach(languageOptions) { option in
                    Text(option.label).tag(option.id)
                }
            }

            Picker("生字難度", selection: levelBinding) {
                ForEach(SubtitleChoices.levels) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("字幕偏好")
        } footer: {
            HStack {
                Text("看片時也能從 Safari 工具列的 MultiSub 圖示即時切換。")
                Spacer()
                Button("開啟 Netflix") { SafariLauncher.openNetflix() }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }

    // MARK: - Card 2: AI 引擎

    private var aiEngineSection: some View {
        Section {
            hostedHeroBlock

            DisclosureGroup("進階：自備 API Key 或本機模型", isExpanded: $showAdvancedEngine) {
                EngineSetupView()

                Divider()
                    .padding(.vertical, 4)

                localModelsSubgroup
            }
        } header: {
            Text("AI 引擎（預設：MultiSub 免費內建 AI）")
        }
        .alert(ModelMemoryAdvisor.confirmationTitle(sizeKnown: pendingSizeKnown), isPresented: $showForceConfirm) {
            Button(pendingIsDownload ? "仍要下載" : "仍要使用", role: .destructive) {
                switch pendingMemoryAction {
                case .select(let id): commitSelection(id)
                case .download(let id): downloadManager.start(modelID: id)
                case nil: break
                }
                pendingMemoryAction = nil
            }
            Button("取消", role: .cancel) { pendingMemoryAction = nil }
        } message: {
            Text(ModelMemoryAdvisor.confirmationMessage(sizeKnown: pendingSizeKnown))
        }
        .alert("無法刪除模型", isPresented: $showDeleteBlocked) {
            Button("好", role: .cancel) {}
        } message: {
            Text(deleteBlockedMessage)
        }
    }

    private var needsHostedConsent: Bool {
        !configStore.config.hasHostedConsent
            && (configStore.config.engine == .hosted || (configStore.config.engine == .auto && engineStatus?.active == nil))
    }

    /// H-3 / App Review 5.1.2(i): say what is sent where before the first
    /// request to the MultiSub server, and only start after the user agrees.
    private var hostedConsentBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("啟用免費內建 AI 前請先確認")
                .font(.subheadline.weight(.semibold))
            Text("翻譯時，正在播放影片的字幕文字、Netflix 影片編號與目標語言會傳送到 MultiSub 伺服器（Cloudflare），再交給 AI 供應商（Google Gemini，備援為 Anthropic Claude）產生翻譯。伺服器用這台 Mac 隨機產生的裝置代碼與加鹽雜湊後的 IP 計算每日額度；相同字幕的翻譯結果會以內容雜湊快取最多 30 天。不想傳送時，可改用本機模型或自己的 API Key。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("同意並啟用免費內建 AI") {
                acceptHostedConsent()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
    }

    private var hostedHeroBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            if needsHostedConsent {
                hostedConsentBox
            }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        StatusDot(
                            color: activeEngineColor,
                            text: activeEngineHeadline
                        )
                        .font(.headline)
                    }
                    if !isHostedActive {
                        Text("目前使用進階引擎；隨時可一鍵切回免費內建 AI。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if !isHostedActive {
                    Button("切回免費內建 AI") {
                        switchBackToHosted()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            // Daily free quota progress
            VStack(alignment: .leading, spacing: 6) {
                let limit = max(1, quota?.limit ?? 6)
                let remaining = max(0, min(limit, quota?.remaining ?? 6))
                let episodesLeft = quota?.episodesLeft ?? remaining
                let moviesLeft = quota?.moviesLeft ?? (remaining / 2)

                HStack {
                    Text("今日免費額度：剩餘 \(remaining) / \(limit) 點 · 可看 \(episodesLeft) 集影集 或 \(moviesLeft) 部電影")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }

                ProgressView(value: Double(remaining), total: Double(limit))
                    .tint(remaining == 0 ? .orange : .green)

                Text("影集 1 點 / 電影 2 點，同片當日不重複扣點，每日自動重置")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button("測試連線") {
                    runHostedTest()
                }
                .disabled(testingHosted)

                Button("更新額度") {
                    Task { await refreshQuotaFromServer() }
                }
                .disabled(refreshingQuota)

                if testingHosted || refreshingQuota {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            if let hostedFeedback {
                Text(hostedFeedback)
                    .font(.caption)
                    .foregroundStyle(hostedFeedbackIsError ? .red : .secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 4)
    }

    private var activeEngineColor: Color {
        guard let active = engineStatus?.active else { return .orange }
        if active == "hosted", let q = quota, q.remaining == 0 { return .orange }
        return .green
    }

    private var activeEngineHeadline: String {
        guard let status = engineStatus else { return "MultiSub 免費內建 AI" }
        switch status.active {
        case "hosted":
            return "MultiSub 免費內建 AI"
        case "cloud":
            return "\(status.providerName) · \(status.model)"
        case "local":
            return "本機模型 · \(ModelCatalog.displayName(for: status.localModelId))"
        default:
            return "AI 引擎尚未就緒"
        }
    }

    @ViewBuilder
    private var localModelsSubgroup: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("本機 MLX 模型管理")
                .font(.subheadline.weight(.semibold))
            Text("這台 Mac 有 \(ModelCatalog.formatBytes(Int64(ProcessInfo.processInfo.physicalMemory))) 記憶體，橘燈表示偏大，紅燈表示可能跑不動。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 2)

        if !downloadedEntries.isEmpty {
            Picker("選用本機模型", selection: $selectedModelID) {
                ForEach(downloadedEntries) { entry in
                    Text(rowLabel(for: entry)).tag(entry.id)
                }
            }
        }

        HStack {
            Button("在 Finder 中打開模型資料夾") { openModelsFolderInFinder() }
                .help("也可以自己把 MLX 格式的模型放進這個資料夾。")
            Button("重新整理", systemImage: "arrow.clockwise") { refreshAllModels() }
                .labelStyle(.iconOnly)
        }

        ForEach(sizeSorted(downloadedEntries)) { entry in
            modelRow(for: entry)
        }

        let downloadable = sizeSorted(downloadableEntries)
        if !downloadable.isEmpty {
            DisclosureGroup(downloadableTitle(downloadable), isExpanded: $showsDownloadableModels) {
                ForEach(downloadable) { entry in
                    modelRow(for: entry)
                }
            }
        }

        Stepper(value: $idleUnloadMinutes, in: 0...999) {
            TextField("本機模型閒置卸載（分鐘，0 為不卸載）", value: $idleUnloadMinutes, format: .number)
        }
    }

    // MARK: - Card 3: 快取與維護

    private var cacheMaintenanceSection: some View {
        Section {
            DisclosureGroup("進階：快取與維護", isExpanded: $showCacheMaintenance) {
                // Cache summary & quick actions
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("翻譯快取：\(cacheEntries.count) 集 · \(formatCacheBytes(totalCacheBytes))")
                            .font(.subheadline.weight(.medium))
                        Text(cacheNote ?? cacheStalenessText(cacheSyncedAt))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("檢視明細") {
                        showCacheDetailSheet = true
                    }
                    Button("清除全部", role: .destructive) {
                        showClearAllCacheConfirm = true
                    }
                    .disabled(cacheEntries.isEmpty)
                    .confirmationDialog(
                        "確定要清除全部 \(cacheEntries.count) 集快取嗎？",
                        isPresented: $showClearAllCacheConfirm, titleVisibility: .visible
                    ) {
                        Button("清除全部", role: .destructive) { clearAllCache() }
                    } message: {
                        Text("無法復原。下次打開 Netflix 或 MultiSub 選單時才會真正刪除。")
                    }
                }

                #if !APP_STORE
                Divider()
                    .padding(.vertical, 2)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        StatusDot(color: updateStatusColor, text: "軟體更新：\(updateStatusText)")
                        if updateChecker.status != .idle, let lastChecked = lastCheckedText {
                            Text(lastChecked)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if case .updateAvailable(let version, let htmlURL, let downloadURL) = updateChecker.status,
                       !updateDownloadManager.isDownloading {
                        Button("開始更新") { startUpdate(version: version, htmlURL: htmlURL, downloadURL: downloadURL) }
                    }
                    Button("檢查更新") { Task { await updateChecker.check() } }
                        .disabled(updateChecker.status == .checking)
                }

                if let downloadState = updateDownloadManager.state {
                    if downloadState.failed {
                        Text("下載失敗：\(downloadState.errorDescription ?? "")")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if downloadState.completedFileURL != nil {
                        Text("安裝檔已打開，把 App 拖進「應用程式」取代舊版。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack {
                            ProgressView(value: downloadState.progress)
                            Text(downloadState.progress, format: .percent.precision(.fractionLength(0)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                #endif
            }
        }
    }

    // MARK: - Subtitle Preference Bindings

    private var languageOptions: [SubtitleChoices.Option] {
        let known = SubtitleChoices.languages
        guard !known.contains(where: { $0.id == targetLang }) else { return known }
        return known + [SubtitleChoices.Option(id: targetLang, label: targetLang, name: targetLang)]
    }

    private var modeBinding: Binding<SubtitleMode> {
        Binding(
            get: { mode },
            set: { newValue in setPrefs { $0.mode = newValue.rawValue } }
        )
    }

    private var targetLangBinding: Binding<String> {
        Binding(
            get: { targetLang },
            set: { newValue in setPrefs { $0.targetLang = newValue } }
        )
    }

    private var levelBinding: Binding<String> {
        Binding(
            get: { level },
            set: { newValue in setPrefs { $0.annotateLevel = newValue } }
        )
    }

    private func setPrefs(_ change: (inout SharedPrefs) -> Void) {
        configStore.update { config in
            var prefs = config.prefs ?? SharedPrefs()
            change(&prefs)
            prefs.updatedAt = SharedPrefs.nowMs
            config.prefs = prefs
        }
    }

    // MARK: - Hosted AI Actions

    private func refreshEngineStatus() async {
        engineStatus = await Translator.engineStatus(config: configStore.config)
    }

    private func acceptHostedConsent() {
        configStore.update { $0.recordHostedConsent() }
        hostedFeedback = "已啟用 MultiSub 免費內建 AI。"
        hostedFeedbackIsError = false
        Task {
            await refreshEngineStatus()
            await refreshQuotaFromServer()
        }
    }

    private func switchBackToHosted() {
        configStore.update { $0.engine = .hosted }
        hostedFeedback = configStore.config.hasHostedConsent
            ? "已切回 MultiSub 免費內建 AI。"
            : "已切回 MultiSub 免費內建 AI，請先在上方同意後啟用。"
        hostedFeedbackIsError = false
        Task {
            await refreshEngineStatus()
            await refreshQuotaFromServer()
        }
    }

    private func refreshQuotaFromServer() async {
        guard configStore.config.hasHostedConsent else { return }
        refreshingQuota = true
        defer { refreshingQuota = false }
        do {
            let fresh = try await HostedLLM.shared.fetchQuota()
            quota = fresh
            hostedFeedback = "額度已更新。"
            hostedFeedbackIsError = false
        } catch {
            hostedFeedback = "無法更新額度：\(error.localizedDescription)"
            hostedFeedbackIsError = true
        }
    }

    private func runHostedTest() {
        testingHosted = true
        hostedFeedback = "連線測試中…"
        hostedFeedbackIsError = false
        let lang = targetLang
        Task {
            defer { testingHosted = false }
            do {
                let result = try await HostedLLM.shared.testEngine(targetLang: lang)
                if let q = result.quota { quota = q }
                let sec = String(format: "%.1f", Double(result.latencyMs) / 1000)
                hostedFeedback = "連線正常（\(sec) 秒）：「\(result.sample)」"
                hostedFeedbackIsError = false
            } catch {
                hostedFeedback = "測試失敗：\(error.localizedDescription)"
                hostedFeedbackIsError = true
            }
        }
    }

    // MARK: - Cache Helpers

    private var totalCacheBytes: Int { cacheEntries.reduce(0) { $0 + $1.bytes } }

    private func reloadCacheSummary() {
        let (loaded, synced) = CacheSync.loadIndex()
        cacheEntries = loaded
        cacheSyncedAt = synced
        cacheNote = nil
    }

    private func clearAllCache() {
        guard !cacheEntries.isEmpty else { return }
        CacheSync.queueDelete(CacheDeleteRequest(clearAll: true, groups: []))
        cacheEntries = []
        cacheNote = "已排入刪除，下次打開 Netflix 或 MultiSub 選單時生效。"
    }

    private func cacheStalenessText(_ syncedAt: Date?) -> String {
        guard let syncedAt else { return "還沒同步（打開 Netflix 後會自動同步）" }
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "zh_TW")
        return "最後同步：\(formatter.string(from: syncedAt))"
    }

    private func formatCacheBytes(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }

    // MARK: - Local Model Helpers

    private func commitIdleUnload() {
        guard idleUnloadMinutes != configStore.config.idleUnloadMinutes else { return }
        let minutes = idleUnloadMinutes
        configStore.update { $0.idleUnloadMinutes = minutes }
    }

    private var allEntries: [ModelCatalogEntry] { ModelCatalog.entries + extraModelEntries }

    private var downloadedEntries: [ModelCatalogEntry] {
        allEntries.filter { Translator.isModelDownloaded($0.id) }
    }

    private var downloadableEntries: [ModelCatalogEntry] {
        allEntries.filter { !Translator.isModelDownloaded($0.id) }
    }

    private func downloadableTitle(_ entries: [ModelCatalogEntry]) -> String {
        let unfinished = entries.filter { unfinishedSize(for: $0.id) != nil }.count
        return unfinished == 0
            ? "可下載的模型（\(entries.count) 個）"
            : "可下載的模型（\(entries.count) 個，其中 \(unfinished) 個下載未完成）"
    }

    private func sizeSorted(_ entries: [ModelCatalogEntry]) -> [ModelCatalogEntry] {
        entries.sorted { (size(for: $0.id) ?? .max) < (size(for: $1.id) ?? .max) }
    }

    private func modelRow(for entry: ModelCatalogEntry) -> ModelRow {
        ModelRow(
            modelID: entry.id,
            label: rowLabel(for: entry),
            dotColor: dotColor(for: entry),
            isDownloaded: Translator.isModelDownloaded(entry.id),
            hasUnfinishedDownload: unfinishedSize(for: entry.id) != nil,
            onDelete: { deleteModel(entry) },
            onDownload: { requestDownload(entry) }
        )
    }

    private func size(for modelID: String) -> Int64? {
        Translator.isModelDownloaded(modelID)
            ? diskSizes[modelID]
            : downloadManager.sizeEstimates[modelID]?.bytes
    }

    private var pendingIsDownload: Bool {
        if case .download? = pendingMemoryAction { return true }
        return false
    }

    private var pendingSizeKnown: Bool {
        pendingMemoryAction.map { size(for: $0.modelID) != nil } ?? true
    }

    private func handleModelSelection(oldValue: String, newValue: String) {
        guard newValue != configStore.config.modelID else { return }
        if Translator.isModelDownloaded(newValue), diskSizes[newValue] == nil {
            diskSizes[newValue] = ModelCatalog.directorySize(modelID: newValue)
        }
        if ModelMemoryAdvisor.needsConfirmation(diskBytes: size(for: newValue)) {
            pendingMemoryAction = .select(newValue)
            showForceConfirm = true
            selectedModelID = oldValue
            return
        }
        commitSelection(newValue)
    }

    private func commitSelection(_ id: String) {
        selectedModelID = id
        configStore.update { $0.modelID = id }
    }

    private func requestDownload(_ entry: ModelCatalogEntry) {
        if ModelMemoryAdvisor.needsConfirmation(diskBytes: size(for: entry.id)) {
            pendingMemoryAction = .download(entry.id)
            showForceConfirm = true
            return
        }
        downloadManager.start(modelID: entry.id)
    }

    private func refreshLoadedModelState() async {
        loadedModelID = await Translator.shared.currentlyLoadedModelID
    }

    private func refreshAllModels() {
        extraModelEntries = ModelCatalog.discoverExtraModels()
        refreshDiskSizes(force: true)
        if showsDownloadableModels {
            for entry in downloadableEntries where downloadManager.sizeEstimates[entry.id] == .failed {
                downloadManager.retrySizeEstimate(modelID: entry.id)
            }
        }
    }

    private func refreshDiskSizes(force: Bool = false) {
        for entry in allEntries {
            guard Translator.isModelDownloaded(entry.id) else {
                diskSizes[entry.id] = nil
                unfinishedSizes[entry.id] = downloadManager.isDownloading(entry.id)
                    ? nil
                    : MultiSubPaths.unfinishedDownloadBytes(for: entry.id)
                continue
            }
            unfinishedSizes[entry.id] = nil
            if force || diskSizes[entry.id] == nil {
                diskSizes[entry.id] = ModelCatalog.directorySize(modelID: entry.id)
            }
        }
    }

    private func unfinishedSize(for modelID: String) -> Int64? {
        guard !downloadManager.isDownloading(modelID),
              let bytes = unfinishedSizes[modelID], bytes > 0
        else { return nil }
        return bytes
    }

    private func tier(for modelID: String) -> ModelMemoryTier? {
        size(for: modelID).map { ModelMemoryAdvisor.tier(diskBytes: $0) }
    }

    private func dotColor(for entry: ModelCatalogEntry) -> Color {
        switch tier(for: entry.id) {
        case .blocked?: return .red
        case .warning?: return .orange
        case .ok?, nil: return Translator.isModelDownloaded(entry.id) ? .green : .secondary
        }
    }

    private func rowLabel(for entry: ModelCatalogEntry) -> String {
        var parts = [entry.displayName]
        if let size = size(for: entry.id) {
            parts.append(ModelCatalog.formatBytes(size))
        } else if Translator.isModelDownloaded(entry.id) {
            parts.append("計算大小中…")
        } else {
            parts.append(downloadManager.sizePlaceholder(for: entry.id))
        }
        switch tier(for: entry.id) {
        case .ok?, nil: break
        case .warning?: parts.append("偏大")
        case .blocked?: parts.append("過大")
        }
        if let unfinished = unfinishedSize(for: entry.id) {
            parts.append("下載未完成（佔用 \(ModelCatalog.formatBytes(unfinished))）")
        }
        if entry.id == loadedModelID {
            parts.append("使用中")
        } else if entry.id == configStore.config.modelID {
            parts.append("已選用")
        }
        return parts.joined(separator: " — ")
    }

    private func deleteModel(_ entry: ModelCatalogEntry) {
        Task {
            if await Translator.shared.isBusy {
                deleteBlockedMessage = "這個模型正在翻譯或整理生詞本，請稍後再試。"
                showDeleteBlocked = true
                return
            }
            if await Translator.shared.currentlyLoadedModelID == entry.id {
                deleteBlockedMessage = "這個模型正在記憶體裡。換成其他模型，或等它閒置卸載後再刪除。"
                showDeleteBlocked = true
                return
            }
            if downloadManager.isDownloading(entry.id) {
                deleteBlockedMessage = "這個模型正在下載，請等下載結束再刪除。"
                showDeleteBlocked = true
                return
            }
            try? FileManager.default.removeItem(at: MultiSubPaths.modelRepoDirectory(for: entry.id))
            ModelDownloader.removePartialDownload(modelID: entry.id)
            diskSizes[entry.id] = nil
            unfinishedSizes[entry.id] = 0
            downloadManager.dismissError(modelID: entry.id)
            extraModelEntries.removeAll { $0.id == entry.id }
        }
    }

    private func openModelsFolderInFinder() {
        NSWorkspace.shared.open(MultiSubPaths.modelsRoot)
    }

    // MARK: - Software Update (Direct Builds Only)

    #if !APP_STORE
    private var lastCheckedText: String? {
        updateChecker.lastCheckedAt.map {
            "上次檢查：" + $0.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened)
                .locale(Locale(identifier: "zh_TW")))
        }
    }

    private var updateStatusText: String {
        switch updateChecker.status {
        case .idle: return lastCheckedText ?? "尚未檢查"
        case .checking: return "檢查中…"
        case .upToDate: return "已是最新版"
        case .updateAvailable(let version, _, _): return "有新版 v\(version) 可用"
        case .failed(let message): return message
        }
    }

    private var updateStatusColor: Color {
        switch updateChecker.status {
        case .idle, .checking: return .secondary
        case .upToDate: return .green
        case .updateAvailable: return .orange
        case .failed: return .red
        }
    }

    private func startUpdate(version: String, htmlURL: URL, downloadURL: URL?) {
        guard let downloadURL else {
            NSWorkspace.shared.open(htmlURL)
            return
        }
        updateDownloadManager.start(from: downloadURL, suggestedFileName: "MultiSub-\(version).dmg")
    }
    #endif
}
