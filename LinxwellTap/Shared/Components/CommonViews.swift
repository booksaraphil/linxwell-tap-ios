import SwiftUI
import Kingfisher

// MARK: - Filter chips

/// Horizontally-scrolling filter chips — mirrors `FilterChipRow`.
struct FilterChipRow<Key: Hashable>: View {
    let chips: [(key: Key, label: String)]
    @Binding var selection: Key

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.key) { chip in
                    let isSelected = chip.key == selection
                    Button {
                        selection = chip.key
                    } label: {
                        Text(chip.label)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 36)
                            .background(isSelected ? Theme.brandBlue : Color(uiColor: .tertiarySystemFill), in: Capsule())
                            .foregroundStyle(isSelected ? .white : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Status pill

enum StatusVariant {
    case active, inactive, pending, success, warning, error, info, neutral

    var color: Color {
        switch self {
        case .active, .success: .green
        case .pending, .warning: .orange
        case .error: .red
        case .info: Theme.brandBlue
        case .inactive, .neutral: .secondary
        }
    }
}

/// Status indicator with a colour dot + label — mirrors `StatusBadge`.
struct StatusPill: View {
    let label: String
    var variant: StatusVariant = .neutral

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(variant.color).frame(width: 6, height: 6)
            Text(label).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .foregroundStyle(variant.color)
        .background(variant.color.opacity(0.15), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(label)")
    }
}

// MARK: - Sentiment

/// Sentiment badge — mirrors `SentimentBadge`.
struct SentimentBadge: View {
    let sentiment: String

    var body: some View {
        Text(label)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var label: String {
        switch sentiment {
        case "great": "Great"
        case "good": "Good"
        case "okay": "Okay"
        case "not_great": "Not great"
        case "positive": "Positive"
        case "neutral": "Neutral"
        case "negative": "Negative"
        default: "Unknown"
        }
    }

    private var color: Color {
        switch sentiment {
        case "great", "positive": .green
        case "good": Theme.brandBlue
        case "okay": .orange
        case "not_great", "negative": .red
        default: .secondary
        }
    }
}

/// Five-star rating display.
struct StarRatingView: View {
    let rating: Int
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: star <= rating ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(star <= rating ? Color.yellow : Color.secondary.opacity(0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rating) out of 5 stars")
    }
}

// MARK: - Loading / error states

/// Full-screen error state with retry — used when an initial load fails.
struct ErrorStateView: View {
    var message: String?
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(t("mobile.common.error"), systemImage: "exclamationmark.triangle")
        } description: {
            if let message { Text(message) }
        } actions: {
            Button(t("mobile.common.retry")) {
                Task { await retry() }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.brandBlue)
        }
    }
}

extension View {
    /// Shows a spinner while loading with no content, or an error state with retry.
    func loadState(isLoading: Bool, hasContent: Bool, error: String?, retry: @escaping () async -> Void) -> some View {
        overlay {
            if !hasContent {
                if isLoading {
                    ProgressView().controlSize(.large)
                } else if let error {
                    ErrorStateView(message: error, retry: retry)
                        .background(Color(uiColor: .systemGroupedBackground))
                }
            }
        }
    }

    /// Presents an alert whenever `message` is non-nil.
    func errorAlert(_ message: Binding<String?>, title: String = t("mobile.common.errorTitle")) -> some View {
        alert(title, isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button(t("mobile.common.close"), role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

// MARK: - Images

/// Remote image via Kingfisher with a placeholder.
struct RemoteImage: View {
    let url: String?
    var contentMode: SwiftUI.ContentMode = .fill
    /// Shows the plain picture symbol instead of loading forever.
    @State private var failedURL: String?

    var body: some View {
        if let url, url != failedURL, let parsed = URL(string: url) {
            KFImage(parsed)
                .onFailure { error in if !error.isTaskCancelled { failedURL = url } }
                .placeholder { Color(uiColor: .tertiarySystemFill).overlay(ProgressView()) }
                .fade(duration: 0.2)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else {
            Color(uiColor: .tertiarySystemFill)
                .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
        }
    }
}

/// Initials avatar.
struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 40
    var color: Color = Theme.brandBlue

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: Circle())
            .accessibilityHidden(true)
    }

    private var initials: String {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "@" || $0 == "." }).prefix(2)
        let letters = parts.compactMap { $0.first.map(String.init) }.joined().uppercased()
        return letters.isEmpty ? "?" : letters
    }
}

// MARK: - Icon tile

/// Rounded square icon tile used in list rows and cards.
struct IconTile: View {
    let systemImage: String
    var color: Color = Theme.brandBlue
    var size: CGFloat = 32
    var filled = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(filled ? .white : color)
            .frame(width: size, height: size)
            .background(filled ? color : color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.25))
            .accessibilityHidden(true)
    }
}

// MARK: - Metric card

/// Compact statistic card — mirrors `LoyaltyStatCard` / dashboard cards.
struct MetricCard: View {
    let title: String
    let value: String
    let systemImage: String
    var color: Color = Theme.brandBlue
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let caption {
                    Text(caption.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: systemImage)
                    .foregroundStyle(color)
            }
            Text(value)
                .font(.title.weight(.bold))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Colour swatches

/// Swatch picker with custom hex entry — mirrors `ColourSwatchPicker`.
struct ColourSwatchPicker: View {
    @Binding var hex: String
    var swatches: [String] = ColourSwatchPicker.defaultSwatches
    var label: String?

    @State private var customHex = ""

    static let defaultSwatches = [
        "#3098E8", "#2C50CA", "#7C3AED", "#DB2777",
        "#DC2626", "#EA580C", "#D97706", "#16A34A",
        "#0D9488", "#0891B2", "#1E3A5F", "#1a1a2e",
        "#374151", "#000000",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let label {
                Text(label.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(swatches, id: \.self) { swatch in
                        let selected = swatch.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            hex = swatch
                        } label: {
                            Circle()
                                .fill(Color(hexString: swatch) ?? .clear)
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if selected {
                                        Circle().strokeBorder(.white, lineWidth: 3)
                                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                    }
                                }
                                .shadow(color: selected ? (Color(hexString: swatch) ?? .clear).opacity(0.5) : .clear, radius: 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Select colour \(swatch)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
            HStack(spacing: 8) {
                TextField("#3098E8", text: $customHex)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(applyCustom)
                    .onChange(of: customHex) { _, newValue in
                        if newValue.count > 7 { customHex = String(newValue.prefix(7)) }
                    }
                if let color = Color(hexString: hex) {
                    Circle().fill(color).frame(width: 30, height: 30)
                        .overlay(Circle().strokeBorder(.separator))
                }
                ColorPicker("", selection: Binding(
                    get: { Color(hexString: hex) ?? .blue },
                    set: { hex = $0.hexString }
                ), supportsOpacity: false)
                .labelsHidden()
            }
        }
        .onAppear {
            if !swatches.contains(where: { $0.caseInsensitiveCompare(hex) == .orderedSame }) {
                customHex = hex
            }
        }
    }

    private func applyCustom() {
        let value = customHex.trimmed
        if value.range(of: "^#?[0-9a-fA-F]{6}$", options: .regularExpression) != nil {
            hex = value.hasPrefix("#") ? value : "#\(value)"
        }
    }
}

// MARK: - Section header helper

/// Small uppercase caption used above grouped content outside of `List`.
struct SectionCaption: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Inline error banner used inside forms.
struct InlineErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.footnote)
            .foregroundStyle(.red)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityAddTraits(.isStaticText)
    }
}
