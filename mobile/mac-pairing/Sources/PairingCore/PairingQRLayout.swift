import Foundation

public enum PairingQRLayout {
    /// A fixed point size can split dense QR modules across uneven screen pixels.
    public static func side(moduleCount: Int, displayScale: Double) -> Double {
        precondition(moduleCount > 0 && displayScale.isFinite && displayScale > 0)
        let pixelsPerModule = max(2, floor(340 * displayScale / Double(moduleCount)))
        return Double(moduleCount) * pixelsPerModule / displayScale
    }
}
