import SwiftUI

/// Reusable form text field matching the app's design language.
struct FormField: View {
    let label: String
    @Binding var text: String
    var contentType: UITextContentType?
    var keyboardType: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.app(14, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            TextField(label, text: $text)
                .textContentType(contentType)
                .keyboardType(keyboardType)
                .autocorrectionDisabled()
                .padding(12)
                .background(Theme.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}
