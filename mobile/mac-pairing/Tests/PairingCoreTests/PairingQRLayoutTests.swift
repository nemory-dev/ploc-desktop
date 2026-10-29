import Testing
@testable import PairingCore

struct PairingQRLayoutTests {
    @Test func densePairingCodeKeepsWholeScreenPixelsForEveryModule() {
        // The real 123-module QR failed ZXing at the old 680-pixel display size.
        for scale in [1.0, 2.0] {
            let side = PairingQRLayout.side(moduleCount: 123, displayScale: scale)
            let modulePixels = side * scale / 123
            #expect(modulePixels >= 2)
            #expect(modulePixels == modulePixels.rounded())
        }
    }

    @Test func largestCodeRetainsAtLeastTwoPixelsPerModuleOnOneXDisplay() {
        let side = PairingQRLayout.side(moduleCount: 187, displayScale: 1)
        #expect(side >= 374)
        #expect(side <= 440) // Fits 520pt including 48pt outer and 32pt QR padding.
    }
}
