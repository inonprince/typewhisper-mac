import Foundation

struct PaidEntitlements: Sendable, Equatable {
    let canUseCloudFolderSync: Bool

    init(canUseCloudFolderSync: Bool = false) {
        self.canUseCloudFolderSync = canUseCloudFolderSync
    }
}

enum UserDataSyncCollection: String, Codable, Sendable {
    case dictionary
    case snippets
    case workflows
    case settings
    case promptActions
    case profiles
}

enum UserDataSyncSettingValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case data(Data)
    case stringArray([String])

    private enum CodingKeys: String, CodingKey {
        case type
        case bool
        case int
        case double
        case string
        case data
        case stringArray
    }

    private enum ValueType: String, Codable {
        case bool
        case int
        case double
        case string
        case data
        case stringArray
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ValueType.self, forKey: .type)

        switch type {
        case .bool:
            self = .bool(try container.decode(Bool.self, forKey: .bool))
        case .int:
            self = .int(try container.decode(Int.self, forKey: .int))
        case .double:
            self = .double(try container.decode(Double.self, forKey: .double))
        case .string:
            self = .string(try container.decode(String.self, forKey: .string))
        case .data:
            self = .data(try container.decode(Data.self, forKey: .data))
        case .stringArray:
            self = .stringArray(try container.decode([String].self, forKey: .stringArray))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .bool(let value):
            try container.encode(ValueType.bool, forKey: .type)
            try container.encode(value, forKey: .bool)
        case .int(let value):
            try container.encode(ValueType.int, forKey: .type)
            try container.encode(value, forKey: .int)
        case .double(let value):
            try container.encode(ValueType.double, forKey: .type)
            try container.encode(value, forKey: .double)
        case .string(let value):
            try container.encode(ValueType.string, forKey: .type)
            try container.encode(value, forKey: .string)
        case .data(let value):
            try container.encode(ValueType.data, forKey: .type)
            try container.encode(value, forKey: .data)
        case .stringArray(let value):
            try container.encode(ValueType.stringArray, forKey: .type)
            try container.encode(value, forKey: .stringArray)
        }
    }
}

struct UserDataSyncSetting: Codable, Equatable, Sendable {
    let key: String
    let value: UserDataSyncSettingValue
    let updatedAt: Date
}

enum UserDataSyncDictionaryEntryType: String, Codable, Sendable {
    case term
    case correction
}

struct UserDataSyncDictionaryEntry: Codable, Equatable, Sendable {
    let entryType: UserDataSyncDictionaryEntryType
    let original: String
    let replacement: String?
    let caseSensitive: Bool
    let isEnabled: Bool
    let createdAt: Date
    let updatedAt: Date

    init(
        entryType: UserDataSyncDictionaryEntryType,
        original: String,
        replacement: String?,
        caseSensitive: Bool,
        isEnabled: Bool,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.entryType = entryType
        self.original = original
        self.replacement = replacement
        self.caseSensitive = caseSensitive
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct UserDataSyncSnippet: Codable, Equatable, Sendable {
    let trigger: String
    let replacement: String
    let caseSensitive: Bool
    let isEnabled: Bool
    let tags: [String]
    let createdAt: Date
    let updatedAt: Date

    init(
        trigger: String,
        replacement: String,
        caseSensitive: Bool,
        isEnabled: Bool,
        tags: [String] = [],
        createdAt: Date,
        updatedAt: Date
    ) {
        self.trigger = trigger
        self.replacement = replacement
        self.caseSensitive = caseSensitive
        self.isEnabled = isEnabled
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct UserDataSyncWorkflow: Codable, Equatable, Sendable {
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

    init(
        id: UUID,
        name: String,
        isEnabled: Bool,
        sortOrder: Int,
        template: WorkflowTemplate,
        trigger: WorkflowTrigger,
        behavior: WorkflowBehavior,
        output: WorkflowOutput,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.sortOrder = sortOrder
        self.template = template
        self.trigger = trigger
        self.behavior = behavior
        self.output = output
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct UserDataSyncPromptAction: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let prompt: String
    let icon: String
    let isPreset: Bool
    let isEnabled: Bool
    let sortOrder: Int
    let providerType: String?
    let cloudModel: String?
    let temperatureModeRaw: String
    let temperatureValue: Double?
    let targetActionPluginId: String?
    let createdAt: Date
    let updatedAt: Date
}

struct UserDataSyncProfile: Codable, Equatable, Sendable {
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

struct UserDataSyncSnapshot: Codable, Equatable, Sendable {
    let dictionaryEntries: [UserDataSyncDictionaryEntry]
    let snippets: [UserDataSyncSnippet]
    let workflows: [UserDataSyncWorkflow]
    let settings: [UserDataSyncSetting]
    let promptActions: [UserDataSyncPromptAction]
    let profiles: [UserDataSyncProfile]

    init(
        dictionaryEntries: [UserDataSyncDictionaryEntry] = [],
        snippets: [UserDataSyncSnippet] = [],
        workflows: [UserDataSyncWorkflow] = [],
        settings: [UserDataSyncSetting] = [],
        promptActions: [UserDataSyncPromptAction] = [],
        profiles: [UserDataSyncProfile] = []
    ) {
        self.dictionaryEntries = dictionaryEntries
        self.snippets = snippets
        self.workflows = workflows
        self.settings = settings
        self.promptActions = promptActions
        self.profiles = profiles
    }
}

enum UserDataSyncMutation: Equatable, Sendable {
    case upsertDictionary(UserDataSyncDictionaryEntry)
    case deleteDictionary(itemID: String)
    case upsertSnippet(UserDataSyncSnippet)
    case deleteSnippet(itemID: String)
    case upsertWorkflow(UserDataSyncWorkflow)
    case deleteWorkflow(itemID: String)
    case upsertSetting(UserDataSyncSetting)
    case deleteSetting(itemID: String)
    case upsertPromptAction(UserDataSyncPromptAction)
    case deletePromptAction(itemID: String)
    case upsertProfile(UserDataSyncProfile)
    case deleteProfile(itemID: String)
}

@MainActor
protocol UserDataSyncStore: AnyObject, Sendable {
    func snapshot() -> UserDataSyncSnapshot
    func apply(_ mutations: [UserDataSyncMutation]) throws
    @discardableResult
    func observeLocalChanges(_ handler: @escaping @MainActor @Sendable () -> Void) -> UUID
    func removeLocalChangeObserver(_ id: UUID)
}
