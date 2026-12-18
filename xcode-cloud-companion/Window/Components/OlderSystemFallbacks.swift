import AppKit
import SwiftUI

extension Color {
    /// `Color.mix` exists from macOS 15; before it, the same blend in sRGB.
    nonisolated func mixed(with other: Color, by fraction: Double) -> Color {
        if #available(macOS 15, *) { return mix(with: other, by: fraction) }
        guard let from = NSColor(self).usingColorSpace(.sRGB),
              let to = NSColor(other).usingColorSpace(.sRGB),
              let blended = from.blended(withFraction: fraction, of: to)
        else { return self }
        return Color(nsColor: blended)
    }
}

extension View {
    /// The rotating symbol of a running action; before macOS 15 the symbol stays still.
    @ViewBuilder
    func rotatingWhile(_ isActive: Bool) -> some View {
        if #available(macOS 15, *) {
            symbolEffect(.rotate, options: .repeat(.periodic(delay: 0)), isActive: isActive)
        } else {
            self
        }
    }
}

extension NSMenuItem {
    /// The subtitle line exists from macOS 14.4; before it, the text goes to the tooltip.
    func setSubtitle(_ text: String) {
        if #available(macOS 14.4, *) {
            subtitle = text
        } else {
            toolTip = text
        }
    }
}
