import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private static let privacyKey = "oho.appPrivacyEnabled"
  private var privacyCover: UIVisualEffectView?

  static var privacyEnabled: Bool {
    UserDefaults.standard.bool(forKey: privacyKey)
  }

  static func setPrivacyEnabled(_ enabled: Bool) {
    UserDefaults.standard.set(enabled, forKey: privacyKey)
    for scene in UIApplication.shared.connectedScenes {
      guard let delegate = scene.delegate as? SceneDelegate else { continue }
      if !enabled {
        delegate.removePrivacyCover()
      } else if scene.activationState != .foregroundActive {
        delegate.showPrivacyCover()
      }
    }
  }

  static func revealActiveScenes() {
    for scene in UIApplication.shared.connectedScenes where scene.activationState == .foregroundActive {
      (scene.delegate as? SceneDelegate)?.removePrivacyCover()
    }
  }

  private func showPrivacyCover() {
    guard Self.privacyEnabled, privacyCover == nil, let window = window else { return }
    let cover = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    cover.frame = window.bounds
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    cover.accessibilityViewIsModal = true
    window.addSubview(cover)
    privacyCover = cover
  }

  private func removePrivacyCover() {
    privacyCover?.removeFromSuperview()
    privacyCover = nil
  }

  override func sceneWillResignActive(_ scene: UIScene) {
    // UIKit takes its task-switcher snapshot independently of Flutter frames.
    showPrivacyCover()
    super.sceneWillResignActive(scene)
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    showPrivacyCover()
    super.sceneDidEnterBackground(scene)
  }

  // Keep the cover on activation until Dart paints the locked (or safe) frame
  // and invokes reveal. Removing it here could expose the previous reader frame.
  override func sceneDidDisconnect(_ scene: UIScene) {
    removePrivacyCover()
    super.sceneDidDisconnect(scene)
  }
}
