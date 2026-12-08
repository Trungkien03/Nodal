import Features
import SwiftUI

@main
struct NodalMacApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 800, minHeight: 500)
        }
        .commands {
            SidebarCommands()
        }

        Settings {
            Text("Cài đặt")
                .padding()
        }
    }
}
