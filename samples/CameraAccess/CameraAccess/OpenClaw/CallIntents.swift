import AppIntents
import Combine
import Foundation

/// Starting and ending a VisionClaw session from Siri, Shortcuts, or iPhone Action Button.
@MainActor
final class CallCommands {
  static let shared = CallCommands()
  let startRequests = PassthroughSubject<Void, Never>()
  let endRequests = PassthroughSubject<Void, Never>()
  let toggleRequests = PassthroughSubject<Void, Never>()
}

@available(iOS 16.0, *)
struct StartVisionClawIntent: AppIntent {
  static var title: LocalizedStringResource = "Запустить ИИ в очках"
  static var description = IntentDescription("Открывает VisionClaw, включает стрим с очков Ray-Ban и голосовой диалог с Gemini.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    CallCommands.shared.startRequests.send()
    return .result()
  }
}

@available(iOS 16.0, *)
struct ToggleVisionClawIntent: AppIntent {
  static var title: LocalizedStringResource = "Вкл/Выкл звонок ИИ (Action Button)"
  static var description = IntentDescription("Удобно для кнопки Action Button на iPhone: запускает или останавливает разговор с ИИ в очках.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    CallCommands.shared.toggleRequests.send()
    return .result()
  }
}

@available(iOS 16.0, *)
struct EndVisionClawIntent: AppIntent {
  static var title: LocalizedStringResource = "Завершить звонок ИИ"
  static var description = IntentDescription("Останавливает текущую голосовую сессию VisionClaw.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    CallCommands.shared.endRequests.send()
    return .result()
  }
}

@available(iOS 16.0, *)
struct VisionClawShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: StartVisionClawIntent(),
      phrases: [
        "Запусти \(.applicationName)",
        "Включи очки в \(.applicationName)",
        "Поговорить с \(.applicationName)"
      ],
      shortTitle: "Запустить ИИ",
      systemImageName: "eyeglasses"
    )
    AppShortcut(
      intent: ToggleVisionClawIntent(),
      phrases: [
        "Переключи звонок в \(.applicationName)"
      ],
      shortTitle: "Action Button (Вкл/Выкл)",
      systemImageName: "phone.circle.fill"
    )
    AppShortcut(
      intent: EndVisionClawIntent(),
      phrases: [
        "Выключи \(.applicationName)",
        "Заверши звонок \(.applicationName)"
      ],
      shortTitle: "Завершить звонок",
      systemImageName: "phone.down.fill"
    )
  }
}
