import Foundation

enum MacConfigurationSyncCollection: String, Codable, CaseIterable, Sendable {
    case workflows
    case settings
    case promptActions
    case profiles
}

enum MacConfigurationSyncSettingValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case data(Data)
    case stringArray([String])

    init?(propertyListValue: Any) {
        switch propertyListValue {
        case let value as Bool:
            self = .bool(value)
        case let value as Int:
            self = .int(value)
        case let value as Double:
            self = .double(value)
        case let value as String:
            self = .string(value)
        case let value as Data:
            self = .data(value)
        case let value as [String]:
            self = .stringArray(value)
        default:
            return nil
        }
    }

    var propertyListValue: Any {
        switch self {
        case .bool(let value): value
        case .int(let value): value
        case .double(let value): value
        case .string(let value): value
        case .data(let value): value
        case .stringArray(let value): value
        }
    }
}

struct MacConfigurationSyncSetting: Codable, Equatable, Sendable {
    let key: String
    let value: MacConfigurationSyncSettingValue
    let updatedAt: Date
}

struct MacConfigurationSyncWorkflow: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let isEnabled: Bool
    let sortOrder: Int
    let template: WorkflowTemplate
    let trigger: WorkflowTrigger
    let behavior: WorkflowBehavior
    let output: WorkflowOutput
    let createdAt: Date
    let updatedAt: Date
}

struct MacConfigurationSyncPromptAction: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let prompt: String
    let icon: String
    let isPreset: Bool
    let isEnabled: Bool
    let sortOrder: Int
    let hotkeyKeyCode: Int?
    let hotkeyModifiers: Int?
    let providerType: String?
    let cloudModel: String?
    let temperatureModeRaw: String
    let temperatureValue: Double?
    let targetActionPluginId: String?
    let createdAt: Date
    let updatedAt: Date
}

struct MacConfigurationSyncProfile: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let isEnabled: Bool
    let priority: Int
    let bundleIdentifiers: [String]
    let urlPatterns: [String]
    let inputLanguage: String?
    let translationEnabled: Bool?
    let translationTargetLanguage: String?
    let selectedTask: String?
    let engineOverride: String?
    let cloudModelOverride: String?
    let promptActionId: String?
    let memoryEnabled: Bool
    let outputFormat: String?
    let hotkeyData: Data?
    let inlineCommandsEnabled: Bool
    let autoEnterEnabled: Bool
    let createdAt: Date
    let updatedAt: Date
}

struct MacConfigurationSyncSnapshot: Equatable, Sendable {
    let workflows: [MacConfigurationSyncWorkflow]
    let settings: [MacConfigurationSyncSetting]
    let promptActions: [MacConfigurationSyncPromptAction]
    let profiles: [MacConfigurationSyncProfile]

    init(
        workflows: [MacConfigurationSyncWorkflow] = [],
        settings: [MacConfigurationSyncSetting] = [],
        promptActions: [MacConfigurationSyncPromptAction] = [],
        profiles: [MacConfigurationSyncProfile] = []
    ) {
        self.workflows = workflows
        self.settings = settings
        self.promptActions = promptActions
        self.profiles = profiles
    }
}

enum MacConfigurationSyncMutation: Equatable, Sendable {
    case upsertWorkflow(MacConfigurationSyncWorkflow)
    case deleteWorkflow(itemID: String)
    case upsertSetting(MacConfigurationSyncSetting)
    case deleteSetting(itemID: String)
    case upsertPromptAction(MacConfigurationSyncPromptAction)
    case deletePromptAction(itemID: String)
    case upsertProfile(MacConfigurationSyncProfile)
    case deleteProfile(itemID: String)
}

@MainActor
protocol MacConfigurationSyncStore: AnyObject, Sendable {
    func macConfigurationSnapshot() -> MacConfigurationSyncSnapshot
    func applyMacConfigurationMutations(_ mutations: [MacConfigurationSyncMutation]) throws
}

struct MacConfigurationSyncState: Codable, Equatable, Sendable {
    var deviceId: String
    var knownLocalItemIDs: Set<String>
    var exportedItemVersions: [String: String]
    var appliedOperationIDs: Set<String>

    init(
        deviceId: String,
        knownLocalItemIDs: Set<String> = [],
        exportedItemVersions: [String: String] = [:],
        appliedOperationIDs: Set<String> = []
    ) {
        self.deviceId = deviceId
        self.knownLocalItemIDs = knownLocalItemIDs
        self.exportedItemVersions = exportedItemVersions
        self.appliedOperationIDs = appliedOperationIDs
    }
}

private enum MacConfigurationSyncPayload: Codable, Equatable, Sendable {
    case workflow(MacConfigurationSyncWorkflow)
    case setting(MacConfigurationSyncSetting)
    case promptAction(MacConfigurationSyncPromptAction)
    case profile(MacConfigurationSyncProfile)

    var collection: MacConfigurationSyncCollection {
        switch self {
        case .workflow: .workflows
        case .setting: .settings
        case .promptAction: .promptActions
        case .profile: .profiles
        }
    }
}

private struct MacConfigurationSyncOperation: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case upsert
        case delete
    }

    let schemaVersion: Int
    let operationId: String
    let deviceId: String
    let collection: MacConfigurationSyncCollection
    let itemId: String
    let kind: Kind
    let updatedAt: Date
    let deletedAt: Date?
    let payload: MacConfigurationSyncPayload?
}

private struct MacConfigurationSyncRecord: Sendable {
    let collection: MacConfigurationSyncCollection
    let itemID: String
    let updatedAt: Date
    let version: String
    let payload: MacConfigurationSyncPayload
}

struct MacConfigurationSyncFileResult: Sendable {
    let mutations: [MacConfigurationSyncMutation]
    let state: MacConfigurationSyncState
    let operationsRead: Int
    let operationsWritten: Int
    let diagnostics: [CloudFolderSyncDiagnostic]
}

enum MacConfigurationSyncEngine {
    static let operationsDirectoryName = "mac-config-ops"

    private static let tombstoneRetentionInterval: TimeInterval = 90 * 24 * 60 * 60
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    static func sync(
        packageURL: URL,
        snapshot: MacConfigurationSyncSnapshot,
        state: MacConfigurationSyncState,
        enabledCollections: Set<MacConfigurationSyncCollection> = Set(MacConfigurationSyncCollection.allCases),
        now: Date
    ) throws -> MacConfigurationSyncFileResult {
        guard !enabledCollections.isEmpty else {
            return MacConfigurationSyncFileResult(
                mutations: [], state: state, operationsRead: 0,
                operationsWritten: 0, diagnostics: []
            )
        }
        let initialRecords = records(from: snapshot).filter {
            enabledCollections.contains($0.value.collection)
        }
        // Only enabled collections participate in deletion detection and state updates.
        let enabledItem: (String) -> Bool = { itemID in
            collection(for: itemID).map { enabledCollections.contains($0) } ?? false
        }
        var activeState = state
        activeState.knownLocalItemIDs = state.knownLocalItemIDs.filter(enabledItem)
        activeState.exportedItemVersions = state.exportedItemVersions.filter { enabledItem($0.key) }
        let operationsURL = packageURL
            .appendingPathComponent(operationsDirectoryName, isDirectory: true)
        let deviceOperationsURL = operationsURL
            .appendingPathComponent(state.deviceId, isDirectory: true)
        try FileManager.default.createDirectory(
            at: deviceOperationsURL,
            withIntermediateDirectories: true
        )

        let localOperations = makeLocalOperations(
            records: initialRecords,
            state: activeState,
            now: now
        )
        try write(localOperations, to: deviceOperationsURL, now: now)
        pruneExpiredTombstones(in: deviceOperationsURL, enabledCollections: enabledCollections, now: now)

        let readResult = try readOperations(from: operationsURL)
        let activeOperations = readResult.operations.filter { enabledCollections.contains($0.collection) }
        let winners = winningOperations(from: activeOperations)
        let mutations = makeMutations(
            from: winners,
            localRecords: initialRecords,
            localDeviceId: state.deviceId,
            appliedOperationIDs: state.appliedOperationIDs
        )
        let synchronizedRecords = records(afterApplying: mutations, to: initialRecords)
        var updatedState = state
        updatedState.knownLocalItemIDs = state.knownLocalItemIDs.filter { !enabledItem($0) }
            .union(synchronizedRecords.keys)
        updatedState.exportedItemVersions = state.exportedItemVersions.filter { !enabledItem($0.key) }
            .merging(synchronizedRecords.mapValues(\.version)) { _, new in new }
        updatedState.appliedOperationIDs.formUnion(activeOperations.map(\.operationId))

        return MacConfigurationSyncFileResult(
            mutations: mutations,
            state: updatedState,
            operationsRead: activeOperations.count,
            operationsWritten: localOperations.count,
            diagnostics: readResult.diagnostics
        )
    }

    private static func records(
        from snapshot: MacConfigurationSyncSnapshot
    ) -> [String: MacConfigurationSyncRecord] {
        var result: [String: MacConfigurationSyncRecord] = [:]
        for workflow in snapshot.workflows {
            add(
                payload: .workflow(workflow),
                itemID: workflowItemID(workflow.id),
                updatedAt: workflow.updatedAt,
                to: &result
            )
        }
        for setting in snapshot.settings {
            add(
                payload: .setting(setting),
                itemID: settingItemID(setting.key),
                updatedAt: setting.updatedAt,
                to: &result
            )
        }
        for action in snapshot.promptActions {
            add(
                payload: .promptAction(action),
                itemID: promptActionItemID(action.id),
                updatedAt: action.updatedAt,
                to: &result
            )
        }
        for profile in snapshot.profiles {
            add(
                payload: .profile(profile),
                itemID: profileItemID(profile.id),
                updatedAt: profile.updatedAt,
                to: &result
            )
        }
        return result
    }

    private static func add(
        payload: MacConfigurationSyncPayload,
        itemID: String,
        updatedAt: Date,
        to records: inout [String: MacConfigurationSyncRecord]
    ) {
        let record = MacConfigurationSyncRecord(
            collection: payload.collection,
            itemID: itemID,
            updatedAt: updatedAt,
            version: version(for: payload),
            payload: payload
        )
        guard let existing = records[itemID] else {
            records[itemID] = record
            return
        }
        if record.updatedAt > existing.updatedAt
            || (record.updatedAt == existing.updatedAt && record.version > existing.version) {
            records[itemID] = record
        }
    }

    private static func records(
        afterApplying mutations: [MacConfigurationSyncMutation],
        to initialRecords: [String: MacConfigurationSyncRecord]
    ) -> [String: MacConfigurationSyncRecord] {
        var records = initialRecords
        for mutation in mutations {
            switch mutation {
            case .upsertWorkflow(let value):
                add(
                    payload: .workflow(value),
                    itemID: workflowItemID(value.id),
                    updatedAt: value.updatedAt,
                    to: &records
                )
            case .upsertSetting(let value):
                add(
                    payload: .setting(value),
                    itemID: settingItemID(value.key),
                    updatedAt: value.updatedAt,
                    to: &records
                )
            case .upsertPromptAction(let value):
                add(
                    payload: .promptAction(value),
                    itemID: promptActionItemID(value.id),
                    updatedAt: value.updatedAt,
                    to: &records
                )
            case .upsertProfile(let value):
                add(
                    payload: .profile(value),
                    itemID: profileItemID(value.id),
                    updatedAt: value.updatedAt,
                    to: &records
                )
            case .deleteWorkflow(let itemID),
                 .deleteSetting(let itemID),
                 .deletePromptAction(let itemID),
                 .deleteProfile(let itemID):
                records.removeValue(forKey: itemID)
            }
        }
        return records
    }

    private static func makeLocalOperations(
        records: [String: MacConfigurationSyncRecord],
        state: MacConfigurationSyncState,
        now: Date
    ) -> [MacConfigurationSyncOperation] {
        var operations = records.values
            .filter { state.exportedItemVersions[$0.itemID] != $0.version }
            .sorted { $0.itemID < $1.itemID }
            .map { record in
                MacConfigurationSyncOperation(
                    schemaVersion: 1,
                    operationId: UUID().uuidString,
                    deviceId: state.deviceId,
                    collection: record.collection,
                    itemId: record.itemID,
                    kind: .upsert,
                    updatedAt: record.updatedAt,
                    deletedAt: nil,
                    payload: record.payload
                )
            }

        for itemID in state.knownLocalItemIDs.subtracting(records.keys).sorted() {
            guard let collection = collection(for: itemID) else { continue }
            operations.append(
                MacConfigurationSyncOperation(
                    schemaVersion: 1,
                    operationId: UUID().uuidString,
                    deviceId: state.deviceId,
                    collection: collection,
                    itemId: itemID,
                    kind: .delete,
                    updatedAt: now,
                    deletedAt: now,
                    payload: nil
                )
            )
        }
        return operations
    }

    private static func winningOperations(
        from operations: [MacConfigurationSyncOperation]
    ) -> [String: MacConfigurationSyncOperation] {
        operations.reduce(into: [:]) { result, candidate in
            guard candidate.schemaVersion == 1,
                  candidate.kind == .delete
                    || candidate.payload?.collection == candidate.collection else {
                return
            }
            guard let existing = result[candidate.itemId] else {
                result[candidate.itemId] = candidate
                return
            }
            if prefers(candidate, over: existing) {
                result[candidate.itemId] = candidate
            }
        }
    }

    private static func prefers(
        _ candidate: MacConfigurationSyncOperation,
        over existing: MacConfigurationSyncOperation
    ) -> Bool {
        if candidate.updatedAt != existing.updatedAt {
            return candidate.updatedAt > existing.updatedAt
        }
        if candidate.deviceId != existing.deviceId {
            return candidate.deviceId > existing.deviceId
        }
        return candidate.operationId > existing.operationId
    }

    private static func makeMutations(
        from winners: [String: MacConfigurationSyncOperation],
        localRecords: [String: MacConfigurationSyncRecord],
        localDeviceId: String,
        appliedOperationIDs: Set<String>
    ) -> [MacConfigurationSyncMutation] {
        winners.values
            .sorted { $0.itemId < $1.itemId }
            .compactMap { operation in
                guard !appliedOperationIDs.contains(operation.operationId),
                      shouldApply(
                        operation,
                        over: localRecords[operation.itemId],
                        localDeviceId: localDeviceId
                      ) else {
                    return nil
                }
                switch (operation.kind, operation.collection, operation.payload) {
                case (.delete, .workflows, _):
                    return .deleteWorkflow(itemID: operation.itemId)
                case (.delete, .settings, _):
                    return .deleteSetting(itemID: operation.itemId)
                case (.delete, .promptActions, _):
                    return .deletePromptAction(itemID: operation.itemId)
                case (.delete, .profiles, _):
                    return .deleteProfile(itemID: operation.itemId)
                case (.upsert, .workflows, .workflow(let value)):
                    return .upsertWorkflow(value)
                case (.upsert, .settings, .setting(let value)):
                    return .upsertSetting(value)
                case (.upsert, .promptActions, .promptAction(let value)):
                    return .upsertPromptAction(value)
                case (.upsert, .profiles, .profile(let value)):
                    return .upsertProfile(value)
                default:
                    return nil
                }
            }
    }

    private static func shouldApply(
        _ operation: MacConfigurationSyncOperation,
        over local: MacConfigurationSyncRecord?,
        localDeviceId: String
    ) -> Bool {
        guard let local else { return operation.kind == .upsert }
        if operation.updatedAt != local.updatedAt {
            return operation.updatedAt > local.updatedAt
        }
        return operation.deviceId > localDeviceId
    }

    private static func write(
        _ operations: [MacConfigurationSyncOperation],
        to directory: URL,
        now: Date
    ) throws {
        for operation in operations {
            let fileName = "\(Int(now.timeIntervalSince1970 * 1000))-\(operation.operationId).json"
            let data = try encoder.encode(operation)
            try data.write(
                to: directory.appendingPathComponent(fileName),
                options: [.atomic]
            )
        }
    }

    private static func readOperations(
        from operationsURL: URL
    ) throws -> (
        operations: [MacConfigurationSyncOperation],
        diagnostics: [CloudFolderSyncDiagnostic]
    ) {
        let deviceDirectories = try FileManager.default.contentsOfDirectory(
            at: operationsURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var operations: [MacConfigurationSyncOperation] = []
        var diagnostics: [CloudFolderSyncDiagnostic] = []

        for directory in deviceDirectories {
            guard (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            let files: [URL]
            do {
                files = try FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
            } catch {
                diagnostics.append(
                    .init(kind: .unreadableFile, fileName: directory.lastPathComponent)
                )
                continue
            }

            for file in files where file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file) else {
                    diagnostics.append(
                        .init(kind: .unreadableFile, fileName: file.lastPathComponent)
                    )
                    continue
                }
                guard let operation = try? decoder.decode(
                    MacConfigurationSyncOperation.self,
                    from: data
                ) else {
                    diagnostics.append(
                        .init(kind: .malformedOperation, fileName: file.lastPathComponent)
                    )
                    continue
                }
                guard operation.schemaVersion == 1 else {
                    diagnostics.append(
                        .init(kind: .unsupportedSchema, fileName: file.lastPathComponent)
                    )
                    continue
                }
                operations.append(operation)
            }
        }
        return (operations, diagnostics)
    }

    private static func pruneExpiredTombstones(
        in directory: URL,
        enabledCollections: Set<MacConfigurationSyncCollection>,
        now: Date
    ) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let operation = try? decoder.decode(
                    MacConfigurationSyncOperation.self,
                    from: data
                  ),
                  enabledCollections.contains(operation.collection),
                  operation.kind == .delete,
                  let deletedAt = operation.deletedAt,
                  now.timeIntervalSince(deletedAt) > tombstoneRetentionInterval else {
                continue
            }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func version(for payload: MacConfigurationSyncPayload) -> String {
        (try? encoder.encode(payload).base64EncodedString()) ?? ""
    }

    static func workflowItemID(_ id: UUID) -> String {
        "workflow:\(id.uuidString.lowercased())"
    }

    static func settingItemID(_ key: String) -> String {
        "setting:\(key)"
    }

    static func promptActionItemID(_ id: UUID) -> String {
        "prompt-action:\(id.uuidString.lowercased())"
    }

    static func profileItemID(_ id: UUID) -> String {
        "profile:\(id.uuidString.lowercased())"
    }

    static func settingKey(from itemID: String) -> String? {
        guard itemID.hasPrefix("setting:") else { return nil }
        return String(itemID.dropFirst("setting:".count))
    }

    private static func collection(
        for itemID: String
    ) -> MacConfigurationSyncCollection? {
        if itemID.hasPrefix("workflow:") { return .workflows }
        if itemID.hasPrefix("setting:") { return .settings }
        if itemID.hasPrefix("prompt-action:") { return .promptActions }
        if itemID.hasPrefix("profile:") { return .profiles }
        return nil
    }
}
