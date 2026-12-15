import SwiftUI

/// Keeps the preview animation in sync with the visibility of its page.
struct SettingsPreview<Content: View>: View {
    let height: CGFloat
    let isActive: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        content
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background { SettingsPreviewBackdrop(animates: isActive) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 0.7))
            .padding(.vertical, 6)
    }
}
