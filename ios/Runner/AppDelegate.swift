import Flutter
import UIKit
import UniformTypeIdentifiers
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var directoryResult: FlutterResult?
  private var directoryURL: URL?
  private var directoryScoped = false

  private func releaseDirectory() {
    if directoryScoped { directoryURL?.stopAccessingSecurityScopedResource() }
    directoryURL = nil
    directoryScoped = false
  }

  private func pickDirectory(_ result: @escaping FlutterResult) {
    guard directoryResult == nil else {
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

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let result = directoryResult
    directoryResult = nil
    guard let url = urls.first else { result?(nil); return }
    directoryScoped = url.startAccessingSecurityScopedResource()
    directoryURL = url
    result?(["path": url.path, "name": url.lastPathComponent, "directory": true])
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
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
