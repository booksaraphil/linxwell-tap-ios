import SwiftUI

/// The business and location in use, in the centre of every tab's navigation bar. Opens a menu
/// to switch. Picking a business really means picking one of its locations.
struct BusinessSwitcher: View {
    @Environment(LocationStore.self) private var store
    @Environment(PageLiveStore.self) private var pageLive
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    private var businessName: String { store.currentGroup?.name ?? t("tapMobile.locations.defaultBusiness") }
    /// Only worth showing when there is another one it could be.
    private var locationName: String? { store.locations.count > 1 ? store.current?.name : nil }
    private var liveBadge: String? { pageLive.page?.live == true ? PageLiveSection.badge : nil }

    var body: some View {
        let groups = store.groups
        Menu {
            if store.locations.count > 1 {
                ForEach(groups) { group in
                    if groups.count > 1, group.locations.count == 1, let location = group.locations.first {
                        row(location, title: group.name, subtitle: group.locationCount)
                    } else if !group.locations.isEmpty {
                        Section("\(group.name) · \(group.locationCount)") {
                            ForEach(group.locations) { row($0, title: $0.name) }
                        }
                    }
                }
            }
            if store.locations.count > 1 {
                Section { actions(hasList: groups.count > 1) }
            } else {
                Section(businessName) { actions(hasList: groups.count > 1) }
            }
        } label: {
            label
        }
        .accessibilityLabel(t("tapMobile.businessSwitcher.accessibility", default: "Switch business or location"))
        .accessibilityValue([businessName, locationName, liveBadge].compactMap(\.self).joined(separator: ", "))
    }

    @ViewBuilder
    private func actions(hasList: Bool) -> some View {
        Button { router.addLocation = AddLocationRequest() } label: {
            Label(t("tapMobile.locationSwitcher.addLocation"), systemImage: "plus")
        }
        if hasList {
            Button { router.openMyBusiness() } label: {
                Label(t("tapMobile.locationSwitcher.myBusinesses"), systemImage: "building.2")
            }
        }
    }

    private var label: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(businessName).font(.headline)
                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(Color.secondary)
            }
            HStack(spacing: 6) {
                if let locationName { Text(locationName).foregroundStyle(Color.secondary) }
                if let liveBadge {
                    HStack(spacing: 3) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text(liveBadge).fontWeight(.medium)
                    }
                    .foregroundStyle(Color.green)
                    .fixedSize()
                }
            }
            .font(.caption)
        }
        .lineLimit(1)
        // Named colours: in a menu's label, `.primary` and `.secondary` are shades of the tint.
        .foregroundStyle(Color.primary)
    }

    /// A toggle in a menu shows a tick when it is on.
    private func row(_ location: TapLocation, title: String, subtitle: String? = nil) -> some View {
        Toggle(isOn: Binding(
            get: { location.id == session.currentLocationId },
            set: { _ in router.switchLocation(to: location.id, session: session) }
        )) {
            Text(title)
            if let subtitle { Text(subtitle) }
        }
    }
}

extension View {
    /// Puts the business switcher where a tab's title would be.
    func businessSwitcher() -> some View {
        navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { BusinessSwitcher() } }
    }

    /// Asks before switching location while this screen has edits that would be lost.
    func tracksUnsavedEdits(_ hasUnsavedEdits: Bool) -> some View {
        modifier(UnsavedEditsTracker(hasUnsavedEdits: hasUnsavedEdits))
    }
}

/// Lives as long as the screen that owns it, including while another tab is showing.
final class UnsavedEdits {
    var exist = false
}

private struct UnsavedEditsTracker: ViewModifier {
    let hasUnsavedEdits: Bool
    @Environment(AppRouter.self) private var router: AppRouter?
    @State private var edits = UnsavedEdits()

    func body(content: Content) -> some View {
        content.onChange(of: hasUnsavedEdits, initial: true) { _, exist in
            edits.exist = exist
            router?.track(edits)
        }
    }
}
