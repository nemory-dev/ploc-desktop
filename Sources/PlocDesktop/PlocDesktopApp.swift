import SwiftUI

@main
struct PlocDesktopApp: App {
    var body: some Scene {
        Window("Ploc · 기록 검토", id: "review") { ReviewView() }
            .defaultSize(width: 1180, height: 780)
    }
}
