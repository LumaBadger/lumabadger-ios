#if canImport(UIKit)
import SwiftUI

struct PlaybackScrubber: View {
    @Binding var value: Double
    let duration: Double
    let seekableRange: ClosedRange<Double>
    let bufferedRange: ClosedRange<Double>?
    let onEditingChanged: (Bool) -> Void

    @State private var isDragging = false

    private var displayRange: ClosedRange<Double> {
        let total = duration.isFinite && duration > 0 ? duration : 0
        return 0...max(total, max(seekableRange.upperBound, 1))
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let display = displayRange
            let availableStart = fraction(of: seekableRange.lowerBound, in: display)
            let availableEnd = fraction(of: seekableRange.upperBound, in: display)
            let played = fraction(of: value, in: display)
            let buffered = bufferedFractions(in: display)
            let knobSize: CGFloat = 22

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.14))
                    .frame(width: width, height: 5)

                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(
                        width: width * max(availableEnd - availableStart, 0),
                        height: 5
                    )
                    .offset(x: width * availableStart)

                if let buffered {
                    Capsule()
                        .fill(.white.opacity(0.5))
                        .frame(
                            width: width * max(buffered.end - buffered.start, 0),
                            height: 5
                        )
                        .offset(x: width * buffered.start)
                }

                Capsule()
                    .fill(.white)
                    .frame(width: width * played, height: 5)

                Circle()
                    .fill(.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .offset(x: min(max(width * played - knobSize / 2, 0), width - knobSize))
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        setValue(at: gesture.location.x, width: width)
                    }
                    .onEnded { gesture in
                        setValue(at: gesture.location.x, width: width)
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            let step = max((seekableRange.upperBound - seekableRange.lowerBound) / 20, 1)
            let target: Double
            switch direction {
            case .increment:
                target = value + step
            case .decrement:
                target = value - step
            @unknown default:
                return
            }
            onEditingChanged(true)
            value = min(max(target, seekableRange.lowerBound), seekableRange.upperBound)
            onEditingChanged(false)
        }
    }

    private func setValue(at x: CGFloat, width: CGFloat) {
        let display = displayRange
        let span = display.upperBound - display.lowerBound
        guard span > 0 else { return }
        let position = min(max(x, 0), width) / width
        let raw = display.lowerBound + Double(position) * span
        value = min(max(raw, seekableRange.lowerBound), seekableRange.upperBound)
    }

    private func fraction(of time: Double, in range: ClosedRange<Double>) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0, time.isFinite else { return 0 }
        let clamped = min(max(time, range.lowerBound), range.upperBound)
        return CGFloat((clamped - range.lowerBound) / span)
    }

    private func bufferedFractions(
        in display: ClosedRange<Double>
    ) -> (start: CGFloat, end: CGFloat)? {
        guard let bufferedRange else { return nil }
        let lower = max(bufferedRange.lowerBound, seekableRange.lowerBound)
        let upper = min(bufferedRange.upperBound, min(seekableRange.upperBound, display.upperBound))
        guard upper > lower else { return nil }
        return (
            start: fraction(of: lower, in: display),
            end: fraction(of: upper, in: display)
        )
    }

    private var accessibilityValue: String {
        let position = MediaFormatting.duration(value)
        guard duration.isFinite, duration > 0 else { return position }
        if isSeekingLimited {
            let available = MediaFormatting.duration(seekableRange.upperBound)
            return "\(position) of \(MediaFormatting.duration(duration)), available through \(available)"
        }
        return "\(position) of \(MediaFormatting.duration(duration))"
    }

    private var isSeekingLimited: Bool {
        duration.isFinite && duration > 0 && seekableRange.upperBound + 0.5 < duration
    }
}
#endif
