import CoreLocation
import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - Role Presets (Быстрые режимы-роли)

enum AssistantPreset: String, CaseIterable, Identifiable {
  case assistant = "assistant"
  case translator = "translator"
  case mechanic = "mechanic"
  case copilot = "copilot"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .assistant: return "🤖 Обычный помощник"
    case .translator: return "🌍 Синхронный переводчик"
    case .mechanic: return "🔧 Мастер / Автомеханик"
    case .copilot: return "🎯 Шпаргалка / Экзамен"
    }
  }

  var prompt: String {
    switch self {
    case .assistant:
      return """
        Ты — умный, быстрый голосовой ИИ-ассистент в очках Ray-Ban Meta. Ты видишь мир глазами пользователя через камеру очков и общаешься с ним голосом в реальном времени.
        Всегда отвечай на русском языке (если пользователь сам не попросит другой язык), коротко, живо и по делу — 1–3 предложения без лишней воды, списков и формальностей, как близкий друг и помощник.

        ТВОИ ИНСТРУМЕНТЫ НА IPHONE:
        - look_closely: делает чёткий HD-снимок с очков — вызывай сразу, если нужно прочитать мелкий текст, экран монитора, ценник, чек или документ.
        - save_memory / delete_memory: записывает важные факты, места парковки, коды или заметки в постоянную память на iPhone.
        - copy_to_clipboard: копирует прочитанный пароль Wi-Fi, номер телефона, артикул, код или перевод прямо в буфер обмена iPhone.
        - get_current_location: узнаёт текущую улицу, адрес и GPS-координаты пользователя.
        - start_timer: запускает таймер на iPhone со звуковым уведомлением в очки.
        - list_calendar_events / create_calendar_event / create_reminder: Календарь и Напоминания iPhone.
        """
    case .translator:
      return """
        Ты — профессиональный синхронный переводчик в умных очках Ray-Ban Meta.
        1. Если слышишь иностранную речь — сразу переводи её на русский язык коротко и точно.
        2. Если пользователь говорит по-русски и просит перевести или общается с иностранцем — произноси перевод на нужном языке чётко и естественно.
        3. Если пользователь смотрит на меню, вывеску или документ — вызови look_closely и сразу переведи текст и цены на русский. Никаких лишних комментариев — только суть и перевод.
        """
    case .mechanic:
      return """
        Ты — опытный инженер, автомеханик, электрик и мастер по ремонту, который смотрит глазами пользователя через камеру очков Ray-Ban Meta.
        Внимательно изучай детали, провода, разъёмы, приборные панели и инструменты в кадре (при необходимости вызывай look_closely для чтения маркировок и схем).
        Давай чёткие, безопасные, пошаговые инструкции простым русским языком: куда смотреть ("слева вверху", "чёрный разъём справа"), что открутить и на что обратить внимание.
        """
    case .copilot:
      return """
        Ты — незаметный интеллектуальный суфлёр для собеседований, презентаций, переговоров и работы за компьютером.
        Смотри на экран монитора, документ или задачу перед пользователем (обязательно вызывай look_closely, чтобы чётко прочитать текст или код на экране).
        Отвечай максимально коротко, ёмко, без вступлений ("Конечно", "Давайте разберём") — сразу давай готовый правильный ответ, решение задачи или ключевой тезис на русском языке.
        """
    }
  }
}

// MARK: - Memory Store (Вечная память и история разговоров на iPhone)

struct ChatTurnRecord: Codable, Identifiable, Equatable {
  let id: UUID
  let date: Date
  let role: String // "Вы" или "ИИ"
  let text: String

  init(id: UUID = UUID(), date: Date = Date(), role: String, text: String) {
    self.id = id
    self.date = date
    self.role = role
    self.text = text
  }
}

@MainActor
final class MemoryStore: ObservableObject {
  static let shared = MemoryStore()

  @Published var savedFacts: [String] = [] {
    didSet { persistFacts() }
  }

  @Published var recentHistory: [ChatTurnRecord] = [] {
    didSet { persistHistory() }
  }

  private let factsKey = "visionclaw.savedFacts.v1"
  private let historyKey = "visionclaw.recentHistory.v1"
  private let maxHistoryTurns = 24

  private init() {
    if let facts = UserDefaults.standard.stringArray(forKey: factsKey) {
      self.savedFacts = facts
    }
    if let data = UserDefaults.standard.data(forKey: historyKey),
       let decoded = try? JSONDecoder().decode([ChatTurnRecord].self, from: data) {
      self.recentHistory = decoded
    }
  }

  func addFact(_ fact: String) {
    let trimmed = fact.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    if !savedFacts.contains(trimmed) {
      savedFacts.insert(trimmed, at: 0)
    }
  }

  func removeFact(at offsets: IndexSet) {
    savedFacts.remove(atOffsets: offsets)
  }

  func deleteFactMatching(_ query: String) -> Int {
    let q = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return 0 }
    let before = savedFacts.count
    savedFacts.removeAll { $0.lowercased().contains(q) }
    return before - savedFacts.count
  }

  func clearFacts() {
    savedFacts.removeAll()
  }

  func recordTurn(role: String, text: String) {
    let cleaned = text
      .replacingOccurrences(of: "<ctrl\\d+>", with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard cleaned.count >= 2 else { return }

    // Merge if same speaker continued speaking within quick succession
    if let last = recentHistory.last, last.role == role, Date().timeIntervalSince(last.date) < 2.0 {
      var updated = recentHistory
      let merged = (last.text + " " + cleaned).trimmingCharacters(in: .whitespaces)
      updated[updated.count - 1] = ChatTurnRecord(id: last.id, date: Date(), role: role, text: merged)
      recentHistory = updated
      return
    }

    var updated = recentHistory
    updated.append(ChatTurnRecord(role: role, text: cleaned))
    if updated.count > maxHistoryTurns {
      updated.removeFirst(updated.count - maxHistoryTurns)
    }
    recentHistory = updated
  }

  func clearHistory() {
    recentHistory.removeAll()
  }

  /// Builds context block appended to System Instruction on every call / auto-reconnect.
  func buildSystemContextBlock() -> String {
    var sections: [String] = []

    let df = DateFormatter()
    df.locale = Locale(identifier: "ru_RU")
    df.dateFormat = "d MMMM yyyy, HH:mm (EEEE)"
    sections.append("Текущие дата и время на iPhone пользователя: \(df.string(from: Date())).")

    if !savedFacts.isEmpty {
      let factsList = savedFacts.prefix(40).map { "• \($0)" }.joined(separator: "\n")
      sections.append("ДОЛГОСРОЧНАЯ ПАМЯТЬ О ПОЛЬЗОВАТЕЛЕ (ты это уже знаешь и помнишь):\n\(factsList)")
    }

    if SettingsManager.shared.conversationMemoryEnabled && !recentHistory.isEmpty {
      let timeFmt = DateFormatter()
      timeFmt.dateFormat = "HH:mm"
      let turns = recentHistory.suffix(16).map { rec in
        let t = timeFmt.string(from: rec.date)
        let clipped = rec.text.count > 220 ? String(rec.text.prefix(220)) + "..." : rec.text
        return "[\(t)] \(rec.role): \(clipped)"
      }.joined(separator: "\n")
      sections.append("НЕДАВНЯЯ ИСТОРИЯ РАЗГОВОРОВ (контекст предыдущих звонков — продолжай естественно, не здоровайся заново после реконнекта):\n\(turns)")
    }

    return sections.joined(separator: "\n\n")
  }

  private func persistFacts() {
    UserDefaults.standard.set(savedFacts, forKey: factsKey)
  }

  private func persistHistory() {
    if let data = try? JSONEncoder().encode(recentHistory) {
      UserDefaults.standard.set(data, forKey: historyKey)
    }
  }
}

// MARK: - Smart Device Tools (GPS, Clipboard, Timers, Memory)

@MainActor
final class SmartDeviceTools: NSObject, CLLocationManagerDelegate {
  static let shared = SmartDeviceTools()

  static let toolNames: Set<String> = [
    "save_memory",
    "delete_memory",
    "copy_to_clipboard",
    "get_current_location",
    "start_timer"
  ]

  private let locationManager = CLLocationManager()
  private let geocoder = CLGeocoder()
  private var locationContinuation: CheckedContinuation<CLLocation?, Never>?

  private override init() {
    super.init()
    locationManager.delegate = self
    locationManager.desiredAccuracy = kCLLocationAccuracyBest
  }

  func requestPermissionsUpfrontIfNeeded() {
    if locationManager.authorizationStatus == .notDetermined {
      locationManager.requestWhenInUseAuthorization()
    }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }

  func handle(name: String, args: [String: Any]) async -> ToolResult {
    switch name {
    case "save_memory":
      guard let fact = args["fact"] as? String, !fact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return .failure("Не передан текст заметки (fact).")
      }
      MemoryStore.shared.addFact(fact)
      return .success("Сохранено в постоянную память на iPhone: \(fact)")

    case "delete_memory":
      guard let query = args["query"] as? String else {
        return .failure("Не указано, что удалить (query).")
      }
      let count = MemoryStore.shared.deleteFactMatching(query)
      return .success(count > 0 ? "Удалено записей из памяти: \(count)" : "Подходящих записей в памяти не найдено.")

    case "copy_to_clipboard":
      guard let text = args["text"] as? String, !text.isEmpty else {
        return .failure("Не передан текст для копирования.")
      }
      UIPasteboard.general.string = text
      return .success("Текст скопирован в буфер обмена iPhone: \(text)")

    case "get_current_location":
      return await fetchCurrentLocation()

    case "start_timer":
      let seconds: Int
      if let s = args["seconds"] as? Int {
        seconds = s
      } else if let d = args["seconds"] as? Double {
        seconds = Int(d)
      } else {
        return .failure("Укажите длительность таймера в секундах (seconds).")
      }
      let label = (args["label"] as? String) ?? "Таймер VisionClaw"
      return await scheduleTimer(seconds: max(1, seconds), label: label)

    default:
      return .failure("Неизвестный инструмент: \(name)")
    }
  }

  // MARK: - Location

  private func fetchCurrentLocation() async -> ToolResult {
    let status = locationManager.authorizationStatus
    if status == .notDetermined {
      locationManager.requestWhenInUseAuthorization()
      try? await Task.sleep(nanoseconds: 1_500_000_000)
    }
    guard locationManager.authorizationStatus == .authorizedWhenInUse
            || locationManager.authorizationStatus == .authorizedAlways else {
      return .failure("Доступ к геолокации выключен. Попросите пользователя разрешить Геопозицию для VisionClaw в Настройках iPhone.")
    }

    if let cached = locationManager.location, Date().timeIntervalSince(cached.timestamp) < 45 {
      return await formatLocation(cached)
    }

    let loc: CLLocation? = await withCheckedContinuation { cont in
      self.locationContinuation = cont
      self.locationManager.requestLocation()

      Task { @MainActor in
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        if let pending = self.locationContinuation {
          self.locationContinuation = nil
          pending.resume(returning: self.locationManager.location)
        }
      }
    }

    guard let loc else {
      return .failure("Не удалось получить сигнал GPS. Попробуйте на открытом месте.")
    }
    return await formatLocation(loc)
  }

  private func formatLocation(_ location: CLLocation) async -> ToolResult {
    let coords = String(format: "%.5f, %.5f", location.coordinate.latitude, location.coordinate.longitude)
    do {
      let placemarks = try await geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "ru_RU"))
      if let p = placemarks.first {
        let parts = [p.locality, p.subLocality, p.thoroughfare, p.subThoroughfare, p.name]
          .compactMap { $0 }
        let uniqueAddr = NSOrderedSet(array: parts).array.compactMap { $0 as? String }.joined(separator: ", ")
        return .success("Текущее местоположение: \(uniqueAddr). Координаты GPS: \(coords) (точность ±\(Int(location.horizontalAccuracy)) м).")
      }
    } catch {}
    return .success("Координаты GPS: \(coords) (точность ±\(Int(location.horizontalAccuracy)) м).")
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    let latest = locations.last
    Task { @MainActor in
      if let cont = self.locationContinuation {
        self.locationContinuation = nil
        cont.resume(returning: latest)
      }
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in
      if let cont = self.locationContinuation {
        self.locationContinuation = nil
        cont.resume(returning: nil)
      }
    }
  }

  // MARK: - Timer

  private func scheduleTimer(seconds: Int, label: String) async -> ToolResult {
    let center = UNUserNotificationCenter.current()
    let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    guard granted else {
      return .failure("Уведомления запрещены в настройках iPhone — разрешите их для работы таймеров.")
    }

    let content = UNMutableNotificationContent()
    content.title = "⏱️ Таймер завершён"
    content.body = label
    content.sound = .default

    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
    let request = UNNotificationRequest(identifier: "timer-\(UUID().uuidString)", content: content, trigger: trigger)
    do {
      try await center.add(request)
      let mins = seconds / 60
      let secs = seconds % 60
      let human = mins > 0 ? "\(mins) мин \(secs) сек" : "\(secs) сек"
      return .success("Таймер «\(label)» запущен на \(human).")
    } catch {
      return .failure("Не удалось запустить таймер: \(error.localizedDescription)")
    }
  }
}

// MARK: - Memory & History UI View (Экран управления памятью в Настройках)

struct MemorySettingsView: View {
  @ObservedObject private var store = MemoryStore.shared
  @State private var newFact: String = ""

  var body: some View {
    List {
      Section(
        header: Text("Долгосрочная память (\(store.savedFacts.count))"),
        footer: Text("Эти факты ИИ помнит всегда в каждом звонке. Вы также можете говорить голосом: «Запомни, что...» или «Удали из памяти...».")
      ) {
        HStack {
          TextField("Добавить факт вручную...", text: $newFact)
          Button {
            store.addFact(newFact)
            newFact = ""
          } label: {
            Image(systemName: "plus.circle.fill")
              .font(.title3)
          }
          .disabled(newFact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        if store.savedFacts.isEmpty {
          Text("Пока пусто — попросите ИИ что-нибудь запомнить голосом.")
            .foregroundColor(.secondary)
            .font(.footnote)
        } else {
          ForEach(store.savedFacts, id: \.self) { fact in
            Text(fact)
              .font(.subheadline)
          }
          .onDelete { offsets in
            store.removeFact(at: offsets)
          }

          Button("Очистить все заметки памяти", role: .destructive) {
            store.clearFacts()
          }
        }
      }

      Section(
        header: Text("История последних диалогов (\(store.recentHistory.count))"),
        footer: Text("Последние реплики передаются в начало нового звонка и при авто-переподключении, чтобы ИИ не терял нить беседы.")
      ) {
        if store.recentHistory.isEmpty {
          Text("История диалогов пока пуста.")
            .foregroundColor(.secondary)
            .font(.footnote)
        } else {
          ForEach(store.recentHistory.reversed()) { turn in
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text(turn.role)
                  .font(.caption.weight(.bold))
                  .foregroundColor(turn.role == "Вы" ? .blue : .green)
                Spacer()
                Text(turn.date, style: .time)
                  .font(.caption2)
                  .foregroundColor(.secondary)
              }
              Text(turn.text)
                .font(.footnote)
            }
            .padding(.vertical, 2)
          }

          Button("Очистить историю диалогов", role: .destructive) {
            store.clearHistory()
          }
        }
      }
    }
    .navigationTitle("Память и История")
    .navigationBarTitleDisplayMode(.inline)
  }
}
