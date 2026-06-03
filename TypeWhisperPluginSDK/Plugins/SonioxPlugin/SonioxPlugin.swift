import Foundation
import SwiftUI
import os
import TypeWhisperPluginSDK

// MARK: - Supported Languages

private let sonioxSupportedLanguages = [
    "af", "am", "ar", "az", "be", "bg", "bn", "bs", "ca", "cs",
    "cy", "da", "de", "el", "en", "es", "et", "fa", "fi", "fr",
    "gl", "gu", "ha", "he", "hi", "hr", "hu", "hy", "id", "is",
    "it", "ja", "ka", "kk", "km", "kn", "ko", "lo", "lt", "lv",
    "mk", "ml", "mn", "mr", "ms", "my", "ne", "nl", "no", "pa",
    "pl", "pt", "ro", "ru", "sk", "sl", "so", "sq", "sr", "sv",
    "sw", "ta", "te", "th", "tr", "uk", "ur", "uz", "vi", "zh",
]

private let sonioxControlTokens: Set<String> = ["<end>", "<fin>"]

private func sonioxTranscriptTokenText(_ text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return sonioxControlTokens.contains(trimmed) ? nil : text
}

private func sanitizeSonioxTranscript(_ text: String) -> String {
    sonioxControlTokens
        .reduce(text) { partial, controlToken in
            partial.replacingOccurrences(of: controlToken, with: "")
        }
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private struct SonioxTranscriptUpdate {
    let finalText: String
    let interimText: String
    let language: String?
}

private func sonioxTranscriptUpdate(from tokens: [[String: Any]], translate: Bool) -> SonioxTranscriptUpdate {
    var finalText: [String] = []
    var interimText: [String] = []
    var tokenLanguage: String?

    for token in tokens {
        guard let tokenStr = token["text"] as? String else { continue }
        guard let transcriptTokenText = sonioxTranscriptTokenText(tokenStr) else { continue }

        if translate {
            let status = token["translation_status"] as? String
            if status == "original" { continue }
        }

        let isFinal = token["is_final"] as? Bool ?? false
        if let lang = token["language"] as? String, !lang.isEmpty {
            tokenLanguage = lang
        }

        if isFinal {
            finalText.append(transcriptTokenText)
        } else {
            interimText.append(transcriptTokenText)
        }
    }

    return SonioxTranscriptUpdate(
        finalText: finalText.joined(),
        interimText: interimText.joined().trimmingCharacters(in: .whitespacesAndNewlines),
        language: tokenLanguage
    )
}

func mergeSonioxFinalText(existing: String, incoming: String) -> String {
    let existingTrimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
    let incomingTrimmed = incoming.trimmingCharacters(in: .whitespacesAndNewlines)

    guard !incomingTrimmed.isEmpty else { return existingTrimmed }
    guard !existingTrimmed.isEmpty else { return incomingTrimmed }

    if incomingTrimmed == existingTrimmed { return existingTrimmed }
    if incomingTrimmed.hasPrefix(existingTrimmed) { return incomingTrimmed }
    if existingTrimmed.hasPrefix(incomingTrimmed) { return existingTrimmed }
    if let overlapLength = sonioxSuffixPrefixOverlapLength(existingTrimmed, incomingTrimmed) {
        let tail = String(incomingTrimmed.dropFirst(overlapLength))
        return appendSonioxTranscriptText(existingTrimmed, tail)
    }

    return appendSonioxTranscriptText(existingTrimmed, incoming)
}

private func appendSonioxTranscriptText(_ existing: String, _ tail: String) -> String {
    let existing = existing.trimmingCharacters(in: .whitespacesAndNewlines)
    let tailTrimmed = tail.trimmingCharacters(in: .whitespacesAndNewlines)

    guard !tailTrimmed.isEmpty else { return existing }
    guard !existing.isEmpty else { return tailTrimmed }

    return (existing + tail).trimmingCharacters(in: .whitespacesAndNewlines)
}

private func sonioxSuffixPrefixOverlapLength(_ existing: String, _ incoming: String) -> Int? {
    let existingCharacters = Array(existing)
    let incomingCharacters = Array(incoming)
    let maxLength = min(existingCharacters.count, incomingCharacters.count)

    guard maxLength > 0 else { return nil }

    for length in stride(from: maxLength, through: 2, by: -1) {
        let suffix = existingCharacters[(existingCharacters.count - length)..<existingCharacters.count]
        let prefix = incomingCharacters[0..<length]
        if Array(suffix) == Array(prefix),
           sonioxOverlapStartsAtTranscriptBoundary(existingCharacters, overlapLength: length),
           sonioxOverlapEndsAtTranscriptBoundary(incomingCharacters, overlapLength: length) {
            return length
        }
    }

    return nil
}

private func sonioxOverlapStartsAtTranscriptBoundary(_ existing: [Character], overlapLength: Int) -> Bool {
    let startIndex = existing.count - overlapLength
    guard startIndex > 0 else { return true }
    return sonioxIsTranscriptBoundary(existing[startIndex - 1])
}

private func sonioxOverlapEndsAtTranscriptBoundary(_ incoming: [Character], overlapLength: Int) -> Bool {
    guard overlapLength < incoming.count else { return true }
    return sonioxIsTranscriptBoundary(incoming[overlapLength])
}

private func sonioxIsTranscriptBoundary(_ character: Character) -> Bool {
    character.unicodeScalars.allSatisfy {
        CharacterSet.whitespacesAndNewlines.contains($0)
            || CharacterSet.punctuationCharacters.contains($0)
    }
}

// MARK: - Transcript Collector

private actor TranscriptCollector {
    private var finalText = ""
    private var interim: String = ""
    private var _detectedLanguage: String?
    private var _error: String?

    func apply(_ update: SonioxTranscriptUpdate) {
        finalText = mergeSonioxFinalText(existing: finalText, incoming: update.finalText)
        interim = update.interimText
        updateLanguage(update.language)
    }

    func setError(_ message: String) {
        _error = message
    }

    var error: String? { _error }

    func currentText() -> String {
        var parts: [String] = []
        let final = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let interim = self.interim.trimmingCharacters(in: .whitespacesAndNewlines)
        if !final.isEmpty {
            parts.append(final)
        }
        if !interim.isEmpty {
            parts.append(interim)
        }
        return parts.joined(separator: " ")
    }

    func finalResult() -> String {
        finalText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func detectedLanguage(fallback: String?) -> String? {
        _detectedLanguage ?? fallback
    }

    private func updateLanguage(_ language: String?) {
        if let language, !language.isEmpty {
            _detectedLanguage = language
        }
    }
}

// MARK: - Live Session

private struct SonioxLiveTranscriptionConfiguration: Equatable {
    let apiKey: String
    let modelId: String
    let language: String?
    let languageHints: [String]
    let translate: Bool
    let prompt: String?
}

private actor SonioxLiveTranscriptionSession: LiveTranscriptionSession {
    private let logger = Logger(subsystem: "com.typewhisper.soniox", category: "LiveSession")
    private let configuration: SonioxLiveTranscriptionConfiguration
    private let onProgress: @Sendable (String) -> Bool

    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var finalText = ""
    private var interim = ""
    private var detectedLanguage: String?
    private var error: String?
    private var closed = false
    private var receivedFinished = false
    private var receiveLoopTimedOut = false

    init(
        configuration: SonioxLiveTranscriptionConfiguration,
        onProgress: @Sendable @escaping (String) -> Bool
    ) {
        self.configuration = configuration
        self.onProgress = onProgress
    }

    func start() async throws {
        guard let url = URL(string: "wss://stt-rt.soniox.com/transcribe-websocket") else {
            throw PluginTranscriptionError.apiError("Invalid Soniox WebSocket URL")
        }

        let wsTask = URLSession.shared.webSocketTask(with: url)
        wsTask.resume()

        let configString = try Self.configString(for: configuration)
        try await wsTask.send(.string(configString))

        self.wsTask = wsTask
        receiveTask = Task { await self.receiveLoop() }
    }

    func appendAudio(samples: [Float]) async throws {
        guard !closed else { return }
        guard !samples.isEmpty else { return }
        guard let wsTask else {
            throw PluginTranscriptionError.apiError("Soniox live session is not connected")
        }

        let pcmData = SonioxPlugin.floatToPCM16(samples)
        let chunkSize = 8192
        var offset = 0
        while offset < pcmData.count {
            let end = min(offset + chunkSize, pcmData.count)
            try await wsTask.send(.data(pcmData.subdata(in: offset..<end)))
            offset = end
        }
    }

    func finish() async throws -> PluginTranscriptionResult {
        if !closed, let wsTask {
            try? await wsTask.send(.string("{\"type\":\"finalize\"}"))
            try? await wsTask.send(.data(Data()))
            receiveLoopTimedOut = false
            let completed = await waitForReceiveLoopToFinish(timeout: .seconds(2))
            if !completed {
                throw PluginTranscriptionError.apiError("Soniox live finalization timed out")
            }
        }

        let serverError = error
        let text = bestCurrentText()
        let language = detectedLanguage ?? configuration.language
        await closeSocket()

        if let serverError {
            throw PluginTranscriptionError.apiError(serverError)
        }

        return PluginTranscriptionResult(text: text, detectedLanguage: language)
    }

    func cancel() async {
        await closeSocket()
    }

    private static func configString(for configuration: SonioxLiveTranscriptionConfiguration) throws -> String {
        var config: [String: Any] = [
            "api_key": configuration.apiKey,
            "model": configuration.modelId,
            "audio_format": "pcm_s16le",
            "sample_rate": 16000,
            "num_channels": 1,
            "enable_endpoint_detection": true,
        ]

        if !configuration.languageHints.isEmpty {
            config["language_hints"] = configuration.languageHints
        }

        if configuration.translate {
            config["translation"] = [
                "type": "one_way",
                "target_language": "en",
            ]
        }

        if let context = SonioxPlugin.contextPayload(prompt: configuration.prompt) {
            config["context"] = context
        }

        let configData = try JSONSerialization.data(withJSONObject: config)
        guard let configString = String(data: configData, encoding: .utf8) else {
            throw PluginTranscriptionError.apiError("Failed to encode config")
        }
        return configString
    }

    private func receiveLoop() async {
        while !Task.isCancelled {
            guard let wsTask else { return }

            do {
                let message = try await wsTask.receive()
                guard case .string(let text) = message else { continue }
                try await processReceivedText(text)
                if receivedFinished || closed { return }
            } catch {
                if !Task.isCancelled && !closed {
                    self.error = error.localizedDescription
                    logger.error("Soniox live receive error: \(error.localizedDescription)")
                }
                return
            }
        }
    }

    private func processReceivedText(_ text: String) async throws {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        let isFinished = json["finished"] as? Bool == true

        if let errorObj = json["error"] as? [String: Any] {
            let msg = errorObj["message"] as? String ?? "Unknown Soniox error"
            logger.error("Soniox error: \(msg)")
            self.error = msg
            receivedFinished = true
            return
        }

        if let errorCode = json["error_code"] {
            let msg = json["error_message"] as? String ?? "Unknown Soniox error"
            logger.error("Soniox error \(String(describing: errorCode)): \(msg)")
            self.error = msg
            receivedFinished = true
            return
        }

        if let tokens = json["tokens"] as? [[String: Any]] {
            apply(sonioxTranscriptUpdate(from: tokens, translate: configuration.translate))

            let currentText = bestCurrentText()
            if !currentText.isEmpty, onProgress(currentText) == false {
                await closeSocket()
                return
            }
        }

        if isFinished {
            receivedFinished = true
        }
    }

    private func apply(_ update: SonioxTranscriptUpdate) {
        finalText = mergeSonioxFinalText(existing: finalText, incoming: update.finalText)
        interim = update.interimText
        if let language = update.language, !language.isEmpty {
            detectedLanguage = language
        }
    }

    private func bestCurrentText() -> String {
        var parts: [String] = []
        let final = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let interim = self.interim.trimmingCharacters(in: .whitespacesAndNewlines)
        if !final.isEmpty {
            parts.append(final)
        }
        if !interim.isEmpty {
            parts.append(interim)
        }
        return parts.joined(separator: " ")
    }

    private func waitForReceiveLoopToFinish(timeout: Duration) async -> Bool {
        guard let receiveTask else { return true }

        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            await markReceiveLoopTimedOutAndCloseSocket()
        }

        _ = await receiveTask.result
        timeoutTask.cancel()
        return !receiveLoopTimedOut
    }

    private func markReceiveLoopTimedOutAndCloseSocket() async {
        receiveLoopTimedOut = true
        await closeSocket()
    }

    private func closeSocket() async {
        guard !closed else { return }
        closed = true

        let task = wsTask
        wsTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel(with: .normalClosure, reason: nil)
    }
}

// MARK: - Plugin Entry Point

@objc(SonioxPlugin)
final class SonioxPlugin: NSObject, TranscriptionEnginePlugin, LanguageHintTranscriptionEnginePlugin, LiveLanguageHintTranscriptionCapablePlugin, DictionaryTermsCapabilityProviding, DictionaryTermsBudgetProviding, @unchecked Sendable {
    static let pluginId = "com.typewhisper.soniox"
    static let pluginName = "Soniox"

    fileprivate var host: HostServices?
    fileprivate var _apiKey: String?
    fileprivate var _selectedModelId: String?

    private let logger = Logger(subsystem: "com.typewhisper.soniox", category: "Plugin")

    required override init() {
        super.init()
    }

    func activate(host: HostServices) {
        self.host = host
        _apiKey = host.loadSecret(key: "api-key")
        _selectedModelId = host.userDefault(forKey: "selectedModel") as? String
            ?? transcriptionModels.first?.id
    }

    func deactivate() {
        host = nil
    }

    // MARK: - TranscriptionEnginePlugin

    var providerId: String { "soniox" }
    var providerDisplayName: String { "Soniox" }

    var isConfigured: Bool {
        guard let key = _apiKey else { return false }
        return !key.isEmpty
    }

    var transcriptionModels: [PluginModelInfo] {
        [
            PluginModelInfo(id: "stt-rt-v4", displayName: "STT RT v4"),
            PluginModelInfo(id: "stt-rt-preview", displayName: "STT RT Preview"),
        ]
    }

    var selectedModelId: String? { _selectedModelId }

    func selectModel(_ modelId: String) {
        _selectedModelId = modelId
        host?.setUserDefault(modelId, forKey: "selectedModel")
    }

    var supportsTranslation: Bool { true }
    var supportsStreaming: Bool { true }
    var dictionaryTermsSupport: DictionaryTermsSupport { .supported }
    var dictionaryTermsBudget: DictionaryTermsBudget { DictionaryTermsBudget(maxTotalChars: 10_000) }

    var supportedLanguages: [String] { sonioxSupportedLanguages }

    // MARK: - Transcription (REST Fallback)

    func transcribe(audio: AudioData, language: String?, translate: Bool, prompt: String?) async throws -> PluginTranscriptionResult {
        guard let apiKey = _apiKey, !apiKey.isEmpty else {
            throw PluginTranscriptionError.notConfigured
        }

        return try await transcribeREST(
            audio: audio,
            language: language,
            translate: translate,
            apiKey: apiKey,
            prompt: prompt
        )
    }

    func transcribe(
        audio: AudioData,
        languageSelection: PluginLanguageSelection,
        translate: Bool,
        prompt: String?
    ) async throws -> PluginTranscriptionResult {
        guard let apiKey = _apiKey, !apiKey.isEmpty else {
            throw PluginTranscriptionError.notConfigured
        }

        let effectiveHints = resolvedLanguageHints(
            requestedLanguage: languageSelection.requestedLanguage,
            languageHints: languageSelection.languageHints
        )

        return try await transcribeREST(
            audio: audio,
            language: languageSelection.requestedLanguage,
            languageHints: effectiveHints,
            translate: translate,
            apiKey: apiKey,
            prompt: prompt
        )
    }

    // MARK: - Transcription (WebSocket Streaming)

    func transcribe(
        audio: AudioData,
        language: String?,
        translate: Bool,
        prompt: String?,
        onProgress: @Sendable @escaping (String) -> Bool
    ) async throws -> PluginTranscriptionResult {
        guard let apiKey = _apiKey, !apiKey.isEmpty else {
            throw PluginTranscriptionError.notConfigured
        }
        guard let modelId = _selectedModelId else {
            throw PluginTranscriptionError.noModelSelected
        }

        do {
            return try await transcribeWebSocket(
                audio: audio, language: language, translate: translate,
                modelId: modelId, prompt: prompt, apiKey: apiKey, onProgress: onProgress
            )
        } catch {
            logger.warning("WebSocket streaming failed, falling back to REST: \(error.localizedDescription)")
            return try await transcribeREST(
                audio: audio,
                language: language,
                translate: translate,
                apiKey: apiKey,
                prompt: prompt
            )
        }
    }

    func transcribe(
        audio: AudioData,
        languageSelection: PluginLanguageSelection,
        translate: Bool,
        prompt: String?,
        onProgress: @Sendable @escaping (String) -> Bool
    ) async throws -> PluginTranscriptionResult {
        guard let apiKey = _apiKey, !apiKey.isEmpty else {
            throw PluginTranscriptionError.notConfigured
        }
        guard let modelId = _selectedModelId else {
            throw PluginTranscriptionError.noModelSelected
        }

        let effectiveHints = resolvedLanguageHints(
            requestedLanguage: languageSelection.requestedLanguage,
            languageHints: languageSelection.languageHints
        )

        do {
            return try await transcribeWebSocket(
                audio: audio,
                language: languageSelection.requestedLanguage,
                languageHints: effectiveHints,
                translate: translate,
                modelId: modelId,
                prompt: prompt,
                apiKey: apiKey,
                onProgress: onProgress
            )
        } catch {
            logger.warning("WebSocket streaming failed, falling back to REST: \(error.localizedDescription)")
            return try await transcribeREST(
                audio: audio,
                language: languageSelection.requestedLanguage,
                languageHints: effectiveHints,
                translate: translate,
                apiKey: apiKey,
                prompt: prompt
            )
        }
    }

    // MARK: - Live Transcription

    func createLiveTranscriptionSession(
        language: String?,
        translate: Bool,
        prompt: String?,
        onProgress: @Sendable @escaping (String) -> Bool
    ) async throws -> any LiveTranscriptionSession {
        guard let apiKey = _apiKey, !apiKey.isEmpty else {
            throw PluginTranscriptionError.notConfigured
        }
        guard let modelId = _selectedModelId else {
            throw PluginTranscriptionError.noModelSelected
        }

        let effectiveHints = resolvedLanguageHints(requestedLanguage: language, languageHints: [])
        let session = SonioxLiveTranscriptionSession(
            configuration: SonioxLiveTranscriptionConfiguration(
                apiKey: apiKey,
                modelId: modelId,
                language: language,
                languageHints: effectiveHints,
                translate: translate,
                prompt: prompt
            ),
            onProgress: onProgress
        )
        try await session.start()
        return session
    }

    func createLiveTranscriptionSession(
        languageSelection: PluginLanguageSelection,
        translate: Bool,
        prompt: String?,
        onProgress: @Sendable @escaping (String) -> Bool
    ) async throws -> any LiveTranscriptionSession {
        guard let apiKey = _apiKey, !apiKey.isEmpty else {
            throw PluginTranscriptionError.notConfigured
        }
        guard let modelId = _selectedModelId else {
            throw PluginTranscriptionError.noModelSelected
        }

        let effectiveHints = resolvedLanguageHints(
            requestedLanguage: languageSelection.requestedLanguage,
            languageHints: languageSelection.languageHints
        )
        let session = SonioxLiveTranscriptionSession(
            configuration: SonioxLiveTranscriptionConfiguration(
                apiKey: apiKey,
                modelId: modelId,
                language: languageSelection.requestedLanguage,
                languageHints: effectiveHints,
                translate: translate,
                prompt: prompt
            ),
            onProgress: onProgress
        )
        try await session.start()
        return session
    }

    // MARK: - WebSocket Implementation

    private func transcribeWebSocket(
        audio: AudioData,
        language: String?,
        languageHints: [String] = [],
        translate: Bool,
        modelId: String,
        prompt: String?,
        apiKey: String,
        onProgress: @Sendable @escaping (String) -> Bool
    ) async throws -> PluginTranscriptionResult {
        guard let url = URL(string: "wss://stt-rt.soniox.com/transcribe-websocket") else {
            throw PluginTranscriptionError.apiError("Invalid Soniox WebSocket URL")
        }

        let wsTask = URLSession.shared.webSocketTask(with: url)
        wsTask.resume()

        // Send config message with API key (Soniox auth is in the first message)
        var config: [String: Any] = [
            "api_key": apiKey,
            "model": modelId,
            "audio_format": "s16le",
            "sample_rate": 16000,
            "num_channels": 1,
            "enable_endpoint_detection": true,
        ]

        let effectiveHints = resolvedLanguageHints(requestedLanguage: language, languageHints: languageHints)
        if !effectiveHints.isEmpty {
            config["language_hints"] = effectiveHints
        }

        if translate {
            config["translation"] = [
                "type": "one_way",
                "target_language": "en",
            ]
        }
        if let context = Self.contextPayload(prompt: prompt) {
            config["context"] = context
        }

        let configData = try JSONSerialization.data(withJSONObject: config)
        guard let configString = String(data: configData, encoding: .utf8) else {
            throw PluginTranscriptionError.apiError("Failed to encode config")
        }
        try await wsTask.send(.string(configString))

        // Receive loop
        let collector = TranscriptCollector()
        let loggerRef = self.logger
        let isTranslating = translate

        let receiveTask = Task {
            do {
                while !Task.isCancelled {
                    let message = try await wsTask.receive()

                    guard case .string(let text) = message else { continue }

                    guard let data = text.data(using: .utf8),
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        continue
                    }

                    // Check for finished signal
                    if json["finished"] as? Bool == true { break }

                    // Check for error
                    if let errorObj = json["error"] as? [String: Any] {
                        let msg = errorObj["message"] as? String ?? "Unknown Soniox error"
                        loggerRef.error("Soniox error: \(msg)")
                        await collector.setError(msg)
                        break
                    }

                    // Parse tokens
                    guard let tokens = json["tokens"] as? [[String: Any]] else { continue }

                    let update = sonioxTranscriptUpdate(from: tokens, translate: isTranslating)
                    await collector.apply(update)

                    let currentText = await collector.currentText()
                    if !currentText.isEmpty {
                        _ = onProgress(currentText)
                    }
                }
            } catch {
                loggerRef.error("WebSocket receive error: \(error.localizedDescription)")
            }
        }

        // Send audio as binary frames
        let pcmData = Self.floatToPCM16(audio.samples)
        let chunkSize = 8192
        var offset = 0

        defer { receiveTask.cancel() }

        while offset < pcmData.count {
            let end = min(offset + chunkSize, pcmData.count)
            let chunk = pcmData.subdata(in: offset..<end)
            try await wsTask.send(.data(chunk))
            offset = end
        }

        // Finalize pending tokens and signal end of audio
        try await wsTask.send(.string("{\"type\":\"finalize\"}"))
        try await wsTask.send(.data(Data()))

        // Wait for server to finish
        _ = await receiveTask.result

        wsTask.cancel(with: .normalClosure, reason: nil)

        // Check for server-side errors (e.g. invalid API key)
        if let error = await collector.error {
            throw PluginTranscriptionError.apiError(error)
        }

        let finalText = await collector.finalResult()
        let detectedLanguage = await collector.detectedLanguage(fallback: language)
        return PluginTranscriptionResult(text: finalText, detectedLanguage: detectedLanguage)
    }

    // MARK: - REST Implementation (4-Step Async)

    private func transcribeREST(
        audio: AudioData,
        language: String?,
        languageHints: [String] = [],
        translate: Bool,
        apiKey: String,
        prompt: String?
    ) async throws -> PluginTranscriptionResult {
        let fileId = try await uploadFile(wavData: audio.wavData, apiKey: apiKey)
        let transcriptionId = try await createTranscription(
            fileId: fileId,
            language: language,
            languageHints: languageHints,
            translate: translate,
            apiKey: apiKey,
            prompt: prompt
        )
        try await pollUntilCompleted(id: transcriptionId, apiKey: apiKey)
        return try await fetchTranscript(id: transcriptionId, apiKey: apiKey, language: language)
    }

    private func uploadFile(wavData: Data, apiKey: String) async throws -> String {
        guard let url = URL(string: "https://api.soniox.com/v1/files") else {
            throw PluginTranscriptionError.apiError("Invalid upload URL")
        }

        let boundary = UUID().uuidString
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wavData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await PluginHTTPClient.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw PluginTranscriptionError.apiError("No HTTP response")
        }

        switch httpResponse.statusCode {
        case 200, 201: break
        case 401: throw PluginTranscriptionError.invalidApiKey
        case 413: throw PluginTranscriptionError.fileTooLarge
        case 429: throw PluginTranscriptionError.rateLimited
        default:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw PluginTranscriptionError.apiError("Upload failed HTTP \(httpResponse.statusCode): \(body)")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fileId = json["id"] as? String else {
            throw PluginTranscriptionError.apiError("Invalid upload response")
        }

        return fileId
    }

    private func createTranscription(
        fileId: String,
        language: String?,
        languageHints: [String] = [],
        translate: Bool,
        apiKey: String,
        prompt: String?
    ) async throws -> String {
        guard let url = URL(string: "https://api.soniox.com/v1/transcriptions") else {
            throw PluginTranscriptionError.apiError("Invalid transcriptions URL")
        }

        var body: [String: Any] = [
            "file_id": fileId,
            "model": "stt-async-v4",
        ]

        let effectiveHints = resolvedLanguageHints(requestedLanguage: language, languageHints: languageHints)
        if !effectiveHints.isEmpty {
            body["language_hints"] = effectiveHints
        }

        if translate {
            body["translation"] = [
                "type": "one_way",
                "target_language": "en",
            ]
        }
        if let context = Self.contextPayload(prompt: prompt) {
            body["context"] = context
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 30

        let (data, response) = try await PluginHTTPClient.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw PluginTranscriptionError.apiError("No HTTP response")
        }

        switch httpResponse.statusCode {
        case 200, 201: break
        case 401: throw PluginTranscriptionError.invalidApiKey
        case 429: throw PluginTranscriptionError.rateLimited
        default:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw PluginTranscriptionError.apiError("Create transcription failed HTTP \(httpResponse.statusCode): \(body)")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["id"] as? String else {
            throw PluginTranscriptionError.apiError("Invalid transcription creation response")
        }

        return id
    }

    fileprivate static func contextPayload(prompt: String?) -> [String: Any]? {
        let terms = PluginDictionaryTerms.terms(fromPrompt: prompt)
        guard !terms.isEmpty else { return nil }
        return ["terms": terms]
    }

    private func resolvedLanguageHints(requestedLanguage: String?, languageHints: [String]) -> [String] {
        if !languageHints.isEmpty {
            return languageHints
        }
        if let requestedLanguage, !requestedLanguage.isEmpty {
            return [requestedLanguage]
        }
        return []
    }

    private func pollUntilCompleted(id: String, apiKey: String) async throws {
        guard let url = URL(string: "https://api.soniox.com/v1/transcriptions/\(id)") else {
            throw PluginTranscriptionError.apiError("Invalid poll URL")
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        for _ in 0..<300 {
            try await Task.sleep(for: .seconds(1))

            let (data, response) = try await PluginHTTPClient.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                continue
            }

            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let status = json["status"] as? String else {
                continue
            }

            switch status {
            case "completed":
                return
            case "error", "failed":
                // Try multiple error field formats
                let errorMsg: String
                if let errStr = json["error"] as? String {
                    errorMsg = errStr
                } else if let errObj = json["error"] as? [String: Any], let msg = errObj["message"] as? String {
                    errorMsg = msg
                } else if let errMsg = json["error_message"] as? String {
                    errorMsg = errMsg
                } else {
                    // Log full response for debugging
                    let responseStr = String(data: data, encoding: .utf8) ?? ""
                    logger.error("Soniox transcription failed, full response: \(responseStr)")
                    errorMsg = "Transcription failed (status: \(status))"
                }
                throw PluginTranscriptionError.apiError(errorMsg)
            default:
                continue
            }
        }

        throw PluginTranscriptionError.apiError("Transcription timed out after 5 minutes")
    }

    private func fetchTranscript(id: String, apiKey: String, language: String?) async throws -> PluginTranscriptionResult {
        guard let url = URL(string: "https://api.soniox.com/v1/transcriptions/\(id)/transcript") else {
            throw PluginTranscriptionError.apiError("Invalid transcript URL")
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30

        let (data, response) = try await PluginHTTPClient.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw PluginTranscriptionError.apiError("No HTTP response")
        }

        guard httpResponse.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw PluginTranscriptionError.apiError("Fetch transcript failed HTTP \(httpResponse.statusCode): \(body)")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PluginTranscriptionError.apiError("Invalid transcript response")
        }

        // Extract full text from tokens or top-level text field
        let text: String
        if let tokens = json["tokens"] as? [[String: Any]] {
            text = tokens.compactMap { ($0["text"] as? String).flatMap(sonioxTranscriptTokenText) }.joined()
        } else {
            text = sanitizeSonioxTranscript(json["text"] as? String ?? "")
        }

        return PluginTranscriptionResult(text: text, detectedLanguage: language)
    }

    // MARK: - Audio Conversion

    fileprivate static func floatToPCM16(_ samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            var int16 = Int16(clamped * 32767.0)
            withUnsafeBytes(of: &int16) { data.append(contentsOf: $0) }
        }
        return data
    }

    // MARK: - API Key Validation

    fileprivate func validateApiKey(_ key: String) async -> Bool {
        guard let url = URL(string: "https://api.soniox.com/v1/files") else { return false }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10

        do {
            let (_, response) = try await PluginHTTPClient.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            return httpResponse.statusCode == 200
        } catch {
            return false
        }
    }

    // MARK: - Settings View

    var settingsView: AnyView? {
        AnyView(SonioxSettingsView(plugin: self))
    }

    // MARK: - Internal Methods for Settings

    fileprivate func setApiKey(_ key: String) {
        _apiKey = key
        if let host {
            do {
                try host.storeSecret(key: "api-key", value: key)
            } catch {
                print("[SonioxPlugin] Failed to store API key: \(error)")
            }
            host.notifyCapabilitiesChanged()
        }
    }

    fileprivate func removeApiKey() {
        _apiKey = nil
        if let host {
            do {
                try host.storeSecret(key: "api-key", value: "")
            } catch {
                print("[SonioxPlugin] Failed to delete API key: \(error)")
            }
            host.notifyCapabilitiesChanged()
        }
    }
}

// MARK: - Settings View

private struct SonioxSettingsView: View {
    let plugin: SonioxPlugin
    @State private var apiKeyInput = ""
    @State private var isValidating = false
    @State private var validationResult: Bool?
    @State private var showApiKey = false
    @State private var selectedModel: String = ""
    private let bundle = Bundle(for: SonioxPlugin.self)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // API Key Section
            VStack(alignment: .leading, spacing: 8) {
                Text("API Key", bundle: bundle)
                    .font(.headline)

                HStack(spacing: 8) {
                    if showApiKey {
                        TextField("API Key", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                    } else {
                        SecureField("API Key", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        showApiKey.toggle()
                    } label: {
                        Image(systemName: showApiKey ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)

                    if plugin.isConfigured {
                        Button(String(localized: "Remove", bundle: bundle)) {
                            apiKeyInput = ""
                            validationResult = nil
                            plugin.removeApiKey()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .foregroundStyle(.red)
                    } else {
                        Button(String(localized: "Save", bundle: bundle)) {
                            saveApiKey()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if isValidating {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.small)
                        Text("Validating...", bundle: bundle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if let result = validationResult {
                    HStack(spacing: 4) {
                        Image(systemName: result ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(result ? .green : .red)
                        Text(result ? String(localized: "Valid API Key", bundle: bundle) : String(localized: "Invalid API Key", bundle: bundle))
                            .font(.caption)
                            .foregroundStyle(result ? .green : .red)
                    }
                }
            }

            if plugin.isConfigured {
                Divider()

                // Model Selection
                VStack(alignment: .leading, spacing: 8) {
                    Text("Model", bundle: bundle)
                        .font(.headline)

                    Picker("Model", selection: $selectedModel) {
                        ForEach(plugin.transcriptionModels, id: \.id) { model in
                            Text(model.displayName).tag(model.id)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: selectedModel) {
                        plugin.selectModel(selectedModel)
                    }
                }
            }

            Text("API keys are stored securely in the Keychain", bundle: bundle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .onAppear {
            if let key = plugin._apiKey, !key.isEmpty {
                apiKeyInput = key
            }
            selectedModel = plugin.selectedModelId ?? plugin.transcriptionModels.first?.id ?? ""
        }
    }

    private func saveApiKey() {
        let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return }

        plugin.setApiKey(trimmedKey)

        isValidating = true
        validationResult = nil
        Task {
            let isValid = await plugin.validateApiKey(trimmedKey)
            await MainActor.run {
                isValidating = false
                validationResult = isValid
            }
        }
    }
}
