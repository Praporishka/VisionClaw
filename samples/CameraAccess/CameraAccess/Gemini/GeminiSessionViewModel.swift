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
  /// nil until capture starts; then whether hardware echo cancellation engaged
  /// this session. Shown on screen because it varies run to run on this beta.
  @Published var echoCancellationOn: Bool?
  private let geminiService = GeminiLiveService()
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
  @Published var isReconnecting = false

  var streamingMode: StreamingMode = .glasses

  func startSession() async {
    guard !isGeminiActive else { return }
    isManualStop = false
    reconnectAttempts = 0
    SmartDeviceTools.shared.requestPermissionsUpfrontIfNeeded()

    guard GeminiConfig.isConfigured else {
      errorMessage = "API-ключ Gemini не задан. Нажмите ⚙️ (Настройки) и вставьте ключ из aistudio.google.com/apikey"
      return
    }

    isGeminiActive = true

    // Wire audio callbacks
    audioManager.onAudioCaptured = { [weak self] data in
      guard let self else { return }
      Task { @MainActor in
        // With hardware echo cancellation the mic streams continuously and the
        // server's VAD owns turn-taking -- that is what makes interruption
        // work. Without it (VPIO unsupported or failed), the raw loudspeaker
        // feed reaches the model as its own voice, so fall back to half-duplex:
        // mute while it speaks. Worse than barge-in, but never a feedback loop.
        let speakerOnPhone = self.streamingMode == .iPhone || SettingsManager.shared.speakerOutputEnabled
        if speakerOnPhone && !self.audioManager.echoCancellationActive
          && self.audioManager.isSpeakerActive { return }
        self.geminiService.sendAudio(data: data)
      }
    }

    geminiService.onAudioReceived = { [weak self] data in
      self?.audioManager.playAudio(data: data)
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

    geminiService.onInterrupted = { [weak self] in
      self?.audioManager.stopPlayback()
    }

    geminiService.onTurnComplete = { [weak self] in
      guard let self else { return }
      Task { @MainActor in
        if !self.userTranscript.isEmpty {
          MemoryStore.shared.recordTurn(role: "Вы", text: self.userTranscript)
        }
        if !self.aiTranscript.isEmpty {
          MemoryStore.shared.recordTurn(role: "ИИ", text: self.aiTranscript)
        }
        self.userTranscript = ""
      }
    }

    geminiService.onInputTranscription = { [weak self] text in
      guard let self else { return }
      Task { @MainActor in
        self.userTranscript = Self.tidyCJK(self.userTranscript + text)
        self.aiTranscript = ""
      }
    }

    geminiService.onOutputTranscription = { [weak self] text in
      guard let self else { return }
      Task { @MainActor in
        self.aiTranscript = Self.tidyCJK(self.aiTranscript + text)
      }
    }

    // Handle unexpected disconnection with automatic seamless reconnect
    geminiService.onDisconnected = { [weak self] reason in
      guard let self else { return }
      Task { @MainActor in
        guard self.isGeminiActive, !self.isManualStop else { return }
        // Flush any partial transcripts into MemoryStore before reconnecting
        if !self.userTranscript.isEmpty {
          MemoryStore.shared.recordTurn(role: "Вы", text: self.userTranscript)
          self.userTranscript = ""
        }
        if !self.aiTranscript.isEmpty {
          MemoryStore.shared.recordTurn(role: "ИИ", text: self.aiTranscript)
          self.aiTranscript = ""
        }

        if SettingsManager.shared.autoReconnectEnabled && self.reconnectAttempts < self.maxAutoReconnects {
          self.reconnectAttempts += 1
          self.isReconnecting = true
          NSLog("[Gemini] Auto-reconnecting (%d/%d) after: %@",
                self.reconnectAttempts, self.maxAutoReconnects, reason ?? "disconnect")
          self.geminiService.disconnect()
          try? await Task.sleep(nanoseconds: 600_000_000)
          guard self.isGeminiActive, !self.isManualStop else { return }

          // Re-attach callbacks cleared by disconnect()
          self.wireServiceToolCallbacks()
          let ok = await self.geminiService.connect()
          self.isReconnecting = false
          if ok {
            self.reconnectAttempts = 0
            NSLog("[Gemini] Auto-reconnect succeeded!")
            return
          }
        }

        self.isReconnecting = false
        self.stopSession()
        self.errorMessage = "Связь потеряна: \(reason ?? "Неизвестная ошибка")"
      }
    }

    // Check OpenClaw connectivity and start fresh session
    await openClawBridge.checkConnection()
    openClawBridge.resetSession()

    // Wire tool call handling
    toolCallRouter = ToolCallRouter(bridge: openClawBridge)
    wireCameraIntoRouter()
    wireServiceToolCallbacks()

    // Observe service state
    stateObservation = Task { [weak self] in
      guard let self else { return }
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
        guard !Task.isCancelled else { break }
        self.connectionState = self.geminiService.connectionState
        self.isModelSpeaking = self.geminiService.isModelSpeaking
        self.toolCallStatus = self.openClawBridge.lastToolCallStatus
        self.openClawConnectionState = self.openClawBridge.connectionState
      }
    }

    // Setup audio
    do {
      try audioManager.setupAudioSession(useIPhoneMode: streamingMode == .iPhone)
    } catch {
      errorMessage = "Ошибка настройки аудио: \(error.localizedDescription)"
      isGeminiActive = false
      return
    }

    // Connect to Gemini and wait for setupComplete
    let setupOk = await geminiService.connect()

    if !setupOk {
      let msg: String
      if case .error(let err) = geminiService.connectionState {
        msg = err
      } else {
        msg = "Не удалось подключиться к Gemini (проверьте VPN и API-ключ)"
      }
      errorMessage = msg
      geminiService.disconnect()
      stateObservation?.cancel()
      stateObservation = nil
      isGeminiActive = false
      connectionState = .disconnected
      return
    }

    // Start mic capture
    do {
      try audioManager.startCapture()
      echoCancellationOn = audioManager.echoCancellationActive
    } catch {
      errorMessage = "Ошибка микрофона: \(error.localizedDescription)"
      geminiService.disconnect()
      stateObservation?.cancel()
      stateObservation = nil
      isGeminiActive = false
      connectionState = .disconnected
      return
    }

    // Connect to OpenClaw event stream for proactive notifications
    if SettingsManager.shared.proactiveNotificationsEnabled {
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

  /// Live transcription arrives in word-segmented chunks with separator
  /// spaces, ASR-style. Between Latin words that is correct; between CJK
  /// characters it renders as arbitrary gaps mid-sentence. Collapse spaces
  /// whose both neighbors are CJK (or CJK punctuation), keep the rest --
  /// "Hypervolt Go 3" stays spaced, "你手里 拿的" does not.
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
  }

  func stopSession() {
    isManualStop = true
    isReconnecting = false
    if !userTranscript.isEmpty {
      MemoryStore.shared.recordTurn(role: "Вы", text: userTranscript)
    }
    if !aiTranscript.isEmpty {
      MemoryStore.shared.recordTurn(role: "ИИ", text: aiTranscript)
    }
    openClawBridge.flushSessionContext()
    eventClient.disconnect()
    toolCallRouter?.cancelAll()
    toolCallRouter = nil
    audioManager.stopCapture()
    geminiService.disconnect()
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

  /// Let look_closely reach the camera. Called by whoever owns both view models;
  /// until it is, the tool reports that no camera is available rather than hanging.
  /// Held on the view model, not written straight to the router: the router is
  /// built in startSession() and discarded on stop, while this is called once
  /// when the view appears. Assigning directly would land on a nil router and
  /// silently do nothing.
  func attachCamera(captureStill: @escaping () async -> UIImage?) {
    cameraStillProvider = captureStill
    wireCameraIntoRouter()
  }

  private func wireCameraIntoRouter() {
    guard let router = toolCallRouter, let provider = cameraStillProvider else { return }
    router.captureStill = provider
    router.sendStill = { [weak self] image in
      self?.geminiService.sendVideoFrame(image: image, quality: GeminiConfig.stillJPEGQuality, fullResolution: true)
    }
  }

  func sendVideoFrameIfThrottled(image: UIImage) {
    guard SettingsManager.shared.videoStreamingEnabled else { return }
    guard isGeminiActive, connectionState == .ready else { return }
    let now = Date()
    guard now.timeIntervalSince(lastVideoFrameTime) >= GeminiConfig.videoFrameInterval else { return }
    lastVideoFrameTime = now
    geminiService.sendVideoFrame(image: image)
  }

}
