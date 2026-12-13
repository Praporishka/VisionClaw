import Foundation
import SwiftUI

@MainActor
class GeminiSessionViewModel: ObservableObject {
  @Published var isGeminiActive: Bool = false
  @Published var connectionState: GeminiConnectionState = .disconnected
  @Published var isModelSpeaking: Bool = false
  @Published var errorMessage: String?
  @Published var userTranscript: String = ""
  @Published var aiTranscript: String = ""
  @Published var toolCallStatus: ToolCallStatus = .idle
  @Published var openClawConnectionState: OpenClawConnectionState = .notConfigured
  @Published var lastVoiceToVoiceMs: Int?
  @Published var localBargeInFlash = false
  @Published var echoCancellationOn: Bool?
  @Published var isReconnecting = false
  @Published var activeProvider: AIProvider = SettingsManager.shared.aiProvider

  private let geminiService = GeminiLiveService()
  private let openAIService = OpenAIRealtimeService()
  private let openClawBridge = OpenClawBridge()
  private var toolCallRouter: ToolCallRouter?
  private var cameraStillProvider: (() async -> UIImage?)?
  private let audioManager = AudioManager()
  private let eventClient = OpenClawEventClient()
  private var lastVideoFrameTime: Date = .distantPast
  private var stateObservation: Task<Void, Never>?
  private var isManualStop = false
  private var reconnectAttempts = 0
  private let maxAutoReconnects = 5

  var streamingMode: StreamingMode = .glasses

  /// Switches between Gemini and ChatGPT seamlessly — even mid-call (preserving conversation history).
  func switchProvider(to newProvider: AIProvider) {
    SettingsManager.shared.aiProvider = newProvider
    activeProvider = newProvider
    if isGeminiActive {
      let wasActive = true
      stopSession()
      if wasActive {
        Task {
          try? await Task.sleep(nanoseconds: 250_000_000)
          await startSession()
        }
      }
    }
  }

  func startSession() async {
    guard !isGeminiActive else { return }
    isManualStop = false
    reconnectAttempts = 0
    activeProvider = SettingsManager.shared.aiProvider
    SmartDeviceTools.shared.requestPermissionsUpfrontIfNeeded()

    if activeProvider == .gemini {
      guard GeminiConfig.isConfigured else {
        errorMessage = "Ключ Gemini API не задан. Нажмите ⚙️ (Настройки) и вставьте ключ из aistudio.google.com/apikey"
        return
      }
    } else {
      let openAIKey = SettingsManager.shared.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !openAIKey.isEmpty else {
        errorMessage = "Ключ ChatGPT (OpenAI API) не задан. Нажмите ⚙️ (Настройки) и вставьте ключ sk-... из platform.openai.com"
        return
      }
    }

    isGeminiActive = true

    // Wire audio capture -> active provider
    audioManager.onAudioCaptured = { [weak self] data in
      guard let self else { return }
      Task { @MainActor in
        let speakerOnPhone = self.streamingMode == .iPhone || SettingsManager.shared.speakerOutputEnabled
        if speakerOnPhone && !self.audioManager.echoCancellationActive
          && self.audioManager.isSpeakerActive { return }
        if self.activeProvider == .gemini {
          self.geminiService.sendAudio(data: data)
        } else {
          self.openAIService.sendAudio16kHz(data)
        }
      }
    }

    audioManager.onVoiceToVoiceLatency = { [weak self] seconds in
      Task { @MainActor in self?.lastVoiceToVoiceMs = Int(seconds * 1000) }
    }

    audioManager.onLocalBargeIn = { [weak self] in
      Task { @MainActor in
        self?.localBargeInFlash = true
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        self?.localBargeInFlash = false
      }
    }

    let handleAudioOut: (Data) -> Void = { [weak self] data in
      self?.audioManager.playAudio(data: data)
    }
    let handleInterrupt: () -> Void = { [weak self] in
      self?.audioManager.stopPlayback()
    }
    let handleTurnComplete: () -> Void = { [weak self] in
      guard let self else { return }
      Task { @MainActor in
        if !self.userTranscript.isEmpty {
          MemoryStore.shared.recordTurn(role: "Вы", text: self.userTranscript)
        }
        if !self.aiTranscript.isEmpty {
          let tag = self.activeProvider == .openai ? "ChatGPT" : "Gemini"
          MemoryStore.shared.recordTurn(role: tag, text: self.aiTranscript)
        }
        self.userTranscript = ""
      }
    }
    let handleInputText: (String) -> Void = { [weak self] text in
      guard let self else { return }
      Task { @MainActor in
        self.userTranscript = Self.tidyCJK(self.userTranscript + text)
        self.aiTranscript = ""
      }
    }
    let handleOutputText: (String) -> Void = { [weak self] text in
      guard let self else { return }
      Task { @MainActor in
        self.aiTranscript = Self.tidyCJK(self.aiTranscript + text)
      }
    }
    let handleDisconnect: (String?) -> Void = { [weak self] reason in
      guard let self else { return }
      Task { @MainActor in
        await self.handleUnexpectedDisconnect(reason: reason)
      }
    }

    geminiService.onAudioReceived = handleAudioOut
    geminiService.onInterrupted = handleInterrupt
    geminiService.onTurnComplete = handleTurnComplete
    geminiService.onInputTranscription = handleInputText
    geminiService.onOutputTranscription = handleOutputText
    geminiService.onDisconnected = handleDisconnect

    openAIService.onAudioReceived = handleAudioOut
    openAIService.onInterrupted = handleInterrupt
    openAIService.onTurnComplete = handleTurnComplete
    openAIService.onInputTranscription = handleInputText
    openAIService.onOutputTranscription = handleOutputText
    openAIService.onDisconnected = handleDisconnect

    await openClawBridge.checkConnection()
    openClawBridge.resetSession()

    toolCallRouter = ToolCallRouter(bridge: openClawBridge)
    wireCameraIntoRouter()
    wireServiceToolCallbacks()

    stateObservation = Task { [weak self] in
      guard let self else { return }
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 100_000_000)
        guard !Task.isCancelled else { break }
        if self.activeProvider == .gemini {
          self.connectionState = self.geminiService.connectionState
          self.isModelSpeaking = self.geminiService.isModelSpeaking
        } else {
          self.connectionState = self.openAIService.connectionState
          self.isModelSpeaking = self.openAIService.isModelSpeaking
        }
        self.toolCallStatus = self.openClawBridge.lastToolCallStatus
        self.openClawConnectionState = self.openClawBridge.connectionState
      }
    }

    do {
      try audioManager.setupAudioSession(useIPhoneMode: streamingMode == .iPhone)
    } catch {
      errorMessage = "Ошибка настройки аудио: \(error.localizedDescription)"
      isGeminiActive = false
      return
    }

    let setupOk: Bool
    if activeProvider == .gemini {
      setupOk = await geminiService.connect()
    } else {
      setupOk = await openAIService.connect()
    }

    if !setupOk {
      let currentState = activeProvider == .gemini ? geminiService.connectionState : openAIService.connectionState
      let msg: String
      if case .error(let err) = currentState {
        msg = err
      } else {
        msg = "Не удалось подключиться к \(activeProvider.shortLabel) (проверьте VPN и API-ключ)"
      }
      errorMessage = msg
      geminiService.disconnect()
      openAIService.disconnect()
      stateObservation?.cancel()
      stateObservation = nil
      isGeminiActive = false
      connectionState = .disconnected
      return
    }

    do {
      try audioManager.startCapture()
      echoCancellationOn = audioManager.echoCancellationActive
    } catch {
      errorMessage = "Ошибка микрофона: \(error.localizedDescription)"
      geminiService.disconnect()
      openAIService.disconnect()
      stateObservation?.cancel()
      stateObservation = nil
      isGeminiActive = false
      connectionState = .disconnected
      return
    }

    if SettingsManager.shared.proactiveNotificationsEnabled && activeProvider == .gemini {
      eventClient.onNotification = { [weak self] text in
        guard let self else { return }
        Task { @MainActor in
          guard self.isGeminiActive, self.connectionState == .ready else { return }
          self.geminiService.sendTextMessage(text)
        }
      }
      eventClient.connect()
    }
  }

  private func handleUnexpectedDisconnect(reason: String?) async {
    guard isGeminiActive, !isManualStop else { return }
    if !userTranscript.isEmpty {
      MemoryStore.shared.recordTurn(role: "Вы", text: userTranscript)
      userTranscript = ""
    }
    if !aiTranscript.isEmpty {
      let tag = activeProvider == .openai ? "ChatGPT" : "Gemini"
      MemoryStore.shared.recordTurn(role: tag, text: aiTranscript)
      aiTranscript = ""
    }

    if SettingsManager.shared.autoReconnectEnabled && reconnectAttempts < maxAutoReconnects {
      reconnectAttempts += 1
      isReconnecting = true
      NSLog("[AI] Auto-reconnecting %@ (%d/%d) after: %@",
            activeProvider.shortLabel, reconnectAttempts, maxAutoReconnects, reason ?? "disconnect")
      if activeProvider == .gemini {
        geminiService.disconnect()
      } else {
        openAIService.disconnect()
      }
      try? await Task.sleep(nanoseconds: 650_000_000)
      guard isGeminiActive, !isManualStop else { return }

      wireServiceToolCallbacks()
      let ok = activeProvider == .gemini
        ? await geminiService.connect()
        : await openAIService.connect()
      isReconnecting = false
      if ok {
        reconnectAttempts = 0
        NSLog("[AI] Auto-reconnect succeeded!")
        return
      }
    }

    isReconnecting = false
    stopSession()
    errorMessage = "Связь с \(activeProvider.shortLabel) потеряна: \(reason ?? "Проверьте интернет и VPN")"
  }

  static func tidyCJK(_ text: String) -> String {
    text.replacingOccurrences(
      of: "(?<=[\\p{Han}\\u3000-\\u303F\\uFF00-\\uFF65])\\s+(?=[\\p{Han}\\u3000-\\u303F\\uFF00-\\uFF65])",
      with: "",
      options: .regularExpression)
  }

  private func wireServiceToolCallbacks() {
    geminiService.onToolCall = { [weak self] toolCall in
      guard let self else { return }
      Task { @MainActor in
        for call in toolCall.functionCalls {
          self.toolCallRouter?.handleToolCall(call) { [weak self] response in
            self?.geminiService.sendToolResponse(response)
          }
        }
      }
    }

    geminiService.onToolCallCancellation = { [weak self] cancellation in
      guard let self else { return }
      Task { @MainActor in
        self.toolCallRouter?.cancelToolCalls(ids: cancellation.ids)
      }
    }

    openAIService.onToolCall = { [weak self] toolCall in
      guard let self else { return }
      Task { @MainActor in
        for call in toolCall.functionCalls {
          self.toolCallRouter?.handleToolCall(call) { [weak self] response in
            // Extract inner response dict from Gemini toolResponse wrapper for OpenAI function_call_output
            let inner: [String: Any]
            if let tr = response["toolResponse"] as? [String: Any],
               let fr = (tr["functionResponses"] as? [[String: Any]])?.first,
               let respDict = fr["response"] as? [String: Any] {
              inner = respDict
            } else {
              inner = response
            }
            self?.openAIService.sendFunctionCallOutput(callId: call.id, outputDict: inner)
          }
        }
      }
    }
  }

  func stopSession() {
    isManualStop = true
    isReconnecting = false
    if !userTranscript.isEmpty {
      MemoryStore.shared.recordTurn(role: "Вы", text: userTranscript)
    }
    if !aiTranscript.isEmpty {
      let tag = activeProvider == .openai ? "ChatGPT" : "Gemini"
      MemoryStore.shared.recordTurn(role: tag, text: aiTranscript)
    }
    openClawBridge.flushSessionContext()
    eventClient.disconnect()
    toolCallRouter?.cancelAll()
    toolCallRouter = nil
    audioManager.stopCapture()
    geminiService.disconnect()
    openAIService.disconnect()
    stateObservation?.cancel()
    stateObservation = nil
    isGeminiActive = false
    connectionState = .disconnected
    isModelSpeaking = false
    userTranscript = ""
    aiTranscript = ""
    toolCallStatus = .idle
    echoCancellationOn = nil
  }

  func attachCamera(captureStill: @escaping () async -> UIImage?) {
    cameraStillProvider = captureStill
    wireCameraIntoRouter()
  }

  private func wireCameraIntoRouter() {
    guard let router = toolCallRouter, let provider = cameraStillProvider else { return }
    router.captureStill = provider
    router.sendStill = { [weak self] image in
      guard let self else { return }
      if self.activeProvider == .gemini {
        self.geminiService.sendVideoFrame(image: image, quality: GeminiConfig.stillJPEGQuality, fullResolution: true)
      } else {
        self.openAIService.sendVideoFrame(image: image, quality: GeminiConfig.stillJPEGQuality, fullResolution: true)
      }
    }
  }

  func sendVideoFrameIfThrottled(image: UIImage) {
    guard SettingsManager.shared.videoStreamingEnabled else { return }
    guard isGeminiActive, connectionState == .ready else { return }
    let now = Date()
    guard now.timeIntervalSince(lastVideoFrameTime) >= GeminiConfig.videoFrameInterval else { return }
    lastVideoFrameTime = now
    if activeProvider == .gemini {
      geminiService.sendVideoFrame(image: image)
    } else {
      openAIService.sendVideoFrame(image: image)
    }
  }
}
