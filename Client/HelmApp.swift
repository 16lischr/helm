import SwiftUI
import UIKit

final class ClientAppDelegate: NSObject, UIApplicationDelegate {
    /// Used by the `-landscape` screenshot helper so an iPad can request a
    /// landscape geometry update even while multitasking is enabled.
    static var landscapeOnlyForScreenshots = false

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.landscapeOnlyForScreenshots ? .landscape : .all
    }
}

@main
struct HelmApp: App {
    @UIApplicationDelegateAdaptor(ClientAppDelegate.self) private var appDelegate
    @StateObject private var model = ClientModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(model)
        }
    }
}
