import AppIntents
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}

/// Действие для приложения «Команды»: принимает уведомление или SMS банка
/// и кладёт его в папку inbox. Разбирает текст само приложение.
@available(iOS 16.0, *)
struct AddBankMessage: AppIntent {
  static let title: LocalizedStringResource = "Add bank message"
  static let description = IntentDescription("Adds an expense or income from a bank notification or SMS.")
  static let openAppWhenRun = false

  @Parameter(title: "Title")
  var header: String?

  @Parameter(title: "Message")
  var message: String

  static var parameterSummary: some ParameterSummary {
    Summary("Add bank message: \(\.$header) \(\.$message)")
  }

  func perform() async throws -> some IntentResult {
    let files = FileManager.default
    let dir = try files.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent("inbox", isDirectory: true)
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    let at = Int(Date().timeIntervalSince1970 * 1000)
    let json = try JSONSerialization.data(withJSONObject: [
      "title": header ?? "", "text": message, "at": at,
    ])
    // Телефон может быть заблокирован: файл доступен после первой разблокировки.
    try json.write(
      to: dir.appendingPathComponent("\(at)-\(UUID().uuidString).json"),
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    return .result()
  }
}
