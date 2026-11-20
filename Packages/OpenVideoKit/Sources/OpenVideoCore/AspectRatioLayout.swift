import CoreGraphics

/// Geometry helpers that keep arbitrary aspect ratios letterboxed or
/// pillarboxed inside any available viewport.
public enum AspectRatioLayout {
    /// The largest size with `aspectRatio` that fits inside `bounds`.
    public static func fittedSize(aspectRatio: Double, in bounds: CGSize) -> CGSize {
        guard aspectRatio.isFinite, aspectRatio > 0,
              bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let boundsRatio = Double(bounds.width / bounds.height)
        if boundsRatio > aspectRatio {
            return CGSize(width: Double(bounds.height) * aspectRatio, height: Double(bounds.height))
        } else {
            return CGSize(width: Double(bounds.width), height: Double(bounds.width) / aspectRatio)
        }
    }

    /// The sub-rect of `bounds` that a `.resizeAspect` video occupies.
    public static func videoRect(aspectRatio: Double, in bounds: CGSize) -> CGRect {
        let fitted = fittedSize(aspectRatio: aspectRatio, in: bounds)
        return CGRect(
            x: (bounds.width - fitted.width) / 2,
            y: (bounds.height - fitted.height) / 2,
            width: fitted.width,
            height: fitted.height
        )
    }
}
