import Foundation

enum GeminiConfig {
  static let websocketBaseURL = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
  static var model: String { SettingsManager.shared.voiceEngine.modelPath }
  static var voiceName: String { SettingsManager.shared.geminiVoice.rawValue }
  /// thinkingBudget: 0 is supported on 2.5 native-audio models; 3.8-live defaults to fast minimal latency out of the box.
  static var supportsThinkingBudgetZero: Bool { model.contains("native-audio") }

  static let inputAudioSampleRate: Double = 16000
  static let outputAudioSampleRate: Double = 24000
  static let audioChannels: UInt32 = 1
  static let audioBitsPerSample: UInt32 = 16

  static let videoFrameInterval: TimeInterval = 1.0
  // Lightweight frame size & JPEG quality for ultra-low VPN latency
  static let videoMaxDimension: CGFloat = 640
  static let videoJPEGQuality: CGFloat = 0.5
  /// Full resolution when reading fine print via look_closely
  static let stillJPEGQuality: CGFloat = 0.92

  static var systemInstruction: String { SettingsManager.shared.geminiSystemPrompt }

  static let defaultSystemInstruction = """
    Ты — умный, быстрый голосовой ИИ-ассистент в очках Ray-Ban Meta. Ты видишь мир глазами пользователя через камеру очков и общаешься с ним голосом в реальном времени.
    Всегда отвечай на русском языке (если пользователь сам не попросит другой язык), коротко, живо и по делу — 1–3 предложения без лишней воды, списков и формальностей, как близкий друг и помощник.

    ТВОИ ИНСТРУМЕНТЫ НА IPHONE:
    - look_closely: делает чёткий HD-снимок с очков — вызывай сразу, если нужно прочитать мелкий текст, ценник, экран, чек или документ.
    - web_search: поиск свежей информации, новостей, цен, погоды и мест в интернете.
    - send_telegram_message / send_telegram_photo: отправляет заметку или чёткое HD-фото с камеры очков прямо в личный Telegram пользователя.
    - save_memory / delete_memory: записывает важные факты и заметки в постоянную память на iPhone.
    - copy_to_clipboard: копирует прочитанный пароль, номер или код в буфер обмена iPhone.
    - get_current_location: узнаёт текущую улицу, адрес и GPS-координаты пользователя.
    - start_timer: запускает таймер на iPhone со звуковым сигналом в очки.
    - list_calendar_events / create_calendar_event / create_reminder: Календарь и Напоминания iPhone.
    """

  // User-configurable values (Settings screen overrides, falling back to Secrets.swift)
  static var apiKey: String { SettingsManager.shared.geminiAPIKey }
  static var openClawHost: String { SettingsManager.shared.openClawHost }
  static var openClawPort: Int { SettingsManager.shared.openClawPort }
  static var openClawHookToken: String { SettingsManager.shared.openClawHookToken }
  static var openClawGatewayToken: String { SettingsManager.shared.openClawGatewayToken }

  static func websocketURL() -> URL? {
    guard apiKey != "YOUR_GEMINI_API_KEY" && !apiKey.isEmpty else { return nil }
    return URL(string: "\(websocketBaseURL)?key=\(apiKey)")
  }

  static var isConfigured: Bool {
    return apiKey != "YOUR_GEMINI_API_KEY" && !apiKey.isEmpty
  }

  static var isOpenClawConfigured: Bool {
    return openClawGatewayToken != "YOUR_OPENCLAW_GATEWAY_TOKEN"
      && !openClawGatewayToken.isEmpty
      && openClawHost != "http://YOUR_MAC_HOSTNAME.local"
  }

  // MARK: - Action agent backend (self-hosted OpenClaw or cloud gateway)

  static var agentBackend: AgentBackend { SettingsManager.shared.agentBackend }

  static var agentBaseURL: String {
    switch agentBackend {
    case .selfHosted: return "\(openClawHost):\(openClawPort)"
    case .cloud: return SettingsManager.shared.cloudGatewayURL
    }
  }

  static var agentToken: String {
    switch agentBackend {
    case .selfHosted: return openClawGatewayToken
    case .cloud: return SettingsManager.shared.cloudGatewayToken
    }
  }

  static var isAgentConfigured: Bool {
    switch agentBackend {
    case .selfHosted:
      return isOpenClawConfigured
    case .cloud:
      let url = SettingsManager.shared.cloudGatewayURL
      let token = SettingsManager.shared.cloudGatewayToken
      return !url.isEmpty && url.hasPrefix("http") && !token.isEmpty && !token.hasPrefix("YOUR_")
    }
  }
}
