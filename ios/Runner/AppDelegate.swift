import Flutter
import UIKit
import UniformTypeIdentifiers
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var directoryResult: FlutterResult?
  private var exportResult: FlutterResult?
  private var directoryURL: URL?
  private var directoryScoped = false

  private func releaseDirectory() {
    if directoryScoped { directoryURL?.stopAccessingSecurityScopedResource() }
    directoryURL = nil
    directoryScoped = false
  }

  private func pickDirectory(_ result: @escaping FlutterResult) {
    guard directoryResult == nil && exportResult == nil else {
      result(FlutterError(code: "busy", message: "目录选择器已打开", details: nil))
      return
    }
    var presenter = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }?.rootViewController
    while let presented = presenter?.presentedViewController { presenter = presented }
    guard let presenter = presenter else {
      result(FlutterError(code: "directory", message: "无法打开目录选择器", details: nil))
      return
    }
    releaseDirectory()
    directoryResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
    picker.allowsMultipleSelection = false
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  private func exportFiles(_ paths: [String], result: @escaping FlutterResult) {
    guard directoryResult == nil && exportResult == nil else {
      result(FlutterError(code: "busy", message: "文件选择器已打开", details: nil))
      return
    }
    var presenter = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
      .first { $0.isKeyWindow }?.rootViewController
    while let presented = presenter?.presentedViewController { presenter = presented }
    guard let presenter = presenter, !paths.isEmpty,
          paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }) else {
      result(FlutterError(code: "export", message: "无法导出文件", details: nil))
      return
    }
    exportResult = result
    let picker = UIDocumentPickerViewController(forExporting: paths.map { URL(fileURLWithPath: $0) }, asCopy: true)
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if let result = exportResult {
      exportResult = nil
      result(true)
      return
    }
    let result = directoryResult
    directoryResult = nil
    guard let url = urls.first else { result?(nil); return }
    directoryScoped = url.startAccessingSecurityScopedResource()
    directoryURL = url
    result?(["path": url.path, "name": url.lastPathComponent, "directory": true])
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if let result = exportResult {
      exportResult = nil
      result(false)
      return
    }
    let result = directoryResult
    directoryResult = nil
    result?(nil)
  }
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Cookie reads use webview_flutter. This channel only clears every WebKit
    // data type, including IndexedDB and service-worker caches between logins.
    let webViewData = FlutterMethodChannel(
      name: "oho/webview_data",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    webViewData.setMethodCallHandler { call, result in
      guard call.method == "clear" else {
        result(FlutterMethodNotImplemented)
        return
      }
      WKWebsiteDataStore.default().removeData(
        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
        modifiedSince: Date(timeIntervalSince1970: 0)
      ) { result(nil) }
    }
    let exportChannel = FlutterMethodChannel(name: "oho/export_files",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    exportChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "save", let paths = call.arguments as? [String] else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self else {
        result(FlutterError(code: "export", message: "应用已关闭", details: nil))
        return
      }
      self.exportFiles(paths, result: result)
    }
    let channel = FlutterMethodChannel(
      name: "oho/import_directory",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "pick": self.pickDirectory(result)
      case "release":
        self.releaseDirectory()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }
}
