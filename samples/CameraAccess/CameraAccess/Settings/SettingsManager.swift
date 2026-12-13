import Foundation

/// Which realtime AI brain answers your voice and sees through your glasses.
enum AIProvider: String, CaseIterable {
  case gemini = "gemini"
  case openai = "openai"

  static let defaultsKey = "aiProvider"

  var label: String {
    switch self {
    case .gemini: return "Google Gemini"
    case .openai: return "ChatGPT (OpenAI)"
    }
  }

  var shortLabel: String {
    switch self {
    case .gemini: return "Gemini"
    case .openai: return "ChatGPT"
    }
  }
}

/// OpenAI Realtime models.
enum OpenAIRealtimeModel: String, CaseIterable {
  case gptRealtime = "gpt-realtime"
  case gpt4oRealtime = "gpt-4o-realtime-preview"

  static let defaultsKey = "openAIRealtimeModel"

  var label: String {
    switch self {
    case .gptRealtime: return "gpt-realtime (Новейшая)"
    case .gpt4oRealtime: return "gpt-4o-realtime (Классика)"
    }
  }
}

/// OpenAI Realtime voices.
enum OpenAIVoice: String, CaseIterable {
  case marin = "marin"
  case cedar = "cedar"
  case alloy = "alloy"
  case ash = "ash"
  case coral = "coral"
  case sage = "sage"
  case verse = "verse"
  case shimmer = "shimmer"

  static let defaultsKey = "openAIVoiceName"

  var label: String {
    switch self {
    case .marin: return "Marin — Женский (живой HD, рекомендуемый)"
    case .cedar: return "Cedar — Мужской (живой HD, рекомендуемый)"
    case .alloy: return "Alloy — Универсальный (нейтральный)"
    case .ash: return "Ash — Мужской (чёткий, уверенный)"
    case .coral: return "Coral — Женский (тёплый, дружелюбный)"
    case .sage: return "Sage — Женский (спокойный, мягкий)"
    case .verse: return "Verse — Мужской (выразительный)"
    case .shimmer: return "Shimmer — Женский (звонкий)"
    }
  }
}

/// Which action-agent backend the app talks to.
enum AgentBackend: String, CaseIterable {
  case cloud = "Cloud"
  case selfHosted = "Self-hosted"

  var label: String {
    switch self {
    case .cloud: return "Облако"
    case .selfHosted: return "Свой сервер"
    }
  }
}

/// Which Live API architecture speaks.
enum VoiceEngine: String, CaseIterable {
  case fast = "fast"
  case natural = "natural"

  static let defaultsKey = "voiceEngine"

  var label: String {
    switch self {
    case .fast: return "Быстрый (3.8 Live)"
    case .natural: return "Живой (2.5 Audio)"
    }
  }

  var modelPath: String {
    switch self {
    case .fast: return "models/gemini-3.8-live"
    case .natural: return "models/gemini-2.5-flash-native-audio-preview-12-2025"
    }
  }
}

/// Prebuilt Gemini Live voices.
enum GeminiVoice: String, CaseIterable {
  case puck = "Puck"
  case aoede = "Aoede"
  case kore = "Kore"
  case charon = "Charon"
  case fenrir = "Fenrir"
  case leda = "Leda"
  case orus = "Orus"
  case zephyr = "Zephyr"

  static let defaultsKey = "geminiVoiceName"

  var label: String {
    switch self {
    case .puck: return "Puck — Мужской (бодрый, живой)"
    case .charon: return "Charon — Мужской (спокойный, глубокий)"
    case .fenrir: return "Fenrir — Мужской (энергичный, низкий)"
    case .orus: return "Orus — Мужской (уверенный, чёткий)"
    case .aoede: return "Aoede — Женский (тёплый, выразительный)"
    case .kore: return "Kore — Женский (мягкий, спокойный)"
    case .leda: return "Leda — Женский (лёгкий, дружелюбный)"
    case .zephyr: return "Zephyr — Женский (звонкий, быстрый)"
    }
  }
}

/// Where video comes from (or voice-only stealth mode with camera & LED completely off).
enum CaptureSource: String, CaseIterable {
  case glasses = "glasses"
  case voiceOnly = "voice_only"
  case iPhoneCamera = "iphone"

  static let defaultsKey = "captureSource"

  var label: String {
    switch self {
    case .glasses: return "Очки"
    case .voiceOnly: return "Только голос"
    case .iPhoneCamera: return "iPhone"
    }
  }
}

final class SettingsManager {
  static let shared = SettingsManager()

  private let defaults = UserDefaults.standard

  private enum Key: String {
    case geminiAPIKey
    case openAIAPIKey
    case telegramBotToken
    case telegramChatId
    case agentBackend
    case openClawHost
    case openClawPort
    case openClawHookToken
    case openClawGatewayToken
    case cloudGatewayURL
    case cloudGatewayToken
    case geminiSystemPrompt
    case speakerOutputEnabled
    case videoStreamingEnabled
    case proactiveNotificationsEnabled
    case webSearchEnabled
    case conversationMemoryEnabled
    case autoReconnectEnabled
  }

  private init() {}

  // MARK: - AI Provider & OpenAI

  var aiProvider: AIProvider {
    get {
      guard let raw = defaults.string(forKey: AIProvider.defaultsKey),
            let p = AIProvider(rawValue: raw) else { return .gemini }
      return p
    }
    set { defaults.set(newValue.rawValue, forKey: AIProvider.defaultsKey) }
  }

  var openAIAPIKey: String {
    get { defaults.string(forKey: Key.openAIAPIKey.rawValue) ?? "" }
    set { defaults.set(newValue, forKey: Key.openAIAPIKey.rawValue) }
  }

  var openAIModel: OpenAIRealtimeModel {
    get {
      guard let raw = defaults.string(forKey: OpenAIRealtimeModel.defaultsKey),
            let m = OpenAIRealtimeModel(rawValue: raw) else { return .gptRealtime }
      return m
    }
    set { defaults.set(newValue.rawValue, forKey: OpenAIRealtimeModel.defaultsKey) }
  }

  var openAIVoice: OpenAIVoice {
    get {
      guard let raw = defaults.string(forKey: OpenAIVoice.defaultsKey),
            let v = OpenAIVoice(rawValue: raw) else { return .marin }
      return v
    }
    set { defaults.set(newValue.rawValue, forKey: OpenAIVoice.defaultsKey) }
  }

  // MARK: - Telegram

  var telegramBotToken: String {
    get { defaults.string(forKey: Key.telegramBotToken.rawValue) ?? "" }
    set { defaults.set(newValue, forKey: Key.telegramBotToken.rawValue) }
  }

  var telegramChatId: String {
    get { defaults.string(forKey: Key.telegramChatId.rawValue) ?? "" }
    set { defaults.set(newValue, forKey: Key.telegramChatId.rawValue) }
  }

  // MARK: - Gemini

  var geminiAPIKey: String {
    get { defaults.string(forKey: Key.geminiAPIKey.rawValue) ?? Secrets.geminiAPIKey }
    set { defaults.set(newValue, forKey: Key.geminiAPIKey.rawValue) }
  }

  var geminiSystemPrompt: String {
    get { defaults.string(forKey: Key.geminiSystemPrompt.rawValue) ?? GeminiConfig.defaultSystemInstruction }
    set { defaults.set(newValue, forKey: Key.geminiSystemPrompt.rawValue) }
  }

  var geminiVoice: GeminiVoice {
    get {
      guard let raw = defaults.string(forKey: GeminiVoice.defaultsKey),
            let voice = GeminiVoice(rawValue: raw) else { return .puck }
      return voice
    }
    set { defaults.set(newValue.rawValue, forKey: GeminiVoice.defaultsKey) }
  }

  var webSearchEnabled: Bool {
    get { defaults.object(forKey: Key.webSearchEnabled.rawValue) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.webSearchEnabled.rawValue) }
  }

  var conversationMemoryEnabled: Bool {
    get { defaults.object(forKey: Key.conversationMemoryEnabled.rawValue) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.conversationMemoryEnabled.rawValue) }
  }

  var autoReconnectEnabled: Bool {
    get { defaults.object(forKey: Key.autoReconnectEnabled.rawValue) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.autoReconnectEnabled.rawValue) }
  }

  // MARK: - OpenClaw

  var openClawHost: String {
    get { defaults.string(forKey: Key.openClawHost.rawValue) ?? Secrets.openClawHost }
    set { defaults.set(newValue, forKey: Key.openClawHost.rawValue) }
  }

  var openClawPort: Int {
    get {
      let stored = defaults.integer(forKey: Key.openClawPort.rawValue)
      return stored != 0 ? stored : Secrets.openClawPort
    }
    set { defaults.set(newValue, forKey: Key.openClawPort.rawValue) }
  }

  var openClawHookToken: String {
    get { defaults.string(forKey: Key.openClawHookToken.rawValue) ?? Secrets.openClawHookToken }
    set { defaults.set(newValue, forKey: Key.openClawHookToken.rawValue) }
  }

  var openClawGatewayToken: String {
    get { defaults.string(forKey: Key.openClawGatewayToken.rawValue) ?? Secrets.openClawGatewayToken }
    set { defaults.set(newValue, forKey: Key.openClawGatewayToken.rawValue) }
  }

  // MARK: - Agent backend selection

  var voiceEngine: VoiceEngine {
    get {
      guard let raw = defaults.string(forKey: VoiceEngine.defaultsKey),
            let engine = VoiceEngine(rawValue: raw) else { return .fast }
      return engine
    }
    set { defaults.set(newValue.rawValue, forKey: VoiceEngine.defaultsKey) }
  }

  var captureSource: CaptureSource {
    get {
      guard let raw = defaults.string(forKey: CaptureSource.defaultsKey),
            let source = CaptureSource(rawValue: raw) else { return .glasses }
      return source
    }
    set { defaults.set(newValue.rawValue, forKey: CaptureSource.defaultsKey) }
  }

  var agentBackend: AgentBackend {
    get {
      guard let raw = defaults.string(forKey: Key.agentBackend.rawValue),
            let backend = AgentBackend(rawValue: raw) else { return .cloud }
      return backend
    }
    set { defaults.set(newValue.rawValue, forKey: Key.agentBackend.rawValue) }
  }

  var cloudGatewayURL: String {
    get { defaults.string(forKey: Key.cloudGatewayURL.rawValue) ?? Secrets.cloudGatewayURL }
    set { defaults.set(newValue, forKey: Key.cloudGatewayURL.rawValue) }
  }

  var cloudGatewayToken: String {
    get { defaults.string(forKey: Key.cloudGatewayToken.rawValue) ?? Secrets.cloudGatewayToken }
    set { defaults.set(newValue, forKey: Key.cloudGatewayToken.rawValue) }
  }

  // MARK: - Audio

  var speakerOutputEnabled: Bool {
    get { defaults.bool(forKey: Key.speakerOutputEnabled.rawValue) }
    set { defaults.set(newValue, forKey: Key.speakerOutputEnabled.rawValue) }
  }

  // MARK: - Video

  var videoStreamingEnabled: Bool {
    get { defaults.object(forKey: Key.videoStreamingEnabled.rawValue) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.videoStreamingEnabled.rawValue) }
  }

  // MARK: - Notifications

  var proactiveNotificationsEnabled: Bool {
    get { defaults.object(forKey: Key.proactiveNotificationsEnabled.rawValue) as? Bool ?? false }
    set { defaults.set(newValue, forKey: Key.proactiveNotificationsEnabled.rawValue) }
  }

  // MARK: - Reset

  func resetAll() {
    for key in [Key.geminiAPIKey, .openAIAPIKey, .telegramBotToken, .telegramChatId,
                .geminiSystemPrompt, .agentBackend, .openClawHost, .openClawPort,
                .openClawHookToken, .openClawGatewayToken, .cloudGatewayURL, .cloudGatewayToken,
                .speakerOutputEnabled, .videoStreamingEnabled,
                .proactiveNotificationsEnabled, .webSearchEnabled,
                .conversationMemoryEnabled, .autoReconnectEnabled] {
      defaults.removeObject(forKey: key.rawValue)
    }
    defaults.removeObject(forKey: AIProvider.defaultsKey)
    defaults.removeObject(forKey: OpenAIRealtimeModel.defaultsKey)
    defaults.removeObject(forKey: OpenAIVoice.defaultsKey)
    defaults.removeObject(forKey: GeminiVoice.defaultsKey)
    defaults.removeObject(forKey: VoiceEngine.defaultsKey)
  }
}
