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
  @State private var webSearchEnabled: Bool = false
  @State private var conversationMemoryEnabled: Bool = true
  @State private var autoReconnectEnabled: Bool = true
  @State private var proactiveNotificationsEnabled: Bool = false
  @State private var showResetConfirmation = false
  @State private var gatewayStatus: GatewayStatus = .checking
  @ObservedObject private var memoryStore = MemoryStore.shared

  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.glasses.rawValue
  @AppStorage(VoiceEngine.defaultsKey) private var voiceEngineRaw = VoiceEngine.fast.rawValue
  @AppStorage(GeminiVoice.defaultsKey) private var geminiVoiceRaw = GeminiVoice.puck.rawValue

  var body: some View {
    NavigationView {
      Form {
        Section(header: Text("Камера / Режим работы"), footer: Text(
          captureSourceRaw == CaptureSource.glasses.rawValue
            ? "Видео и звук идут с ваших очков Ray-Ban Meta (горит белый светодиод камеры)."
            : (captureSourceRaw == CaptureSource.voiceOnly.rawValue
                ? "Стелс-режим: камера и белый светодиод на очках ВЫКЛЮЧЕНЫ, заряд почти не тратится. Общение идёт голосом через микрофоны и дужки очков (с памятью, GPS и таймерами)."
                : "Используется камера самого iPhone (удобно для теста без очков).")
        )) {
          Picker("Источник", selection: $captureSourceRaw) {
            ForEach(CaptureSource.allCases, id: \.rawValue) { source in
              Text(source.label).tag(source.rawValue)
            }
          }
          .pickerStyle(.segmented)
        }

        Section(header: Text("Модель и Голос"), footer: Text(voiceEngineRaw == VoiceEngine.fast.rawValue
          ? "Быстрый (Gemini 3.8 Live): минимальная задержка ответа. Изменения голоса и модели применятся при следующем нажатии зелёной трубки."
          : "Живой (Gemini 2.5 Native Audio): эмоциональная интонация, запасной движок.")) {
          Picker("Движок", selection: $voiceEngineRaw) {
            ForEach(VoiceEngine.allCases, id: \.rawValue) { engine in
              Text(engine.label).tag(engine.rawValue)
            }
          }
          .pickerStyle(.segmented)

          Picker("Тембр голоса", selection: $geminiVoiceRaw) {
            ForEach(GeminiVoice.allCases, id: \.rawValue) { voice in
              Text(voice.label).tag(voice.rawValue)
            }
          }
        }

        Section(header: Text("Память, История и Стабильность"), footer: Text(
          "ИИ запоминает заметки навсегда («Запомни, что...»), сохраняет нить разговора между звонками и тихо переподключается за 0.6 сек при скачках LTE/VPN."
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

          Toggle("Помнить прошлые диалоги", isOn: $conversationMemoryEnabled)
          Toggle("Бесшовный авто-реконнект", isOn: $autoReconnectEnabled)
        }

        Section(header: Text("Скорость и Интернет"), footer: Text(
          "Когда «Поиск в Google» выключен, ИИ отвечает в 2–3 раза быстрее (~0.5–1 сек) сразу по картинке с очков. Включайте его, когда нужны свежие новости, цены или поиск мест рядом."
        )) {
          Toggle("Поиск в Google (Web Search)", isOn: $webSearchEnabled)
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
            .frame(minHeight: 160)
        }

        Section(header: Text("Ключ Gemini API"), footer: Text("Бесплатный ключ из Google AI Studio (aistudio.google.com/apikey).")) {
          VStack(alignment: .leading, spacing: 4) {
            Text("API Key")
              .font(.caption)
              .foregroundColor(.secondary)
            TextField("Вставьте ключ Gemini API", text: $geminiAPIKey)
              .autocapitalization(.none)
              .disableAutocorrection(true)
              .font(.system(.body, design: .monospaced))
          }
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
        Text("Все настройки (включая введённый API-ключ и промпт) вернутся к исходным значениям.")
      }
      .onAppear {
        loadCurrentValues()
      }
      .task(id: selectedBackend) {
        await refreshGatewayStatus()
      }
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
