import SwiftUI

enum GatewayStatus: Equatable {
  case checking
  case ready
  case notConfigured
  case unauthorized
  case unreachable(String)
}

private struct GatewayStatusLabel: View {
  let status: GatewayStatus

  var body: some View {
    switch status {
    case .checking:
      ProgressView()
    case .ready:
      Label("Подключено", systemImage: "checkmark.circle.fill")
        .foregroundStyle(.green)
        .labelStyle(.titleAndIcon)
    case .notConfigured:
      Text("Не настроено")
        .foregroundStyle(.secondary)
    case .unauthorized:
      Label("Токен отклонён", systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(.orange)
        .labelStyle(.titleAndIcon)
    case .unreachable(let why):
      Label(why, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(.orange)
        .labelStyle(.titleAndIcon)
    }
  }
}

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  private let settings = SettingsManager.shared

  @State private var geminiAPIKey: String = ""
  @State private var openAIAPIKey: String = ""
  @State private var telegramBotToken: String = ""
  @State private var telegramChatId: String = ""
  @State private var telegramTestResult: String?
  @State private var isTestingTelegram: Bool = false

  @State private var selectedBackend: AgentBackend = .selfHosted
  @State private var cloudGatewayURL: String = ""
  @State private var cloudGatewayToken: String = ""
  @State private var openClawHost: String = ""
  @State private var openClawPort: String = ""
  @State private var openClawHookToken: String = ""
  @State private var openClawGatewayToken: String = ""
  @State private var geminiSystemPrompt: String = ""
  @State private var speakerOutputEnabled: Bool = false
  @State private var videoStreamingEnabled: Bool = true
  @State private var webSearchEnabled: Bool = true
  @State private var conversationMemoryEnabled: Bool = true
  @State private var autoReconnectEnabled: Bool = true
  @State private var proactiveNotificationsEnabled: Bool = false
  @State private var showResetConfirmation = false
  @State private var gatewayStatus: GatewayStatus = .checking
  @ObservedObject private var memoryStore = MemoryStore.shared

  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.glasses.rawValue
  @AppStorage(AIProvider.defaultsKey) private var aiProviderRaw = AIProvider.gemini.rawValue
  @AppStorage(VoiceEngine.defaultsKey) private var voiceEngineRaw = VoiceEngine.fast.rawValue
  @AppStorage(GeminiVoice.defaultsKey) private var geminiVoiceRaw = GeminiVoice.puck.rawValue
  @AppStorage(OpenAIRealtimeModel.defaultsKey) private var openAIModelRaw = OpenAIRealtimeModel.gptRealtime.rawValue
  @AppStorage(OpenAIVoice.defaultsKey) private var openAIVoiceRaw = OpenAIVoice.marin.rawValue

  var body: some View {
    NavigationView {
      Form {
        Section(header: Text("Камера / Режим работы"), footer: Text(
          captureSourceRaw == CaptureSource.glasses.rawValue
            ? "Видео и звук идут с ваших очков Ray-Ban Meta (горит белый светодиод камеры)."
            : (captureSourceRaw == CaptureSource.voiceOnly.rawValue
                ? "Стелс-режим: камера и белый светодиод на очках ВЫКЛЮЧЕНЫ, заряд почти не тратится. Общение идёт голосом через микрофоны и дужки очков."
                : "Используется камера самого iPhone (удобно для теста без очков).")
        )) {
          Picker("Источник", selection: $captureSourceRaw) {
            ForEach(CaptureSource.allCases, id: \.rawValue) { source in
              Text(source.label).tag(source.rawValue)
            }
          }
          .pickerStyle(.segmented)
        }

        Section(header: Text("С кем общаться (Выбор ИИ)"), footer: Text(
          aiProviderRaw == AIProvider.gemini.rawValue
            ? "Google Gemini Live — работает по бесплатному ключу из Google AI Studio. Переключаться между Gemini и ChatGPT можно также кнопкой в правом верхнем углу прямо во время звонка!"
            : "ChatGPT Realtime (OpenAI) — живой голос и зрение от OpenAI. Требуется API-ключ OpenAI (sk-...) с положительным балансом на platform.openai.com."
        )) {
          Picker("Мозг ИИ", selection: $aiProviderRaw) {
            ForEach(AIProvider.allCases, id: \.rawValue) { provider in
              Text(provider.label).tag(provider.rawValue)
            }
          }
          .pickerStyle(.segmented)

          if aiProviderRaw == AIProvider.gemini.rawValue {
            Picker("Движок Gemini", selection: $voiceEngineRaw) {
              ForEach(VoiceEngine.allCases, id: \.rawValue) { engine in
                Text(engine.label).tag(engine.rawValue)
              }
            }
            .pickerStyle(.segmented)

            Picker("Голос Gemini", selection: $geminiVoiceRaw) {
              ForEach(GeminiVoice.allCases, id: \.rawValue) { voice in
                Text(voice.label).tag(voice.rawValue)
              }
            }
          } else {
            Picker("Модель OpenAI", selection: $openAIModelRaw) {
              ForEach(OpenAIRealtimeModel.allCases, id: \.rawValue) { m in
                Text(m.label).tag(m.rawValue)
              }
            }

            Picker("Голос ChatGPT", selection: $openAIVoiceRaw) {
              ForEach(OpenAIVoice.allCases, id: \.rawValue) { voice in
                Text(voice.label).tag(voice.rawValue)
              }
            }
          }
        }

        Section(header: Text("Ключи API (Gemini и ChatGPT)"), footer: Text("Ключ Gemini бесплатный (aistudio.google.com/apikey). Ключ OpenAI (platform.openai.com/api-keys) нужен только если хотите переключаться на ChatGPT.")) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Google Gemini API Key")
              .font(.caption)
              .foregroundColor(.secondary)
            TextField("AQ.Ab8... или AIza...", text: $geminiAPIKey)
              .autocapitalization(.none)
              .disableAutocorrection(true)
              .font(.system(.body, design: .monospaced))
          }

          VStack(alignment: .leading, spacing: 4) {
            Text("OpenAI (ChatGPT) API Key")
              .font(.caption)
              .foregroundColor(.secondary)
            TextField("sk-proj-...", text: $openAIAPIKey)
              .autocapitalization(.none)
              .disableAutocorrection(true)
              .font(.system(.body, design: .monospaced))
          }
        }

        Section(header: Text("Telegram — Второй мозг (фото и заметки)"), footer: Text(
          "Создайте бота за 30 сек в @BotFather (скопируйте Bot Token), напишите боту /start и узнайте свой цифровой ID в @userinfobot. После этого говорите в очки: «Сфоткай это и скинь мне в Телеграм» или «Отправь эту заметку в Телеграм»!"
        )) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Bot Token (от @BotFather)")
              .font(.caption)
              .foregroundColor(.secondary)
            TextField("123456789:AAH...", text: $telegramBotToken)
              .autocapitalization(.none)
              .disableAutocorrection(true)
              .font(.system(.body, design: .monospaced))
          }

          VStack(alignment: .leading, spacing: 4) {
            Text("Ваш Chat ID (цифры из @userinfobot)")
              .font(.caption)
              .foregroundColor(.secondary)
            TextField("Например: 123456789", text: $telegramChatId)
              .autocapitalization(.none)
              .disableAutocorrection(true)
              .keyboardType(.numbersAndPunctuation)
              .font(.system(.body, design: .monospaced))
          }

          Button {
            Task { await testTelegramConnection() }
          } label: {
            HStack {
              if isTestingTelegram {
                ProgressView().padding(.trailing, 6)
              }
              Text("Проверить отправку в Telegram")
            }
          }
          .disabled(isTestingTelegram || telegramBotToken.trimmingCharacters(in: .whitespaces).isEmpty || telegramChatId.trimmingCharacters(in: .whitespaces).isEmpty)

          if let telegramTestResult {
            Text(telegramTestResult)
              .font(.footnote)
              .foregroundColor(telegramTestResult.hasPrefix("✅") ? .green : .orange)
          }
        }

        Section(header: Text("Память, Поиск и Стабильность"), footer: Text(
          "Общая память работает сразу и для Gemini, и для ChatGPT: вы можете начать разговор с одним ИИ, переключиться на второй — и он продолжит беседу с того же места! Веб-поиск теперь работает через отдельный защищённый канал и не роняет соединение."
        )) {
          NavigationLink {
            MemorySettingsView()
          } label: {
            HStack {
              Label("Память и История диалогов", systemImage: "brain.head.profile")
              Spacer()
              Text("\(memoryStore.savedFacts.count) зап.")
                .foregroundColor(.secondary)
            }
          }

          Toggle("Поиск в интернете (Web Search)", isOn: $webSearchEnabled)
          Toggle("Помнить прошлые диалоги", isOn: $conversationMemoryEnabled)
          Toggle("Бесшовный авто-реконнект", isOn: $autoReconnectEnabled)
        }

        Section(header: Text("Быстрые режимы и Системный промпт"), footer: Text("Выберите готовый профиль в 1 тап (Помощник, Переводчик, Автомеханик, Шпаргалка) или напишите свой характер ИИ.")) {
          Menu {
            ForEach(AssistantPreset.allCases) { preset in
              Button(preset.title) {
                geminiSystemPrompt = preset.prompt
              }
            }
          } label: {
            HStack {
              Label("Выбрать готовый режим (Роль)", systemImage: "sparkles")
              Spacer()
              Image(systemName: "chevron.up.chevron.down")
                .font(.caption)
                .foregroundColor(.secondary)
            }
          }

          TextEditor(text: $geminiSystemPrompt)
            .font(.system(.body))
            .frame(minHeight: 150)
        }

        Section(header: Text("Звук и Видео"), footer: Text("«Динамик iPhone» выводит голос ИИ через громкую связь телефона вместо дужек очков. Для запуска кнопкой Action Button: Настройки iPhone → Кнопка действия → Быстрая команда → VisionClaw.")) {
          Toggle("Звук через динамик iPhone", isOn: $speakerOutputEnabled)
          Toggle("Передача видео с камеры", isOn: $videoStreamingEnabled)
        }

        Section(header: Text("Дополнительно (OpenClaw — необязательно)")) {
          DisclosureGroup("Внешний агент действий") {
            Picker("Режим", selection: $selectedBackend) {
              ForEach(AgentBackend.allCases, id: \.self) { backend in
                Text(backend.label).tag(backend)
              }
            }
            .pickerStyle(.segmented)

            Toggle("Фоновые уведомления агента", isOn: $proactiveNotificationsEnabled)

            if selectedBackend == .cloud {
              HStack {
                Text("Статус шлюза")
                Spacer()
                GatewayStatusLabel(status: gatewayStatus)
              }

              VStack(alignment: .leading, spacing: 4) {
                Text("Gateway URL")
                  .font(.caption)
                  .foregroundColor(.secondary)
                TextField("https://gateway.example.com", text: $cloudGatewayURL)
                  .autocapitalization(.none)
                  .disableAutocorrection(true)
                  .keyboardType(.URL)
                  .font(.system(.body, design: .monospaced))
              }

              VStack(alignment: .leading, spacing: 4) {
                Text("Access Token")
                  .font(.caption)
                  .foregroundColor(.secondary)
                TextField("Токен доступа", text: $cloudGatewayToken)
                  .autocapitalization(.none)
                  .disableAutocorrection(true)
                  .font(.system(.body, design: .monospaced))
              }
            } else {
              VStack(alignment: .leading, spacing: 4) {
                Text("Host")
                  .font(.caption)
                  .foregroundColor(.secondary)
                TextField("http://your-mac.local", text: $openClawHost)
                  .autocapitalization(.none)
                  .disableAutocorrection(true)
                  .keyboardType(.URL)
                  .font(.system(.body, design: .monospaced))
              }

              VStack(alignment: .leading, spacing: 4) {
                Text("Port")
                  .font(.caption)
                  .foregroundColor(.secondary)
                TextField("18789", text: $openClawPort)
                  .keyboardType(.numberPad)
                  .font(.system(.body, design: .monospaced))
              }

              VStack(alignment: .leading, spacing: 4) {
                Text("Gateway Token")
                  .font(.caption)
                  .foregroundColor(.secondary)
                TextField("Токен OpenClaw", text: $openClawGatewayToken)
                  .autocapitalization(.none)
                  .disableAutocorrection(true)
                  .font(.system(.body, design: .monospaced))
              }
            }
          }
        }

        Section {
          Button("Сбросить настройки по умолчанию") {
            showResetConfirmation = true
          }
          .foregroundColor(.red)
        }
      }
      .navigationTitle("Настройки")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarLeading) {
          Button("Отмена") {
            dismiss()
          }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
          Button("Сохранить") {
            save()
            dismiss()
          }
          .fontWeight(.semibold)
        }
      }
      .alert("Сброс настроек", isPresented: $showResetConfirmation) {
        Button("Сбросить", role: .destructive) {
          settings.resetAll()
          loadCurrentValues()
        }
        Button("Отмена", role: .cancel) {}
      } message: {
        Text("Все настройки (включая введённые API-ключи и промпт) вернутся к исходным значениям.")
      }
      .onAppear {
        loadCurrentValues()
      }
      .task(id: selectedBackend) {
        await refreshGatewayStatus()
      }
    }
  }

  private func testTelegramConnection() async {
    isTestingTelegram = true
    telegramTestResult = nil
    settings.telegramBotToken = telegramBotToken.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.telegramChatId = telegramChatId.trimmingCharacters(in: .whitespacesAndNewlines)
    let res = await TelegramService.shared.sendMessage(text: "🕶️ VisionClaw подключён! Теперь вы можете голосом отправлять сюда фото и заметки прямо с очков Ray-Ban Meta.")
    isTestingTelegram = false
    switch res {
    case .success:
      telegramTestResult = "✅ Тестовое сообщение доставлено в ваш Telegram!"
    case .failure(let err):
      telegramTestResult = "⚠️ \(err)"
    }
  }

  private func refreshGatewayStatus() async {
    guard selectedBackend == .cloud else { return }
    gatewayStatus = .checking
    guard GeminiConfig.isAgentConfigured,
          let url = URL(string: "\(GeminiConfig.agentBaseURL)/apps") else {
      gatewayStatus = .notConfigured
      return
    }

    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    request.setValue("Bearer \(GeminiConfig.agentToken)", forHTTPHeaderField: "Authorization")

    do {
      let (_, response) = try await URLSession.shared.data(for: request)
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      switch code {
      case 200: gatewayStatus = .ready
      case 401, 403: gatewayStatus = .unauthorized
      default: gatewayStatus = .unreachable("Ошибка \(code)")
      }
    } catch {
      gatewayStatus = .unreachable("Недоступен")
    }
  }

  private func loadCurrentValues() {
    geminiAPIKey = settings.geminiAPIKey
    openAIAPIKey = settings.openAIAPIKey
    telegramBotToken = settings.telegramBotToken
    telegramChatId = settings.telegramChatId
    geminiSystemPrompt = settings.geminiSystemPrompt
    selectedBackend = settings.agentBackend
    cloudGatewayURL = settings.cloudGatewayURL
    cloudGatewayToken = settings.cloudGatewayToken
    openClawHost = settings.openClawHost
    openClawPort = String(settings.openClawPort)
    openClawHookToken = settings.openClawHookToken
    openClawGatewayToken = settings.openClawGatewayToken
    speakerOutputEnabled = settings.speakerOutputEnabled
    videoStreamingEnabled = settings.videoStreamingEnabled
    webSearchEnabled = settings.webSearchEnabled
    conversationMemoryEnabled = settings.conversationMemoryEnabled
    autoReconnectEnabled = settings.autoReconnectEnabled
    proactiveNotificationsEnabled = settings.proactiveNotificationsEnabled
  }

  private func save() {
    settings.geminiAPIKey = geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.openAIAPIKey = openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.telegramBotToken = telegramBotToken.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.telegramChatId = telegramChatId.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.geminiSystemPrompt = geminiSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.agentBackend = selectedBackend
    settings.cloudGatewayURL = cloudGatewayURL.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.cloudGatewayToken = cloudGatewayToken.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.openClawHost = openClawHost.trimmingCharacters(in: .whitespacesAndNewlines)
    if let port = Int(openClawPort.trimmingCharacters(in: .whitespacesAndNewlines)) {
      settings.openClawPort = port
    }
    settings.openClawHookToken = openClawHookToken.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.openClawGatewayToken = openClawGatewayToken.trimmingCharacters(in: .whitespacesAndNewlines)
    settings.speakerOutputEnabled = speakerOutputEnabled
    settings.videoStreamingEnabled = videoStreamingEnabled
    settings.webSearchEnabled = webSearchEnabled
    settings.conversationMemoryEnabled = conversationMemoryEnabled
    settings.autoReconnectEnabled = autoReconnectEnabled
    settings.proactiveNotificationsEnabled = proactiveNotificationsEnabled
  }
}
