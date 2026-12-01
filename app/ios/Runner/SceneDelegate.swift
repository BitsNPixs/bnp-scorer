import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // Opened from a team invite link: keep it until the app asks.
    for context in connectionOptions.urlContexts { BnpBridge.shared.launched(with: context.url) }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    // Ours go to the app; the rest (Google sign-in) to Flutter's plugins.
    let others = URLContexts.filter { !BnpBridge.shared.receive($0.url) }
    if !others.isEmpty { super.scene(scene, openURLContexts: others) }
  }
}
