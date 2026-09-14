import Combine
import Foundation

@MainActor
final class TypeWhisperUserDataSyncStore:
    UserDataSyncStore,
    MacConfigurationSyncStore,
    @unchecked Sendable
{
    private let dictionaryService: DictionaryService
    private let snippetService: SnippetService
    private let historyService: HistoryService?
    private let historySyncPreferences: HistorySyncPreferences?
    private let workflowService: WorkflowService?
    private let promptActionService: PromptActionService?
    private let profileService: ProfileService?
    private let hotkeyService: HotkeyService?
    private let defaults: UserDefaults
    private var cancellables = Set<AnyCancellable>()
    private var observers: [UUID: @MainActor @Sendable () -> Void] = [:]
    private var isApplyingRemoteChanges = false
    private var syncedSettingsUpdatedAt: [String: Date]
    private var lastSettingsSnapshot: [String: MacConfigurationSyncSettingValue]

    init(
        dictionaryService: DictionaryService,
        snippetService: SnippetService,
        historyService: HistoryService? = nil,
        historySyncPreferences: HistorySyncPreferences? = nil,
        workflowService: WorkflowService? = nil,
        promptActionService: PromptActionService? = nil,
        profileService: ProfileService? = nil,
        hotkeyService: HotkeyService? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.dictionaryService = dictionaryService
        self.snippetService = snippetService
        self.historyService = historyService
        self.historySyncPreferences = historySyncPreferences
        self.workflowService = workflowService
        self.promptActionService = promptActionService
        self.profileService = profileService
        self.hotkeyService = hotkeyService
        self.defaults = defaults
        self.syncedSettingsUpdatedAt = Self.loadSettingsUpdatedAt(from: defaults)
        self.lastSettingsSnapshot = Self.currentSettingValues(from: defaults)

        dictionaryService.$entries
            .dropFirst()
            .sink { [weak self] _ in
                self?.notifyLocalChange()
            }
            .store(in: &cancellables)

        snippetService.$snippets
            .dropFirst()
            .sink { [weak self] _ in
                self?.notifyLocalChange()
            }
            .store(in: &cancellables)

        historyService?.$recentRecords
            .dropFirst()
            .sink { [weak self] _ in
                self?.notifyLocalChange()
            }
            .store(in: &cancellables)

        if let historySyncPreferences {
            historySyncPreferences.$explicitDeletions
                .combineLatest(historySyncPreferences.$suppressedRecordIDs)
                .dropFirst()
                .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
                .sink { [weak self] _ in
                    self?.notifyLocalChange()
                }
                .store(in: &cancellables)
        }

        workflowService?.$workflows
            .dropFirst()
            .sink { [weak self] _ in
                self?.notifyLocalChange()
            }
            .store(in: &cancellables)

        promptActionService?.$promptActions
            .dropFirst()
            .sink { [weak self] _ in
                self?.notifyLocalChange()
            }
            .store(in: &cancellables)

        profileService?.$profiles
            .dropFirst()
            .sink { [weak self] _ in
                self?.notifyLocalChange()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(
            for: UserDefaults.didChangeNotification,
            object: defaults
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            self?.handleUserDefaultsDidChange()
        }
        .store(in: &cancellables)
    }

    func snapshot() -> UserDataSyncSnapshot {
        let excluded = managedDictionaryItemIDs()
        return UserDataSyncSnapshot(
            dictionaryEntries: dictionaryService.userDataSyncEntries(
                excludingTermItemIDs: excluded.terms,
                excludingCorrectionItemIDs: excluded.corrections
            ),
            snippets: snippetService.userDataSyncSnippets(),
            historyRecords: historyService?.userDataSyncHistoryRecords() ?? [],
            deletedHistoryRecords: historyService?.userDataSyncHistoryDeletions() ?? []
        )
    }

    func apply(_ mutations: [UserDataSyncMutation]) throws {
        guard !mutations.isEmpty else { return }
        isApplyingRemoteChanges = true
        defer { isApplyingRemoteChanges = false }

        try dictionaryService.applyUserDataSyncMutations(mutations)
        try snippetService.applyUserDataSyncMutations(mutations)
        try historyService?.applyUserDataSyncMutations(mutations)
    }

    func macConfigurationSnapshot() -> MacConfigurationSyncSnapshot {
        MacConfigurationSyncSnapshot(
            workflows: workflowService?.macConfigurationSyncWorkflows() ?? [],
            settings: macConfigurationSyncSettings(),
            promptActions: promptActionService?.macConfigurationSyncPromptActions() ?? [],
            profiles: profileService?.macConfigurationSyncProfiles() ?? []
        )
    }

    func applyMacConfigurationMutations(
        _ mutations: [MacConfigurationSyncMutation]
    ) throws {
        guard !mutations.isEmpty else { return }
        isApplyingRemoteChanges = true
        defer { isApplyingRemoteChanges = false }

        try workflowService?.applyMacConfigurationSyncMutations(mutations)
        try applySyncedSettings(mutations)
        try promptActionService?.applyMacConfigurationSyncMutations(mutations)
        try profileService?.applyMacConfigurationSyncMutations(mutations)
    }

    @discardableResult
    func observeLocalChanges(_ handler: @escaping @MainActor @Sendable () -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    func removeLocalChangeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    private func notifyLocalChange() {
        guard !isApplyingRemoteChanges else { return }
        let handlers = Array(observers.values)
        for handler in handlers {
            handler()
        }
    }

    private func macConfigurationSyncSettings() -> [MacConfigurationSyncSetting] {
        Self.currentSettingValues(from: defaults)
            .map { key, value in
                MacConfigurationSyncSetting(
                    key: key,
                    value: value,
                    updatedAt: syncedSettingsUpdatedAt[key]
                        ?? Self.defaultSettingsUpdatedAt
                )
            }
            .sorted { $0.key < $1.key }
    }

    private func applySyncedSettings(
        _ mutations: [MacConfigurationSyncMutation]
    ) throws {
        var changedHotkeys = false
        var changedSettings = false

        for mutation in mutations {
            switch mutation {
            case .upsertSetting(let setting):
                guard Self.isSyncedSettingKey(setting.key) else { continue }
                defaults.set(setting.value.propertyListValue, forKey: setting.key)
                syncedSettingsUpdatedAt[setting.key] = setting.updatedAt
                changedHotkeys = changedHotkeys
                    || Self.isHotkeySettingKey(setting.key)
                changedSettings = true
            case .deleteSetting(let itemID):
                guard let key = MacConfigurationSyncEngine.settingKey(from: itemID),
                      Self.isSyncedSettingKey(key) else {
                    continue
                }
                defaults.removeObject(forKey: key)
                syncedSettingsUpdatedAt.removeValue(forKey: key)
                changedHotkeys = changedHotkeys
                    || Self.isHotkeySettingKey(key)
                changedSettings = true
            default:
                continue
            }
        }

        guard changedSettings else { return }
        lastSettingsSnapshot = Self.currentSettingValues(from: defaults)
        saveSettingsUpdatedAt()
        if changedHotkeys {
            hotkeyService?.reloadPersistedHotkeys()
        }
    }

    private func handleUserDefaultsDidChange() {
        guard !isApplyingRemoteChanges else { return }

        let currentSnapshot = Self.currentSettingValues(from: defaults)
        let changedKeys = Set(currentSnapshot.keys)
            .union(lastSettingsSnapshot.keys)
            .filter { currentSnapshot[$0] != lastSettingsSnapshot[$0] }
        guard !changedKeys.isEmpty else { return }

        let now = Date()
        for key in changedKeys {
            syncedSettingsUpdatedAt[key] = now
        }
        lastSettingsSnapshot = currentSnapshot
        saveSettingsUpdatedAt()
        notifyLocalChange()
    }

    private func saveSettingsUpdatedAt() {
        guard let data = try? Self.settingsTimestampEncoder.encode(
            syncedSettingsUpdatedAt
        ) else {
            return
        }
        defaults.set(data, forKey: Self.settingsUpdatedAtDefaultsKey)
    }

    private func managedDictionaryItemIDs() -> (terms: Set<String>, corrections: Set<String>) {
        guard let data = defaults.data(forKey: UserDefaultsKeys.activatedTermPackStates),
              let states = try? JSONDecoder().decode([ActivatedTermPackState].self, from: data) else {
            return ([], [])
        }

        var termIDs = Set<String>()
        var correctionIDs = Set<String>()

        for state in states {
            for term in state.installedTerms {
                termIDs.insert(UserDataSyncIdentity.dictionaryItemID(entryType: UserDataSyncDictionaryEntryType.term, original: term))
            }
            for correction in state.installedCorrections {
                correctionIDs.insert(UserDataSyncIdentity.dictionaryItemID(entryType: UserDataSyncDictionaryEntryType.correction, original: correction.original))
            }
        }

        return (termIDs, correctionIDs)
    }

    private static let settingsUpdatedAtDefaultsKey =
        "cloudFolderSync.syncedSettingsUpdatedAt"
    private static let defaultSettingsUpdatedAt = Date(timeIntervalSince1970: 0)

    private static let coreSyncedSettingKeys: Set<String> = [
        UserDefaultsKeys.audioDuckingEnabled,
        UserDefaultsKeys.audioDuckingLevel,
        UserDefaultsKeys.soundFeedbackEnabled,
        UserDefaultsKeys.soundRecordingStarted,
        UserDefaultsKeys.soundTranscriptionSuccess,
        UserDefaultsKeys.soundError,
        UserDefaultsKeys.indicatorStyle,
        UserDefaultsKeys.indicatorVisibleInScreenCaptures,
        UserDefaultsKeys.indicatorTranscriptPreviewEnabled,
        UserDefaultsKeys.indicatorTranscriptPreviewFontSizeOffset,
        UserDefaultsKeys.livePreviewEngineId,
        UserDefaultsKeys.preserveClipboard,
        UserDefaultsKeys.mediaPauseEnabled,
        UserDefaultsKeys.transcribeShortQuietClipsAggressively,
        UserDefaultsKeys.microphoneBoostEnabled,
        UserDefaultsKeys.requireSecondEscapeToCancelRecording,
        UserDefaultsKeys.cancellationBehavior,
        UserDefaultsKeys.hybridHotkey,
        UserDefaultsKeys.pttHotkey,
        UserDefaultsKeys.toggleHotkey,
        UserDefaultsKeys.promptPaletteHotkey,
        UserDefaultsKeys.recentTranscriptionsHotkey,
        UserDefaultsKeys.copyLastTranscriptionHotkey,
        UserDefaultsKeys.recorderToggleHotkey,
        UserDefaultsKeys.hybridHotkeys,
        UserDefaultsKeys.pttHotkeys,
        UserDefaultsKeys.toggleHotkeys,
        UserDefaultsKeys.promptPaletteHotkeys,
        UserDefaultsKeys.recentTranscriptionsHotkeys,
        UserDefaultsKeys.copyLastTranscriptionHotkeys,
        UserDefaultsKeys.recorderToggleHotkeys,
        UserDefaultsKeys.selectedEngine,
        UserDefaultsKeys.selectedModelId,
        UserDefaultsKeys.modelAutoUnloadSeconds,
        UserDefaultsKeys.selectedLanguage,
        UserDefaultsKeys.selectedTask,
        UserDefaultsKeys.translationEnabled,
        UserDefaultsKeys.translationTargetLanguage,
        UserDefaultsKeys.preferredAppLanguage,
        UserDefaultsKeys.selectedIndustryPreset,
        UserDefaultsKeys.targetAppCorrectionLearningEnabled,
        UserDefaultsKeys.historyEnabled,
        UserDefaultsKeys.historyRetentionDays,
        UserDefaultsKeys.saveAudioWithHistory,
        UserDefaultsKeys.overlayPosition,
        UserDefaultsKeys.notchIndicatorVisibility,
        UserDefaultsKeys.notchIndicatorLeftContent,
        UserDefaultsKeys.notchIndicatorRightContent,
        UserDefaultsKeys.notchIndicatorDisplay,
        UserDefaultsKeys.showMenuBarIcon,
        UserDefaultsKeys.dockIconBehaviorWhenMenuBarHidden,
        UserDefaultsKeys.memoryEnabled,
        UserDefaultsKeys.memoryExtractionProvider,
        UserDefaultsKeys.memoryExtractionModel,
        UserDefaultsKeys.memoryMinTextLength,
        UserDefaultsKeys.memoryExtractionPrompt,
        UserDefaultsKeys.memoryCaptureScope,
        UserDefaultsKeys.appFormattingEnabled,
        UserDefaultsKeys.transcriptionNumberNormalizationEnabled,
        UserDefaultsKeys.dictationPunctuationProfiles,
        UserDefaultsKeys.spokenFeedbackEnabled,
        UserDefaultsKeys.spokenFeedbackProviderId,
        UserDefaultsKeys.recorderMicEnabled,
        UserDefaultsKeys.recorderSystemAudioEnabled,
        UserDefaultsKeys.recorderOutputFormat,
        UserDefaultsKeys.recorderTranscriptionEnabled,
        UserDefaultsKeys.recorderLivePreviewEnabled,
        UserDefaultsKeys.recorderTranscriptionEngine,
        UserDefaultsKeys.recorderTranscriptionModel,
        UserDefaultsKeys.recorderMicDuckingMode,
        UserDefaultsKeys.recorderTrackMode,
        UserDefaultsKeys.fileTranscriptionEngine,
        UserDefaultsKeys.fileTranscriptionModel,
        UserDefaultsKeys.fileTranscriptionLanguage,
        UserDefaultsKeys.dictationRecoveryEngine,
        UserDefaultsKeys.dictationRecoveryModel,
        UserDefaultsKeys.dictationRecoveryLanguage,
        UserDefaultsKeys.dictationRecoveryAutomaticFallbackEnabled,
        UserDefaultsKeys.watchFolderOutputFormat,
        UserDefaultsKeys.watchFolderDeleteSource,
        UserDefaultsKeys.watchFolderLanguage,
        UserDefaultsKeys.watchFolderEngine,
        UserDefaultsKeys.watchFolderModel,
        UserDefaultsKeys.llmFallbackPriorityList,
        UserDefaultsKeys.workflowDefaultLLMProviderId,
        UserDefaultsKeys.workflowDefaultLLMCloudModel,
        UserDefaultsKeys.workflowShortTranscriptionMinimumWords,
        "llmProviderType",
        "llmCloudModel"
    ]

    private static let hotkeySettingKeys: Set<String> = [
        UserDefaultsKeys.hybridHotkey,
        UserDefaultsKeys.pttHotkey,
        UserDefaultsKeys.toggleHotkey,
        UserDefaultsKeys.promptPaletteHotkey,
        UserDefaultsKeys.recentTranscriptionsHotkey,
        UserDefaultsKeys.copyLastTranscriptionHotkey,
        UserDefaultsKeys.recorderToggleHotkey,
        UserDefaultsKeys.hybridHotkeys,
        UserDefaultsKeys.pttHotkeys,
        UserDefaultsKeys.toggleHotkeys,
        UserDefaultsKeys.promptPaletteHotkeys,
        UserDefaultsKeys.recentTranscriptionsHotkeys,
        UserDefaultsKeys.copyLastTranscriptionHotkeys,
        UserDefaultsKeys.recorderToggleHotkeys
    ]

    private static func currentSettingValues(
        from defaults: UserDefaults
    ) -> [String: MacConfigurationSyncSettingValue] {
        defaults.dictionaryRepresentation().reduce(into: [:]) { result, item in
            guard isSyncedSettingKey(item.key),
                  let value = MacConfigurationSyncSettingValue(
                    propertyListValue: item.value
                  ) else {
                return
            }
            result[item.key] = value
        }
    }

    private static func isSyncedSettingKey(_ key: String) -> Bool {
        coreSyncedSettingKeys.contains(key)
    }

    private static func isHotkeySettingKey(_ key: String) -> Bool {
        hotkeySettingKeys.contains(key)
    }

    private static func loadSettingsUpdatedAt(
        from defaults: UserDefaults
    ) -> [String: Date] {
        guard let data = defaults.data(forKey: settingsUpdatedAtDefaultsKey),
              let values = try? settingsTimestampDecoder.decode(
                [String: Date].self,
                from: data
              ) else {
            return [:]
        }
        return values
    }

    private static let settingsTimestampEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let settingsTimestampDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
