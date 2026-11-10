import Flutter
import UIKit
import UniformTypeIdentifiers
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var directoryResult: FlutterResult?
  private var exportResult: FlutterResult?
  private var exportURL: URL?
  private var exportScoped = false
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

  private func pickExportDirectory(_ result: @escaping FlutterResult) {
    guard directoryResult == nil && exportResult == nil && exportURL == nil else {
      result(FlutterError(code: "busy", message: "文件选择器已打开", details: nil))
      return
    }
    var presenter = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
      .first { $0.isKeyWindow }?.rootViewController
    while let presented = presenter?.presentedViewController { presenter = presented }
    guard let presenter = presenter else {
      result(FlutterError(code: "export", message: "无法导出文件", details: nil))
      return
    }
    exportResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
    picker.allowsMultipleSelection = false
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if let result = exportResult {
      exportResult = nil
      guard let url = urls.first else { result(nil); return }
      exportScoped = url.startAccessingSecurityScopedResource()
      exportURL = url
      result(url.path)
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
      result(nil)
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
    let privacyChannel = FlutterMethodChannel(
      name: "oho/app_privacy",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    privacyChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "isEnabled":
        result(SceneDelegate.privacyEnabled)
      case "setEnabled":
        guard let enabled = call.arguments as? Bool else {
          result(FlutterError(code: "privacy", message: "Invalid privacy setting", details: nil))
          return
        }
        SceneDelegate.setPrivacyEnabled(enabled)
        result(nil)
      case "reveal":
        SceneDelegate.revealActiveScenes()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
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
      guard let self = self else {
        result(FlutterError(code: "export", message: "应用已关闭", details: nil))
        return
      }
      switch call.method {
      case "pick": self.pickExportDirectory(result)
      case "save":
        guard let arguments = call.arguments as? [String: String],
              let path = arguments["path"],
              let directory = self.exportURL,
              arguments["directory"] == directory.path else {
          result(FlutterError(code: "export", message: "无效的导出目录或文件", details: nil))
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          do {
            let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
              .resolvingSymlinksInPath().path + "/"
            guard source.path.hasPrefix(cache) else {
              throw NSError(domain: "oho.export", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "无效的导出文件"])
            }
            let target = directory.appendingPathComponent(source.lastPathComponent)
            guard !FileManager.default.fileExists(atPath: target.path) else {
              throw NSError(domain: "oho.export", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "目标文件已存在，不会覆盖"])
            }
            do {
              try FileManager.default.copyItem(at: source, to: target)
            } catch {
              try? FileManager.default.removeItem(at: target)
              throw error
            }
            DispatchQueue.main.async { result(nil) }
          } catch {
            DispatchQueue.main.async {
              result(FlutterError(code: "export", message: error.localizedDescription, details: nil))
            }
          }
        }
      case "release":
        if let path = call.arguments as? String, self.exportURL?.path == path {
          if self.exportScoped { self.exportURL?.stopAccessingSecurityScopedResource() }
          self.exportURL = nil
          self.exportScoped = false
        }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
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
