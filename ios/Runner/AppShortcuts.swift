import AppIntents
import Flutter

/// What Shortcuts and Siri actions asked for, until Dart takes it (#1414).
///
/// Kept in memory only. The actions never touch the diary: its boxes are
/// encrypted and belong to Dart, which checks the values
/// (`AppShortcutRequest`) and opens a form for the user to confirm.
@MainActor
final class AppShortcutRequests {
  static let shared = AppShortcutRequests()

  /// A shortcut can run an action in a loop.
  private static let limit = 10

  private var pending: [[String: Any]] = []
  private var channel: FlutterMethodChannel?

  func connect(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.opennutritracker/app_shortcuts",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "takePendingRequests" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self.pending)
      self.pending = []
    }
    self.channel = channel
  }

  /// Values that were not given are left out of the request.
  func add(action: String, values: [String: Any?]) {
    var request = values.compactMapValues { $0 }
    request["action"] = action
    pending.append(request)
    if pending.count > Self.limit { pending.removeFirst() }
    // At a cold start nobody listens yet; the main screen asks by itself.
    channel?.invokeMethod("requestArrived", arguments: nil)
  }
}

/// The raw values are the names of `IntakeTypeEntity` in Dart.
@available(iOS 16.0, *)
enum ShortcutMeal: String, AppEnum {
  case breakfast, lunch, dinner, snack

  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Meal"

  static var caseDisplayRepresentations: [ShortcutMeal: DisplayRepresentation] = [
    .breakfast: "Breakfast",
    .lunch: "Lunch",
    .dinner: "Dinner",
    .snack: "Snack",
  ]
}

@available(iOS 16.0, *)
struct QuickAddIntent: AppIntent {
  static var title: LocalizedStringResource = "Quick Add"
  static var description = IntentDescription(
    "Opens a food entry for today with these values. Nothing is logged until you confirm it in the app."
  )
  static var openAppWhenRun = true

  @Parameter(title: "Name", requestValueDialog: "What did you eat?")
  var name: String

  // The ranges are the limits in `AppShortcutRequest`. iOS asks again for a
  // value outside them, which is when the optional ones need their question.
  @Parameter(
    title: "Energy (kcal)",
    description: "Always in kcal. If the app is set to kJ or Wh, it converts the value. Divide a value in kJ by 4.184 first, or one in Wh by 1.162.",
    controlStyle: .field,
    inclusiveRange: (1, 20_000),
    requestValueDialog: "How many calories?"
  )
  var energy: Double

  @Parameter(
    title: "Carbs (g)",
    controlStyle: .field,
    inclusiveRange: (0, 5_000),
    requestValueDialog: "How many grams of carbs?"
  )
  var carbs: Double?

  @Parameter(
    title: "Fat (g)",
    controlStyle: .field,
    inclusiveRange: (0, 5_000),
    requestValueDialog: "How many grams of fat?"
  )
  var fat: Double?

  @Parameter(
    title: "Protein (g)",
    controlStyle: .field,
    inclusiveRange: (0, 5_000),
    requestValueDialog: "How many grams of protein?"
  )
  var protein: Double?

  @Parameter(
    title: "Meal",
    description: "Without one, the app picks the meal by the time of day."
  )
  var meal: ShortcutMeal?

  static var parameterSummary: some ParameterSummary {
    Summary("Quick add \(\.$name) with \(\.$energy) kcal") {
      \.$carbs
      \.$fat
      \.$protein
      \.$meal
    }
  }

  @MainActor
  func perform() async throws -> some IntentResult {
    AppShortcutRequests.shared.add(
      action: "quickAdd",
      values: [
        "name": name,
        "energyKcal": energy,
        "carbs": carbs,
        "fat": fat,
        "protein": protein,
        "meal": meal?.rawValue,
      ]
    )
    return .result()
  }
}

@available(iOS 16.0, *)
struct DescribeMealIntent: AppIntent {
  static var title: LocalizedStringResource = "Describe a Meal"
  static var description = IntentDescription(
    "Opens the app with this description, ready to be matched with foods. Nothing is logged until you confirm it in the app."
  )
  static var openAppWhenRun = true

  @Parameter(
    title: "Description",
    inputOptions: String.IntentInputOptions(multiline: true),
    requestValueDialog: "What did you eat?"
  )
  var text: String

  @Parameter(
    title: "Meal",
    description: "Without one, the app picks the meal by the time of day."
  )
  var meal: ShortcutMeal?

  static var parameterSummary: some ParameterSummary {
    Summary("Describe \(\.$text) as a meal") {
      \.$meal
    }
  }

  @MainActor
  func perform() async throws -> some IntentResult {
    AppShortcutRequests.shared.add(
      action: "describeMeal",
      values: ["text": text, "meal": meal?.rawValue]
    )
    return .result()
  }
}

/// Makes the actions available in Siri and Spotlight without the user having
/// to build a shortcut first. A phrase cannot hold free text, so Siri asks
/// for the food after it.
@available(iOS 16.0, *)
struct AppShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: DescribeMealIntent(),
      phrases: [
        "Describe a meal in \(.applicationName)",
        "Log a meal in \(.applicationName)",
        "Log food in \(.applicationName)",
      ],
      systemImageName: "text.bubble"
    )
    AppShortcut(
      intent: QuickAddIntent(),
      phrases: [
        "Quick add in \(.applicationName)",
        "Add calories in \(.applicationName)",
      ],
      systemImageName: "plus.circle"
    )
  }
}
