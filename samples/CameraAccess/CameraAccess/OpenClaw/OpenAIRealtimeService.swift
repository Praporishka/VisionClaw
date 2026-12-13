import Foundation
import UIKit

/// Direct WebSocket client for OpenAI Realtime API (`gpt-realtime`) supporting
/// bidirectional voice (PCM16 24kHz), live vision frames (`input_image`),
/// and all local VisionClaw tools (Memory, Telegram, Web Search, GPS, Timers, Calendar).
@MainActor
final class OpenAIRealtimeService: ObservableObject {
  @Published var connectionState: GeminiConnectionState = .disconnected
  @Published var isModelSpeaking: Bool = false

  var onAudioReceived: ((Data) -> Void)?
  var onTurnComplete: (() -> Void)?
  var onInterrupted: (() -> Void)?
  var onDisconnected: ((String?) -> Void)?
  var onInputTranscription: ((String) -> Void)?
  var onOutputTranscription: ((String) -> Void)?
  var onToolCall: ((GeminiToolCall) -> Void)?

  private var webSocketTask: URLSessionWebSocketTask?
  private var receiveTask: Task<Void, Never>?
  private var pingTask: Task<Void, Never>?
  private var connectContinuation: CheckedContinuation<Bool, Never>?
  private let delegate = OpenAIWSDelegate()
  private var urlSession: URLSession!
  private let sendQueue = DispatchQueue(label: "openai.realtime.send", qos: .userInitiated)
  private var lastVisionSentAt: Date = .distantPast

  init() {
    let config = URLSessionConfiguration.default
    config.timeoutIntervalForRequest = 30
    self.urlSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
  }

  func connect() async -> Bool {
    let apiKey = SettingsManager.shared.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !apiKey.isEmpty else {
      connectionState = .error("Ключ OpenAI API не задан")
      return false
    }

    let model = SettingsManager.shared.openAIModel.rawValue
    guard let url = URL(string: "wss://api.openai.com/v1/realtime?model=\(model)") else {
      connectionState = .error("Некорректный URL OpenAI Realtime")
      return false
    }

    var request = URLRequest(url: url)
    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    request.setValue("realtime=v1", forHTTPHeaderField: "OpenAI-Beta")

    connectionState = .connecting

    let result = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
      self.connectContinuation = continuation

      self.delegate.onOpen = { [weak self] _ in
        guard let self else { return }
        Task { @MainActor in
          self.connectionState = .settingUp
          self.sendSessionUpdate()
          self.startReceiving()
          self.startKeepAlivePing()
        }
      }

      self.delegate.onClose = { [weak self] code, reason in
        guard let self else { return }
        let reasonStr = reason.flatMap { String(data: $0, encoding: .utf8) } ?? "closed"
        Task { @MainActor in
          self.resolveConnect(success: false)
          self.connectionState = .disconnected
          self.isModelSpeaking = false
          self.onDisconnected?("OpenAI closed (\(code.rawValue): \(reasonStr))")
        }
      }

      self.delegate.onError = { [weak self] error in
        guard let self else { return }
        let msg = error?.localizedDescription ?? "Ошибка сети OpenAI"
        Task { @MainActor in
          self.resolveConnect(success: false)
          self.connectionState = .error(msg)
          self.isModelSpeaking = false
          self.onDisconnected?(msg)
        }
      }

      self.webSocketTask = self.urlSession.webSocketTask(with: request)
      self.webSocketTask?.resume()

      Task {
        try? await Task.sleep(nanoseconds: 15_000_000_000)
        await MainActor.run {
          self.resolveConnect(success: false)
          if self.connectionState == .connecting || self.connectionState == .settingUp {
            self.connectionState = .error("Таймаут подключения к OpenAI (проверьте VPN и баланс ключа)")
          }
        }
      }
    }

    return result
  }

  func disconnect() {
    pingTask?.cancel()
    pingTask = nil
    receiveTask?.cancel()
    receiveTask = nil
    webSocketTask?.cancel(with: .normalClosure, reason: nil)
    webSocketTask = nil
    delegate.onOpen = nil
    delegate.onClose = nil
    delegate.onError = nil
    onToolCall = nil
    connectionState = .disconnected
    isModelSpeaking = false
    resolveConnect(success: false)
  }

  /// AudioManager captures 16kHz Int16 mono; OpenAI Realtime expects 24kHz Int16 mono.
  func sendAudio16kHz(_ pcm16k: Data) {
    guard connectionState == .ready else { return }
    sendQueue.async { [weak self] in
      guard let self else { return }
      let pcm24k = Self.upsample16kTo24kInt16(pcm16k)
      let base64 = pcm24k.base64EncodedString()
      let event: [String: Any] = [
        "type": "input_audio_buffer.append",
        "audio": base64
      ]
      self.sendJSON(event)
    }
  }

  /// Sends a camera frame to ChatGPT Realtime conversation context.
  /// Ambient frames are throttled to every 3.0s so context stays light and fast;
  /// `fullResolution: true` (from `look_closely`) sends immediately at high detail.
  func sendVideoFrame(image: UIImage, quality: CGFloat = 0.5, fullResolution: Bool = false) {
    guard connectionState == .ready else { return }
    let now = Date()
    if !fullResolution && now.timeIntervalSince(lastVisionSentAt) < 3.0 {
      return
    }
    lastVisionSentAt = now

    sendQueue.async { [weak self] in
      let targetImage: UIImage
      if !fullResolution {
        let maxDim: CGFloat = 512
        let size = image.size
        let maxSide = max(size.width, size.height)
        if maxSide > maxDim {
          let scale = maxDim / maxSide
          let targetSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
          let fmt = UIGraphicsImageRendererFormat()
          fmt.scale = 1.0
          targetImage = UIGraphicsImageRenderer(size: targetSize, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
          }
        } else {
          targetImage = image
        }
      } else {
        targetImage = image
      }

      guard let jpeg = targetImage.jpegData(compressionQuality: fullResolution ? 0.9 : quality) else { return }
      let dataURL = "data:image/jpeg;base64," + jpeg.base64EncodedString()
      let event: [String: Any] = [
        "type": "conversation.item.create",
        "item": [
          "type": "message",
          "role": "user",
          "content": [
            [
              "type": "input_image",
              "image_url": dataURL
            ]
          ]
        ]
      ]
      self?.sendJSON(event)
    }
  }

  func sendFunctionCallOutput(callId: String, outputDict: [String: Any]) {
    guard connectionState == .ready else { return }
    sendQueue.async { [weak self] in
      let outputStr: String
      if let data = try? JSONSerialization.data(withJSONObject: outputDict),
         let str = String(data: data, encoding: .utf8) {
        outputStr = str
      } else {
        outputStr = "\(outputDict)"
      }

      let itemEvent: [String: Any] = [
        "type": "conversation.item.create",
        "item": [
          "type": "function_call_output",
          "call_id": callId,
          "output": outputStr
        ]
      ]
      self?.sendJSON(itemEvent)

      // Prompt ChatGPT to speak the tool result
      let respEvent: [String: Any] = [
        "type": "response.create"
      ]
      self?.sendJSON(respEvent)
    }
  }

  // MARK: - Setup & Loop

  private func sendSessionUpdate() {
    let fullInstruction = [
      GeminiConfig.systemInstruction,
      MemoryStore.shared.buildSystemContextBlock()
    ]
    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    .joined(separator: "\n\n---\n\n")

    let sessionPayload: [String: Any] = [
      "type": "session.update",
      "session": [
        "modalities": ["text", "audio"],
        "instructions": fullInstruction,
        "voice": SettingsManager.shared.openAIVoice.rawValue,
        "input_audio_format": "pcm16",
        "output_audio_format": "pcm16",
        "input_audio_transcription": [
          "model": "gpt-4o-mini-transcribe"
        ],
        "turn_detection": [
          "type": "server_vad",
          "threshold": 0.5,
          "prefix_padding_ms": 250,
          "silence_duration_ms": 300,
          "create_response": true,
          "interrupt_response": true
        ],
        "tools": ToolDeclarations.openAITools(),
        "tool_choice": "auto"
      ]
    ]
    sendJSON(sessionPayload)
  }

  private func startKeepAlivePing() {
    pingTask?.cancel()
    pingTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 15_000_000_000)
        guard !Task.isCancelled else { break }
        await MainActor.run {
          self?.webSocketTask?.sendPing { _ in }
        }
      }
    }
  }

  private func startReceiving() {
    receiveTask = Task { [weak self] in
      guard let self else { return }
      while !Task.isCancelled {
        guard let task = self.webSocketTask else { break }
        do {
          let msg = try await task.receive()
          switch msg {
          case .string(let text):
            await self.handleEvent(text)
          case .data(let data):
            if let text = String(data: data, encoding: .utf8) {
              await self.handleEvent(text)
            }
          @unknown default:
            break
          }
        } catch {
          if !Task.isCancelled {
            let reason = error.localizedDescription
            await MainActor.run {
              self.resolveConnect(success: false)
              self.connectionState = .disconnected
              self.isModelSpeaking = false
              self.onDisconnected?(reason)
            }
          }
          break
        }
      }
    }
  }

  private func handleEvent(_ text: String) async {
    guard let data = text.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let type = json["type"] as? String else { return }

    switch type {
    case "session.created":
      break

    case "session.updated":
      if connectionState != .ready {
        connectionState = .ready
        resolveConnect(success: true)
      }

    case "error":
      let errObj = json["error"] as? [String: Any]
      let message = (errObj?["message"] as? String) ?? "Ошибка OpenAI Realtime"
      NSLog("[OpenAI] Error event: %@", message)
      // If setup failed (e.g. invalid key or unsupported voice/model), fail connection immediately
      if connectionState != .ready {
        connectionState = .error(message)
        resolveConnect(success: false)
      }

    case "input_audio_buffer.speech_started":
      // User started speaking: cut local audio buffer immediately for instant barge-in!
      if isModelSpeaking {
        isModelSpeaking = false
      }
      onInterrupted?()

    case "response.audio.delta", "response.output_audio.delta":
      if let b64 = json["delta"] as? String,
         let pcm = Data(base64Encoded: b64) {
        if !isModelSpeaking {
          isModelSpeaking = true
        }
        onAudioReceived?(pcm)
      }

    case "response.audio_transcript.delta", "response.output_audio_transcript.delta":
      if let delta = json["delta"] as? String, !delta.isEmpty {
        onOutputTranscription?(delta)
      }

    case "conversation.item.input_audio_transcription.completed":
      if let transcript = json["transcript"] as? String, !transcript.isEmpty {
        onInputTranscription?(transcript)
      }

    case "response.function_call_arguments.done":
      if let callId = json["call_id"] as? String,
         let name = json["name"] as? String {
        let argStr = (json["arguments"] as? String) ?? "{}"
        let parsedArgs = (argStr.data(using: .utf8)).flatMap {
          try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        } ?? [:]
        let call = GeminiFunctionCall(id: callId, name: name, args: parsedArgs)
        onToolCall?(GeminiToolCall(singleCall: call))
      }

    case "response.done":
      isModelSpeaking = false
      onTurnComplete?()

    default:
      break
    }
  }

  private func resolveConnect(success: Bool) {
    if let cont = connectContinuation {
      connectContinuation = nil
      cont.resume(returning: success)
    }
  }

  private func sendJSON(_ dict: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: dict),
          let str = String(data: data, encoding: .utf8) else { return }
    webSocketTask?.send(.string(str)) { _ in }
  }

  /// Fast linear 1.5x upsampler (2 samples @ 16kHz -> 3 samples @ 24kHz).
  private static func upsample16kTo24kInt16(_ input: Data) -> Data {
    let sampleCount = input.count / 2
    guard sampleCount > 1 else { return input }
    let outCount = (sampleCount * 3) / 2
    var output = Data(count: outCount * 2)

    input.withUnsafeBytes { inRaw in
      output.withUnsafeMutableBytes { outRaw in
        guard let inPtr = inRaw.bindMemory(to: Int16.self).baseAddress,
              let outPtr = outRaw.bindMemory(to: Int16.self).baseAddress else { return }
        var outIdx = 0
        var i = 0
        while i + 1 < sampleCount && outIdx + 2 < outCount {
          let s0 = Int32(inPtr[i])
          let s1 = Int32(inPtr[i + 1])
          outPtr[outIdx] = Int16(clamping: s0)
          outPtr[outIdx + 1] = Int16(clamping: (s0 + s1) / 2)
          outPtr[outIdx + 2] = Int16(clamping: s1)
          outIdx += 3
          i += 2
        }
        while outIdx < outCount {
          outPtr[outIdx] = inPtr[sampleCount - 1]
          outIdx += 1
        }
      }
    }
    return output
  }
}

private final class OpenAIWSDelegate: NSObject, URLSessionWebSocketDelegate {
  var onOpen: ((String?) -> Void)?
  var onClose: ((URLSessionWebSocketTask.CloseCode, Data?) -> Void)?
  var onError: ((Error?) -> Void)?

  func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
    onOpen?(`protocol`)
  }

  func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
    onClose?(closeCode, reason)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error { onError?(error) }
  }
}
