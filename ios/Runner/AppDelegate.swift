import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var exportResult: FlutterResult?
  private var exportDirectory: URL?
  private var exportChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "StayUPScheduleExport") {
      let channel = FlutterMethodChannel(
        name: "stayup/schedule_export", binaryMessenger: registrar.messenger())
      exportChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(FlutterError(code: "unavailable", message: nil, details: nil))
          return
        }
        guard call.method == "exportJson" else {
          result(FlutterMethodNotImplemented)
          return
        }
        self.exportJSON(call.arguments, result: result)
      }
    }
  }

  private func exportJSON(_ arguments: Any?, result: @escaping FlutterResult) {
    guard exportResult == nil,
          let values = arguments as? [String: Any],
          let name = values["name"] as? String,
          let content = values["content"] as? String,
          !name.isEmpty, name == (name as NSString).lastPathComponent,
          name.hasSuffix(".json") else {
      result(FlutterError(code: "invalid_export", message: nil, details: nil))
      return
    }
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    guard var presenter = window?.rootViewController else {
      result(FlutterError(code: "no_window", message: nil, details: nil))
      return
    }
    while let presented = presenter.presentedViewController { presenter = presented }
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent(name)
      try content.write(to: file, atomically: true, encoding: .utf8)
      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      } else {
        picker = UIDocumentPickerViewController(url: file, in: .exportToService)
      }
      exportResult = result
      exportDirectory = directory
      picker.delegate = self
      presenter.present(picker, animated: true)
    } catch {
      try? FileManager.default.removeItem(at: directory)
      result(FlutterError(code: "export_failed", message: error.localizedDescription, details: nil))
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finishExport(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishExport(false)
  }

  private func finishExport(_ saved: Bool) {
    let result = exportResult
    exportResult = nil
    if let directory = exportDirectory {
      try? FileManager.default.removeItem(at: directory)
    }
    exportDirectory = nil
    result?(saved)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    NSLog("[StayUP] willPresent notification id=%@ title=%@", notification.request.identifier, notification.request.content.title)
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }
}
