import SwiftUI
import PlocMobileUI

/// Copy into an unsigned local iOS app target and add this package's PlocMobileUI product.
/// The package itself is a UI library, not an installed or signed app.
@main
struct PlocSyntheticApp: App {
    var body: some Scene {
        WindowGroup { PlocSyntheticWorkspace() }
    }
}

#if DEBUG
#Preview("합성 작업 · 실제 기기 연결 없음") {
    PlocSyntheticWorkspace()
}
#endif
