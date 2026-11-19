import SwiftUI

/// Brand-coloured full-width button style.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .font(.app(16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(Theme.brandBlue.opacity(configuration.isPressed ? 0.8 : 1))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
