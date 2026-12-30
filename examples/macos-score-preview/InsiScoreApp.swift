import InsiNativeScore
import SwiftUI

@main
@MainActor
struct InsiScoreApp: App {
    var body: some Scene {
        WindowGroup("InsiLang") {
            InsiScorePanel { input in
                insi_score_v0(input)
            }
        }
        .defaultSize(width: 500, height: 360)
        .windowResizability(.contentMinSize)
    }
}
