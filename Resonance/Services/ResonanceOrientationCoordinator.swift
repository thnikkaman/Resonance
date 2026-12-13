import UIKit

@MainActor
final class ResonanceOrientationCoordinator {
  static let shared = ResonanceOrientationCoordinator()

  private var defaultOrientations: UIInterfaceOrientationMask {
    UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
  }

  private(set) var supportedOrientations: UIInterfaceOrientationMask =
    UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait

  func setFullscreenEnabled(_ enabled: Bool) {
    supportedOrientations = enabled ? [.landscapeLeft, .landscapeRight] : defaultOrientations

    ResonanceDiagnostics.shared.recordDeferredAlways(
      "projectm.orientation.request",
      details: [
        "fullscreen": String(enabled),
        "mask": enabled ? "landscape" : (defaultOrientations == .all ? "all" : "portrait")
      ]
    )

    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      windowScene.windows.first(where: \.isKeyWindow)?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
      if #available(iOS 16.0, *) {
        let preferences: UIWindowScene.GeometryPreferences = enabled
          ? .iOS(interfaceOrientations: .landscape)
          : .iOS(interfaceOrientations: defaultOrientations)
        windowScene.requestGeometryUpdate(preferences)
      }
    }
  }
}
