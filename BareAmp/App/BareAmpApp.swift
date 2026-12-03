import SwiftUI

@main
struct BareAmpApp: App {
    var body: some Scene {
        WindowGroup {
            VStack {
                Text("BareAmp")
                    .accessibilityIdentifier("app-title")

                if TwinModel.url() == nil {
                    Text("Twin Clean model unavailable")
                }
            }
        }
    }
}
