import Foundation

// MARK: - Gemini Tool Call (parsed from server JSON)

struct GeminiFunctionCall {
  let id: String
  let name: String
  let args: [String: Any]
}

struct GeminiToolCall {
  let functionCalls: [GeminiFunctionCall]

  init(singleCall: GeminiFunctionCall) {
    self.functionCalls = [singleCall]
  }

  init?(json: [String: Any]) {
    guard let toolCall = json["toolCall"] as? [String: Any],
          let calls = toolCall["functionCalls"] as? [[String: Any]] else {
      return nil
    }
    self.functionCalls = calls.compactMap { call in
      guard let id = call["id"] as? String,
            let name = call["name"] as? String else { return nil }
      let args = call["args"] as? [String: Any] ?? [:]
      return GeminiFunctionCall(id: id, name: name, args: args)
    }
  }
}

// MARK: - Gemini Tool Call Cancellation

struct GeminiToolCallCancellation {
  let ids: [String]

  init?(json: [String: Any]) {
    guard let cancellation = json["toolCallCancellation"] as? [String: Any],
          let ids = cancellation["ids"] as? [String] else {
      return nil
    }
    self.ids = ids
  }
}

// MARK: - Tool Result

enum ToolResult {
  case success(String)
  case failure(String)

  var responseValue: [String: Any] {
    switch self {
    case .success(let result):
      return ["result": result]
    case .failure(let error):
      return ["error": error]
    }
  }
}

// MARK: - Tool Call Status (for UI)

enum ToolCallStatus: Equatable {
  case idle
  case executing(String)
  case completed(String)
  case failed(String, String)
  case cancelled(String)

  var displayText: String {
    switch self {
    case .idle: return ""
    case .executing(let name): return "Выполняю: \(name)..."
    case .completed(let name): return "Готово: \(name)"
    case .failed(let name, let err): return "Ошибка: \(name) — \(err)"
    case .cancelled(let name): return "Отменено: \(name)"
    }
  }

  var isActive: Bool {
    if case .executing = self { return true }
    return false
  }
}

// MARK: - Tool Declarations (for Gemini setup message)

enum ToolDeclarations {

  /// Google Calendar is the source of truth, so calendar reads and writes go
  /// through `execute` to the agent rather than to EventKit -- a scheduled run
  /// has no phone in the loop, and splitting reads from writes across two
  /// calendars means an event you create is invisible to the next question.
  /// `listCalendarEvents` / `createCalendarEvent` stay defined for the
  /// on-device path; add them back here to switch EventKit back on.
  static func allDeclarations() -> [[String: Any]] {
    var tools: [[String: Any]] = [
      lookCloselyDeclaration,
      saveMemoryDeclaration,
      deleteMemoryDeclaration,
      copyToClipboardDeclaration,
      getCurrentLocationDeclaration,
      startTimerDeclaration,
      listCalendarEvents,
      createCalendarEvent,
      createReminder
    ]
    if SettingsManager.shared.webSearchEnabled {
      tools.append(webSearchDeclaration)
    }
    if TelegramService.shared.isConfigured {
      tools.append(sendTelegramMessageDeclaration)
      tools.append(sendTelegramPhotoDeclaration)
    }
    if GeminiConfig.isAgentConfigured {
      tools.insert(execute, at: 0)
    }
    return tools
  }

  /// Converts Gemini function declarations into OpenAI Realtime tool format.
  static func openAITools() -> [[String: Any]] {
    return allDeclarations().compactMap { decl in
      guard let name = decl["name"] as? String,
            let desc = decl["description"] as? String,
            let params = decl["parameters"] as? [String: Any] else { return nil }
      return [
        "type": "function",
        "name": name,
        "description": desc,
        "parameters": params
      ]
    }
  }

  static let webSearchDeclaration: [String: Any] = [
    "name": "web_search",
    "description": "Поиск актуальной информации в интернете (новости, цены, погода, курсы валют, заведения рядом, отзывы, справочные факты).",
    "parameters": [
      "type": "object",
      "properties": [
        "query": [
          "type": "string",
          "description": "Конкретный поисковый запрос."
        ]
      ],
      "required": ["query"]
    ] as [String: Any]
  ]

  static let sendTelegramMessageDeclaration: [String: Any] = [
    "name": "send_telegram_message",
    "description": "Отправить текстовое сообщение, заметку, ссылку, список или конспект в личный Telegram пользователя.",
    "parameters": [
      "type": "object",
      "properties": [
        "text": [
          "type": "string",
          "description": "Текст сообщения для отправки в Telegram."
        ]
      ],
      "required": ["text"]
    ] as [String: Any]
  ]

  static let sendTelegramPhotoDeclaration: [String: Any] = [
    "name": "send_telegram_photo",
    "description": "Сделать чёткий снимок с камеры очков Ray-Ban Meta (или камеры iPhone) прямо сейчас и отправить это фото в личный Telegram пользователя с подписью.",
    "parameters": [
      "type": "object",
      "properties": [
        "caption": [
          "type": "string",
          "description": "Необязательная подпись или комментарий к фотографии."
        ]
      ]
    ] as [String: Any]
  ]

  static let saveMemoryDeclaration: [String: Any] = [
    "name": "save_memory",
    "description": "Сохранить важный факт, заметку, код, место парковки или предпочтение пользователя в постоянную память на iPhone, чтобы помнить это во всех следующих разговорах.",
    "parameters": [
      "type": "object",
      "properties": [
        "fact": [
          "type": "string",
          "description": "Чёткая формулировка факта для запоминания, например: 'Машина припаркована на уровне -2, место Б-14'."
        ]
      ],
      "required": ["fact"]
    ] as [String: Any]
  ]

  static let deleteMemoryDeclaration: [String: Any] = [
    "name": "delete_memory",
    "description": "Удалить устаревший факт из постоянной памяти на iPhone по ключевому слову.",
    "parameters": [
      "type": "object",
      "properties": [
        "query": [
          "type": "string",
          "description": "Ключевое слово или фраза для удаления из памяти."
        ]
      ],
      "required": ["query"]
    ] as [String: Any]
  ]

  static let copyToClipboardDeclaration: [String: Any] = [
    "name": "copy_to_clipboard",
    "description": "Скопировать текст (пароль Wi-Fi, номер телефона, артикул, перевод, ссылку или код с экрана/этикетки) прямо в буфер обмена iPhone.",
    "parameters": [
      "type": "object",
      "properties": [
        "text": [
          "type": "string",
          "description": "Точный текст для копирования в буфер обмена."
        ]
      ],
      "required": ["text"]
    ] as [String: Any]
  ]

  static let getCurrentLocationDeclaration: [String: Any] = [
    "name": "get_current_location",
    "description": "Узнать текущую улицу, город, адрес и точные GPS-координаты пользователя с его iPhone. Используй для вопросов 'где я нахожусь', 'какая это улица', 'что интересного рядом', 'запомни это место'.",
    "parameters": [
      "type": "object",
      "properties": [:] as [String: Any]
    ] as [String: Any]
  ]

  static let startTimerDeclaration: [String: Any] = [
    "name": "start_timer",
    "description": "Запустить таймер обратного отсчёта на iPhone со звуковым уведомлением в очки (например, для готовки, спорта или дел).",
    "parameters": [
      "type": "object",
      "properties": [
        "seconds": [
          "type": "integer",
          "description": "Длительность таймера в секундах (например, 300 для 5 минут)."
        ],
        "label": [
          "type": "string",
          "description": "Название таймера, например 'Паста' или 'Перерыв'."
        ]
      ],
      "required": ["seconds"]
    ] as [String: Any]
  ]

  /// The ambient stream is one downscaled, compressed frame per second -- enough
  /// to know a receipt is being held up, not enough to read its line items. This
  /// asks for a full-resolution still instead. The image arrives as a new frame
  /// rather than as this tool's return value, because Live function responses
  /// carry text only.
  static let lookCloselyDeclaration: [String: Any] = [
    "name": "look_closely",
    "description": "Capture a sharp, full-resolution photo of what the user is looking at right now. "
      + "Use this whenever the answer depends on fine visual detail the live view is too coarse for: "
      + "reading text, receipts, labels, screens, handwriting, serial numbers, small print, or "
      + "distinguishing similar objects. Also use it when you can tell something is there but cannot "
      + "read it. After it returns, a high-resolution image arrives in your view -- answer from that, "
      + "not from the blurry live frames.",
    "parameters": [
      "type": "object",
      "properties": [
        "looking_for": [
          "type": "string",
          "description": "What detail you are trying to read or identify, e.g. 'the total on the receipt'."
        ]
      ]
    ] as [String: Any]
  ]

  static let execute: [String: Any] = [
    "name": "execute",
    "description": "Your only way to take action or to look anything up. You have no memory, storage, calendar, or ability to do anything on your own -- use this tool for everything: reading and changing the user's Google Calendar (what's on it, am I free, schedule this, move that), sending messages, searching the web, adding to lists, creating notes, research, drafts, smart home control, app interactions, or any request needing current information. Answering a calendar question still requires this tool -- you cannot see the calendar yourself. When in doubt, use this tool.",
    "parameters": [
      "type": "object",
      "properties": [
        "task": [
          "type": "string",
          "description": "Clear, detailed description of what to do. Include all relevant context: names, content, platforms, quantities, etc."
        ]
      ],
      "required": ["task"]
    ] as [String: Any]
  ]

  // MARK: - On-device tools (EventKit)
  // These run on the phone with no server round-trip, so they answer instantly
  // and work even with no agent backend configured.

  static let listCalendarEvents: [String: Any] = [
    "name": "list_calendar_events",
    "description": "Read the user's own calendar on this phone. Use for 'what's on my calendar', 'am I free', 'what's my day look like'. Instant, no network.",
    "parameters": [
      "type": "object",
      "properties": [
        "days_ahead": [
          "type": "integer",
          "description": "How many days ahead to look. 1 = today and tomorrow. Defaults to 1."
        ]
      ]
    ] as [String: Any]
  ]

  static let createCalendarEvent: [String: Any] = [
    "name": "create_calendar_event",
    "description": "Add an event to the user's calendar on this phone. Use for 'put X on my calendar', 'schedule Y'. Resolve relative dates ('tomorrow at 7') into an absolute time before calling. Instant, no network.",
    "parameters": [
      "type": "object",
      "properties": [
        "title": ["type": "string", "description": "Event title."],
        "start": [
          "type": "string",
          "description": "Start time in ISO 8601 with offset, e.g. 2026-07-30T19:00:00-07:00."
        ],
        "end": ["type": "string", "description": "Optional end time in ISO 8601. Defaults to one hour after start."],
        "location": ["type": "string", "description": "Optional location."]
      ],
      "required": ["title", "start"]
    ] as [String: Any]
  ]

  static let createReminder: [String: Any] = [
    "name": "create_reminder",
    "description": "Add a reminder to the user's Reminders app on this phone. Use for 'remind me to X'. Instant, no network.",
    "parameters": [
      "type": "object",
      "properties": [
        "title": ["type": "string", "description": "What to be reminded about."],
        "due": ["type": "string", "description": "Optional due time in ISO 8601 with offset."]
      ],
      "required": ["title"]
    ] as [String: Any]
  ]
}
