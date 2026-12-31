import SwiftUI

@main
struct TVRemoteApp: App {
    init() {
        Diag.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
