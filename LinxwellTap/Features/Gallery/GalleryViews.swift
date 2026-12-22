import SwiftUI
import Kingfisher

/// Services tab row that opens the gallery. Shown only when there is a gallery to manage.
struct GalleryRow: View {
    var body: some View {
        NavigationLink(value: ServicesRoute.gallery) {
            HStack(spacing: 12) {
                IconTile(systemImage: "photo.on.rectangle.angled")
                VStack(alignment: .leading, spacing: 2) {
                    Text(GalleryText.title).font(.headline)
                    Text(GalleryText.subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Photo gallery, business side: choose a location when there are several, then its photos.
struct GalleryView: View {
    @Environment(GalleryStore.self) private var store

    var body: some View {
        if store.place != nil {
            GalleryPhotosView()
        } else {
            List(store.places) { place in
                Button { store.choose(place) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.title).font(.headline).foregroundStyle(Color.primary)
                        if let subtitle = place.subtitle {
                            Text(subtitle).font(.subheadline).foregroundStyle(Color.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
            }
            .navigationTitle(GalleryText.chooseLocation)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Photos

private struct GalleryPhotosView: View {
    @Environment(GalleryStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    private enum Sheet: Identifiable {
        case photo(GalleryPhoto), upload, settings

        var id: String {
            switch self {
            case .photo(let photo): photo.id
            case .upload: "upload"
            case .settings: "settings"
            }
        }
    }

    @State private var sheet: Sheet?
    @State private var pending: PendingGalleryAction?
    /// Unsafe photos the person chose to look at, until they leave the screen.
    @State private var revealed: Set<String> = []
    @State private var wasInBackground = false

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .background(Theme.backgroundPrimary)
        .navigationTitle(store.places.count > 1 ? store.place?.title ?? GalleryText.title : GalleryText.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: "\(store.place?.locationId ?? "")|\(store.tab.rawValue)") { await store.load() }
        .onChange(of: scenePhase) { _, phase in
            // Photo links last an hour, so coming back to the app gets new ones.
            if phase == .background { wasInBackground = true }
            if phase == .active, wasInBackground {
                wasInBackground = false
                Task { await store.load() }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .photo(let photo): GalleryPhotoDetailView(opened: photo, revealed: $revealed)
            case .upload: GalleryUploadView()
            case .settings: GallerySettingsView()
            }
        }
        .galleryActions(pending: $pending, isActive: sheet == nil)
        .overlay(alignment: .bottom) { GalleryNotice() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(GalleryText.title, selection: Binding(get: { store.tab }, set: { store.select($0) })) {
                ForEach(GalleryTab.allCases) { tab in
                    Text(store.page.map { "\(GalleryText.tab(tab)) (\($0.counts[tab]))" } ?? GalleryText.tab(tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            if let page = store.page, let minLive = page.minLive, page.counts[.live] < minLive {
                let live = page.counts[.live]
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(live), total: Double(minLive)) {
                        Text(GalleryText.liveProgress(live, of: minLive)).font(.subheadline.weight(.medium))
                    }
                    Text(GalleryText.liveHint(minLive)).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if store.page != nil, let error = store.loadError { InlineErrorBanner(message: error) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if store.places.count > 1 {
            ToolbarTitleMenu {
                Picker(GalleryText.location, selection: Binding(
                    get: { store.place },
                    set: { if let place = $0 { store.choose(place) } }
                )) {
                    ForEach(store.places) { place in
                        Text([place.title, place.subtitle].compactMap { $0 }.joined(separator: ", ")).tag(Optional(place))
                    }
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if store.page?.isOwner == true {
                Button { sheet = .settings } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel(GalleryText.settings)
            }
            Button { sheet = .upload } label: { Image(systemName: "plus") }
                .accessibilityLabel(GalleryText.upload)
                .disabled(store.page == nil)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let page = store.page, !page.photos.isEmpty {
            // Waiting photos are a list: each needs its reasons read, and swiping needs rows.
            if store.tab == .waiting { waitingList(page) } else { grid(page) }
        } else {
            ScrollView {
                emptyContent.containerRelativeFrame([.horizontal, .vertical])
            }
            .refreshable { await store.load() }
        }
    }

    @ViewBuilder
    private var emptyContent: some View {
        if store.isLoading {
            ProgressView().controlSize(.large)
        } else if store.page == nil {
            if let error = store.loadError { ErrorStateView(message: error) { await store.load() } }
        } else if store.loadError == nil {
            ContentUnavailableView {
                Label(GalleryText.tab(store.tab), systemImage: "photo.on.rectangle.angled")
            } description: {
                Text(GalleryText.empty(store.tab))
            } actions: {
                if store.tab == .live {
                    Button(GalleryText.upload) { sheet = .upload }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func waitingList(_ page: GalleryPage) -> some View {
        List {
            Section {
                ForEach(page.photos) { photo in
                    GalleryWaitingRow(photo: photo, isCovered: isCovered(photo), isBusy: store.busyPhotoId == photo.id) {
                        open(photo)
                    }
                    .swipeActions(edge: .leading) { swipeButton(.approve, photo) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipeButton(.reject, photo) }
                    .contextMenu { menu(photo) }
                }
            } footer: { limitNote(page) }
        }
        .refreshable { await store.load() }
    }

    private func grid(_ page: GalleryPage) -> some View {
        ScrollView {
            HStack(alignment: .top, spacing: 12) {
                let columns = GalleryRules.columns(page.photos, count: sizeClass == .regular ? 4 : 2)
                ForEach(columns.indices, id: \.self) { index in
                    LazyVStack(spacing: 12) {
                        ForEach(columns[index]) { photo in
                            GalleryCard(photo: photo, isCovered: isCovered(photo), isBusy: store.busyPhotoId == photo.id) {
                                open(photo)
                            }
                            .contextMenu { menu(photo) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            limitNote(page).padding(16)
        }
        .refreshable { await store.load() }
    }

    /// The server sends the first 200 photos of a tab.
    @ViewBuilder
    private func limitNote(_ page: GalleryPage) -> some View {
        if page.counts[store.tab] > page.photos.count {
            Text(GalleryText.onlyFirst(page.photos.count)).font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: Actions

    private func isCovered(_ photo: GalleryPhoto) -> Bool {
        photo.isUnsafe && !revealed.contains(photo.id)
    }

    private func open(_ photo: GalleryPhoto) {
        if isCovered(photo) { revealed.insert(photo.id) } else { sheet = .photo(photo) }
    }

    private func swipeButton(_ action: GalleryAction, _ photo: GalleryPhoto) -> some View {
        Button { start(action, photo) } label: { Label(GalleryText.action(action), systemImage: action.systemImage) }
            .tint(action == .approve ? .green : .orange)
            .disabled(store.busyPhotoId != nil)
    }

    private func menu(_ photo: GalleryPhoto) -> some View {
        ForEach(GalleryAction.allowed(for: photo)) { action in
            Button(role: action == .delete ? .destructive : nil) { start(action, photo) } label: {
                Label(GalleryText.action(action), systemImage: action.systemImage)
            }
        }
        .disabled(store.busyPhotoId != nil)
    }

    private func start(_ action: GalleryAction, _ photo: GalleryPhoto) {
        if action.needsConfirmation(for: photo) {
            pending = PendingGalleryAction(action: action, photo: photo)
        } else {
            Task { await store.perform(action, on: photo) }
        }
    }
}

// MARK: - Confirming and failing

struct PendingGalleryAction {
    let action: GalleryAction
    let photo: GalleryPhoto
}

private struct GalleryActionAlerts: ViewModifier {
    @Environment(GalleryStore.self) private var store
    @Binding var pending: PendingGalleryAction?
    /// Off while a sheet is on top: the sheet shows its own.
    let isActive: Bool
    var onDone: () -> Void

    func body(content: Content) -> some View {
        content
            .alert(
                pending.map { GalleryText.confirmTitle($0.action) } ?? "",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                presenting: pending
            ) { item in
                Button(GalleryText.action(item.action), role: item.action == .delete ? .destructive : nil) {
                    Task { if await store.perform(item.action, on: item.photo) { onDone() } }
                }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: { item in
                Text(GalleryText.confirmBody(item.action))
            }
            .errorAlert(Binding(
                get: { isActive ? store.actionError : nil },
                set: { if isActive { store.actionError = $0 } }
            ))
    }
}

extension View {
    /// Confirmation and error alerts for photo actions and settings.
    func galleryActions(
        pending: Binding<PendingGalleryAction?> = .constant(nil), isActive: Bool = true, onDone: @escaping () -> Void = {}
    ) -> some View {
        modifier(GalleryActionAlerts(pending: pending, isActive: isActive, onDone: onDone))
    }
}

/// "Photo is live", for a few seconds.
private struct GalleryNotice: View {
    @Environment(GalleryStore.self) private var store

    var body: some View {
        ZStack {
            if let notice = store.notice {
                Text(notice)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    .padding(16)
                    .onTapGesture { store.notice = nil }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: notice) {
                        AccessibilityNotification.Announcement(notice).post()
                        // Upload warnings add lines and need longer to read.
                        try? await Task.sleep(for: .seconds(notice.contains("\n") ? 7 : 3))
                        if !Task.isCancelled { store.notice = nil }
                    }
            }
        }
        .animation(.default, value: store.notice)
    }
}

// MARK: - Photo pieces

extension GalleryAction {
    var systemImage: String {
        switch self {
        case .approve: "checkmark"
        case .reject: "xmark"
        case .hide: "eye.slash"
        case .first: "arrow.up.to.line"
        case .delete: "trash"
        }
    }
}

/// A gallery photo. Kept in memory only: these are clients' photos and may be withdrawn.
/// Cached by photo, not by link, because each reload brings new links.
struct GalleryImage: View {
    let photo: GalleryPhoto
    var large = false
    var contentMode: SwiftUI.ContentMode = .fill

    var body: some View {
        if let link = large ? photo.url ?? photo.thumbUrl : photo.thumbUrl ?? photo.url, let url = URL(string: link) {
            KFImage(source: url.convertToSource(overrideCacheKey: "gallery-\(photo.id)-\(large ? "large" : "thumb")"))
                .placeholder { Color(uiColor: .tertiarySystemFill).overlay(ProgressView()) }
                .cacheMemoryOnly()
                .fade(duration: 0.2)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else {
            Color(uiColor: .tertiarySystemFill)
                .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
        }
    }
}

/// The photo in a fixed shape, blurred while covered.
private struct GalleryThumbnail: View {
    let photo: GalleryPhoto
    let aspectRatio: Double
    let isCovered: Bool
    let isBusy: Bool
    /// The words don't fit on a small thumbnail.
    var showsRevealText = true

    var body: some View {
        Color(uiColor: .tertiarySystemFill)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                GalleryImage(photo: photo)
                    .blur(radius: isCovered ? 30 : 0, opaque: isCovered)
                    .allowsHitTesting(false)
            }
            .overlay {
                if isCovered {
                    Group {
                        if showsRevealText {
                            Label(GalleryText.reveal, systemImage: "eye")
                        } else {
                            Image(systemName: "eye")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
                }
            }
            .overlay { if isBusy { Color.black.opacity(0.3).overlay(ProgressView().tint(.white)) } }
            .clipped()
    }
}

/// The automatic check's answer, coloured by how serious it is.
private struct GalleryCheckNote: View {
    let photo: GalleryPhoto

    var body: some View {
        if let text = GalleryText.check(photo) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: systemImage).foregroundStyle(color)
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
        }
    }

    private var systemImage: String {
        switch photo.check?.result {
        case nil: "hourglass"
        case "clear": "checkmark.circle"
        case "unsafe": "exclamationmark.octagon.fill"
        default: "exclamationmark.triangle"
        }
    }

    private var color: Color {
        switch photo.check?.result {
        case nil: .secondary
        case "clear": .green
        case "unsafe": .red
        default: .orange
        }
    }
}

private extension GalleryPhoto {
    var heading: String { itemName?.nilIfBlank ?? GalleryText.photo }
    var handle: String? { creditHandle?.nilIfBlank.map { "@\($0)" } }
    var day: String? { Formatting.date(from: createdAt).map(Formatting.dayMonth) }

    /// "From a client · 22 Dec · @name"
    var byline: String {
        [GalleryText.source(self), day, handle].compactMap { $0 }.joined(separator: " · ")
    }

    func accessibilityText(isCovered: Bool) -> String {
        [isCovered ? GalleryText.coveredPhoto : heading, byline, GalleryText.likes(likes ?? 0),
         autoApproved == true ? GalleryText.autoApproved : nil,
         GalleryText.social(socialAllowed ?? false), GalleryText.check(self)]
            .compactMap { $0 }.joined(separator: ". ")
    }
}

private struct GalleryLikes: View {
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart")
            Text("\(count)").monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct GalleryWaitingRow: View {
    let photo: GalleryPhoto
    let isCovered: Bool
    let isBusy: Bool
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                GalleryThumbnail(photo: photo, aspectRatio: GalleryRules.gridAspectRatio(photo),
                                 isCovered: isCovered, isBusy: isBusy, showsRevealText: false)
                    .frame(width: 104)
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    Text(photo.heading).font(.headline)
                    Text(photo.byline).font(.caption).foregroundStyle(.secondary)
                    GalleryCheckNote(photo: photo)
                    Text(GalleryText.social(photo.socialAllowed ?? false)).font(.caption).foregroundStyle(.secondary)
                    GalleryLikes(count: photo.likes ?? 0)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.accessibilityText(isCovered: isCovered))
        .accessibilityHint(isCovered ? GalleryText.reveal : GalleryText.openHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
    }
}

private struct GalleryCard: View {
    let photo: GalleryPhoto
    let isCovered: Bool
    let isBusy: Bool
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                GalleryThumbnail(photo: photo, aspectRatio: GalleryRules.gridAspectRatio(photo),
                                 isCovered: isCovered, isBusy: isBusy)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(photo.heading).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        GalleryLikes(count: photo.likes ?? 0)
                    }
                    Text(photo.byline).font(.caption).foregroundStyle(.secondary)
                    if photo.autoApproved == true {
                        Text(GalleryText.autoApproved).font(.caption).foregroundStyle(.secondary)
                    }
                    if photo.isUnsafe {
                        Label(GalleryText.flagged, systemImage: "exclamationmark.octagon.fill").font(.caption).foregroundStyle(.red)
                    }
                    if photo.socialAllowed == true {
                        Label(GalleryText.social(true), systemImage: "square.and.arrow.up").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(10)
            }
            .background(Theme.backgroundSecondary)
            .clipShape(.rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.accessibilityText(isCovered: isCovered))
        .accessibilityHint(isCovered ? GalleryText.reveal : GalleryText.openHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
    }
}

// MARK: - One photo

private struct GalleryPhotoDetailView: View {
    @Environment(GalleryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// The photo as it was when tapped; the list's current version is shown when it's there.
    let opened: GalleryPhoto
    @Binding var revealed: Set<String>
    @State private var pending: PendingGalleryAction?

    private var photo: GalleryPhoto { store.page?.photos.first { $0.id == opened.id } ?? opened }
    private var isCovered: Bool { photo.isUnsafe && !revealed.contains(photo.id) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GalleryImage(photo: photo, large: true, contentMode: .fit)
                        .aspectRatio(photo.aspectRatio, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .blur(radius: isCovered ? 40 : 0, opaque: isCovered)
                        .clipped()
                        .overlay {
                            if isCovered {
                                Button(GalleryText.reveal) { revealed.insert(photo.id) }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                        .accessibilityLabel(isCovered ? GalleryText.coveredPhoto : photo.heading)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(GalleryAction.allowed(for: photo)) { action in
                        Button(role: action == .delete ? .destructive : nil) { start(action) } label: {
                            Label(GalleryText.action(action), systemImage: action.systemImage)
                        }
                    }
                }
                .disabled(store.busyPhotoId != nil)
                Section(GalleryText.details) {
                    servicePicker
                    LabeledContent(GalleryText.addedOn, value: [GalleryText.source(photo), photo.day].compactMap { $0 }.joined(separator: " · "))
                    if let handle = photo.handle { LabeledContent(GalleryText.credit, value: handle) }
                    LabeledContent(GalleryText.likesTitle, value: "\(photo.likes ?? 0)")
                    Text(GalleryText.social(photo.socialAllowed ?? false))
                    if photo.autoApproved == true { Text(GalleryText.autoApproved) }
                    GalleryCheckNote(photo: photo)
                }
            }
            .navigationTitle(photo.heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.busyPhotoId != nil { ProgressView() }
                }
                ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } }
            }
            .galleryActions(pending: $pending) { dismiss() }
        }
    }

    @ViewBuilder
    private var servicePicker: some View {
        let options = GalleryRules.itemOptions(for: photo, items: store.page?.items ?? [])
        if !options.isEmpty {
            Picker(GalleryText.service, selection: Binding(
                get: { photo.itemId },
                set: { itemId in Task { await store.setItem(itemId, on: photo) } }
            )) {
                Text(GalleryText.noService).tag(String?.none)
                ForEach(options) { Text($0.name).tag(Optional($0.id)) }
            }
            .disabled(store.busyPhotoId != nil)
        }
    }

    private func start(_ action: GalleryAction) {
        if action.needsConfirmation(for: photo) {
            pending = PendingGalleryAction(action: action, photo: photo)
        } else {
            Task { if await store.perform(action, on: photo) { dismiss() } }
        }
    }
}

// MARK: - Settings

private struct GallerySettingsView: View {
    @Environment(GalleryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let settings = store.page?.settings {
                    ForEach(GallerySwitch.allCases) { key in
                        Section {
                            Toggle(GalleryText.switchTitle(key), isOn: Binding(
                                get: { settings[key] },
                                set: { value in Task { await store.setSwitch(key, to: value) } }
                            ))
                            .disabled(store.isSavingSettings)
                        } footer: {
                            if let hint = GalleryText.switchHint(key, minLive: store.page?.minLive) { Text(hint) }
                        }
                    }
                }
            }
            .navigationTitle(GalleryText.settings)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } }
            }
            .galleryActions()
        }
        .presentationDetents([.medium, .large])
    }
}
