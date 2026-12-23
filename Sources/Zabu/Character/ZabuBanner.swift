import SwiftUI
import ZabuCore

/// The background behind Zabu in windows.
struct ZabuTint: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View { Color.zabuLine.opacity(colorScheme == .dark ? 0.4 : 0.1) }
}

/// Zabu saying something. Put a `ZabuTint` behind it.
struct ZabuBanner<Content: View>: View {
    private let pose: Pose
    private let headHeight: CGFloat
    private let content: Content

    init(_ pose: Pose, headHeight: CGFloat = 64, @ViewBuilder content: () -> Content) {
        self.pose = pose
        self.headHeight = headHeight
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 14) {
            ZabuHead(pose).frame(height: headHeight)
            VStack(alignment: .leading, spacing: 4) { content }
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
