import SwiftUI
import UIKit

// The look shared by the Now Playing screens: a backdrop tinted by the album cover, a slim
// draggable bar for position and volume, and buttons that give a little when pressed. This
// file is the same in FWPlayer and FWPlayerRemote.

/// Picks the colour that stands for an album cover.
enum ArtworkTheme {
    /// Used until a cover has been seen.
    static let fallback = Color(red: 0.36, green: 0.42, blue: 0.62)

    /// The cover's average colour, lifted so it doesn't turn to mud behind white text.
    /// Averages a small copy off the main thread.
    static func color(of image: UIImage) async -> Color? {
        guard let cg = image.cgImage else { return nil }
        return await Task.detached(priority: .utility) { average(of: cg) }.value
    }

    private static func average(of image: CGImage) -> Color? {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var red = 0, green = 0, blue = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            red += Int(pixels[i]); green += Int(pixels[i + 1]); blue += Int(pixels[i + 2])
        }
        let scale = CGFloat(side * side * 255)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: CGFloat(red) / scale, green: CGFloat(green) / scale, blue: CGFloat(blue) / scale, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // A black-and-white cover stays grey: its hue means nothing.
        if saturation < 0.08 {
            return Color(hue: Double(hue), saturation: Double(saturation), brightness: 0.55)
        }
        return Color(hue: Double(hue), saturation: Double(max(saturation, 0.5)), brightness: Double(max(brightness, 0.7)))
    }
}

/// The dark, cover-tinted background of the Now Playing screens.
struct PlayerBackdrop: View {
    let color: Color

    var body: some View {
        LinearGradient(colors: [color.opacity(0.55), color.opacity(0.14), .black],
                       startPoint: .top, endPoint: .bottom)
            .background(Color.black)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.6), value: color)
    }
}

/// A square album cover that grows while playing and settles back when paused.
struct PlayerCover: View {
    let image: UIImage?
    let size: CGFloat
    let isPlaying: Bool
    var isLoading = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.22, weight: .thin))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.08))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        .opacity(isLoading ? 0.6 : 1)
        .scaleEffect(isPlaying || isLoading ? 1 : 0.86)
        .shadow(color: .black.opacity(isPlaying ? 0.45 : 0.15), radius: isPlaying ? 22 : 8, y: 12)
        .animation(.spring(response: 0.42, dampingFraction: 0.72), value: isPlaying)
        .animation(.easeInOut(duration: 0.2), value: isLoading)
        .accessibilityHidden(true)
    }
}

/// A knobless bar that thickens while touched. `fraction` is 0…1; while the finger is down the
/// bar follows it, `onDrag` reports each step and `onRelease` the place it was let go.
struct SlimBar: View {
    let fraction: Double
    let label: LocalizedStringKey
    var isEnabled = true
    var onDrag: (Double) -> Void = { _ in }
    let onRelease: (Double) -> Void

    @State private var dragged: Double?

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let height: CGFloat = dragged == nil ? 6 : 10
            let shown = Self.clamp(dragged ?? fraction)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22)).frame(height: height)
                Capsule().fill(Color.white)
                    .frame(width: shown > 0 ? max(height, CGFloat(shown) * width) : 0, height: height)
            }
            .frame(width: width, height: geo.size.height)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: dragged == nil)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let new = Self.clamp(Double(value.location.x / width))
                        dragged = new
                        onDrag(new)
                    }
                    .onEnded { value in
                        dragged = nil
                        onRelease(Self.clamp(Double(value.location.x / width)))
                    },
                including: isEnabled ? .all : .none
            )
        }
        .frame(height: 26)
        .accessibilityElement()
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: "\(Int((Self.clamp(fraction) * 100).rounded()))%"))
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment: onRelease(Self.clamp(fraction + 0.05))
            case .decrement: onRelease(Self.clamp(fraction - 0.05))
            @unknown default: break
            }
        }
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

/// Shrinks and dims a little while pressed.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// An icon over a short caption, for the row of actions at the bottom of the player.
struct PlayerActionLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    var isOn = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.system(size: 20))
                .frame(width: 32, height: 26)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(isOn ? Color.white : Color.white.opacity(0.7))
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background {
            if isOn {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.16))
            }
        }
        .contentShape(Rectangle())
    }
}

/// A round translucent backing for the small buttons beside the title.
struct PlayerRoundIcon: View {
    let systemImage: String
    var color: Color = .white

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 32, height: 32)
            .background(Circle().fill(Color.white.opacity(0.18)))
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
    }
}
