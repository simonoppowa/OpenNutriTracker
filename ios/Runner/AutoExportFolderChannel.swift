import Flutter
import UIKit
import UniformTypeIdentifiers

/// Connects `PlatformAutoExportFolder` in Dart to the folder picker and to
/// `AutoExportFolderAccess`. The Android side is `AutoExportFolderChannel.kt`.
final class AutoExportFolderChannel: NSObject {
  private let access: AutoExportFolderAccess
  /// One step at a time: Dart stops waiting for a folder that hangs, and a
  /// step that still ends later may not run into the next export's.
  private let steps = DispatchQueue(label: "auto_export", qos: .userInitiated)
  private var pendingPick: FlutterResult?
  private var backgroundTask = UIBackgroundTaskIdentifier.invalid
  /// Exports that run or wait for the one before them.
  private var exports = 0

  /// The messenger keeps the channel alive.
  static func register(with messenger: FlutterBinaryMessenger) {
    let support = FileManager.default.urls(
      for: .applicationSupportDirectory,
      in: .userDomainMask
    )[0]
    let folder = AutoExportFolderChannel(
      access: AutoExportFolderAccess(
        bookmarks: support.appendingPathComponent("auto_export", isDirectory: true)
      )
    )
    FlutterMethodChannel(
      name: "com.opennutritracker/auto_export",
      binaryMessenger: messenger
    ).setMethodCallHandler { folder.handle($0, $1) }
  }

  private init(access: AutoExportFolderAccess) {
    self.access = access
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let access = self.access
    let arguments = call.arguments as? [String: Any] ?? [:]
    /// Thrown rather than trapped: a mismatch with Dart is a failed export,
    /// not a crash.
    func argument<T>(_ name: String) throws -> T {
      guard let value = arguments[name] as? T else {
        throw AutoExportFolderError.writeFailed
      }
      return value
    }

    switch call.method {
    case "pick":
      pick(result)
    case "keepRunning":
      keepRunning()
      result(nil)
    case "stopRunning":
      stopRunning()
      result(nil)
    case "release":
      answer(result) { try access.release(argument("folder")) }
    case "name":
      answer(result) { try access.name(argument("folder")) }
    case "list":
      answer(result) { try access.list(argument("folder"), names: argument("names")) }
    case "create":
      answer(result) {
        let bytes: FlutterStandardTypedData = try argument("bytes")
        try access.create(argument("folder"), name: argument("name"), bytes: bytes.data)
      }
    case "rename":
      answer(result) {
        try access.rename(argument("folder"), from: argument("from"), to: argument("to"))
      }
    case "delete":
      answer(result) { try access.delete(argument("folder"), name: argument("name")) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func answer<T>(_ result: @escaping FlutterResult, _ work: @escaping () throws -> T) {
    steps.async {
      let outcome = Result { try work() }
      DispatchQueue.main.async {
        switch outcome {
        case .success(let value):
          result(T.self == Void.self ? nil : value)
        case .failure(let error):
          result(self.flutterError(error))
        }
      }
    }
  }

  private func flutterError(_ error: Error) -> FlutterError {
    var reason = AutoExportFolderError(error)
    // On a locked device files can be out of reach for a while. The folder
    // is fine then, and asking for a new one would be wrong.
    if reason == .accessLost || reason == .folderMissing,
      !UIApplication.shared.isProtectedDataAvailable
    {
      reason = .writeFailed
    }
    // Domain and number only: the description carries the folder's path,
    // which has no place in a log.
    let cause = error as NSError
    return FlutterError(
      code: reason.rawValue,
      message: "\(cause.domain) \(cause.code)",
      details: nil
    )
  }

  // MARK: Finishing in the background

  /// iOS suspends an app seconds after the user leaves it, which is when most
  /// exports run. This asks for the time to finish one, half a minute or so.
  /// An export cut off after that is repaired by the next one.
  private func keepRunning() {
    exports += 1
    guard backgroundTask == .invalid else { return }
    backgroundTask = UIApplication.shared.beginBackgroundTask(
      withName: "Automatic export"
    ) { [weak self] in self?.endBackgroundTask() }
  }

  private func stopRunning() {
    exports = max(0, exports - 1)
    if exports == 0 { endBackgroundTask() }
  }

  private func endBackgroundTask() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }

  // MARK: Picking

  private func pick(_ result: @escaping FlutterResult) {
    guard pendingPick == nil else {
      result(nil)
      return
    }
    guard let presenter = topViewController() else {
      result(flutterError(AutoExportFolderError.noFolderPicker))
      return
    }
    pendingPick = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    // Swiping the sheet away is a cancel too.
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
    // UIKit only logs a refusal, and the page would wait for an answer that
    // never comes.
    if picker.presentingViewController == nil {
      pendingPick = nil
      result(flutterError(AutoExportFolderError.noFolderPicker))
    }
  }

  private func finishPick(_ folder: URL?) {
    guard let result = pendingPick else { return }
    pendingPick = nil
    guard let folder = folder else {
      result(nil)
      return
    }
    answer(result) { [access] in
      let kept = try access.keep(folder)
      return ["folder": kept.id, "name": kept.name]
    }
  }

  private func topViewController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
  }
}

extension AutoExportFolderChannel: UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    finishPick(urls.first)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishPick(nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finishPick(nil)
  }
}
