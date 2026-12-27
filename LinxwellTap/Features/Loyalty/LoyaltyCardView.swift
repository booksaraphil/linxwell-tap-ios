import SwiftUI
import PhotosUI
import MapKit
import CoreImage.CIFilterBuiltins

/// The whole loyalty card on one page with one Save, in the same order as the website and Linxwell: rewards,
/// stamp frequency, lock screen, appearance, name, status. Removing a saved reward and turning stamps off or
/// on happen at once and leave the rest alone.
struct LoyaltyCardView: View {
    @Environment(APIClient.self) private var api
    @Environment(LocationStore.self) private var locations
    @Environment(\.dismiss) private var dismiss

    @State private var programme: LoyaltyProgramme?
    @State private var form = LoyaltyCardForm(nil, businessName: "")
    @State private var saved = LoyaltyCardForm(nil, businessName: "")
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var isBusy = false
    /// The answer to the last save was lost, so it may have gone through.
    @State private var isUnsure = false

    @State private var warning: String?
    @State private var removing: LoyaltyCardForm.Reward?
    @State private var waiting: Waiting?
    @State private var isTurningOff = false
    @State private var changing: CardPicture?
    @State private var choosing: CardPicture?
    @State private var picked: PhotosPickerItem?
    @State private var isPicking = false
    @State private var uploading: CardPicture?
    @State private var notice: Notice?
    @State private var errorMessage: String?

    private struct Waiting { let reward: LoyaltyCardForm.Reward; let customers: Int }
    private struct Notice { let text: String; let closes: Bool }

    private var isNew: Bool { programme == nil }
    private var isDirty: Bool { hasLoaded && form != saved }
    /// Wallet shows the business's name, not the location's.
    private var businessName: String { locations.current?.businessName?.nilIfBlank ?? locations.current?.name ?? "" }

    var body: some View {
        questions
            .navigationTitle(cardText("title", "Loyalty card"))
            .navigationBarTitleDisplayMode(.inline)
            .tracksUnsavedEdits(isDirty)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if isBusy {
                        ProgressView()
                    } else {
                        Button(isNew ? cardText("create", "Create") : t("tapMobile.stampCard.saveButton")) { check() }
                            .disabled(!hasLoaded || uploading != nil || (!isNew && !isDirty))
                    }
                }
            }
            .loadState(isLoading: !hasLoaded && loadError == nil, hasContent: hasLoaded, error: loadError) { await load() }
            .task { if !hasLoaded { await load() } }
            .photosPicker(isPresented: $isPicking, selection: $picked, matching: .images)
            .onChange(of: picked) { _, item in if let item { Task { await use(item) } } }
    }

    // MARK: Questions

    private var questions: some View {
        removals
            .alert(cardText("warnTitle", "Change the stamps?"), isPresented: shown($warning)) {
                Button(t("tapMobile.stampCard.saveButton")) { Task { await save() } }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: { Text(warning ?? "") }
            .alert(cardText("offTitle", "Turn stamps off?"), isPresented: $isTurningOff) {
                Button(cardText("off", "Turn stamps off"), role: .destructive) { Task { await turnStamps(on: false) } }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: {
                Text(cardText("offBody", "Customers can't collect stamps or join until you turn them on again. They keep their card, their stamps and any rewards they've already earned."))
            }
            .alert(cardText("title", "Loyalty card"), isPresented: shown($notice)) {
                Button(t("mobile.common.done"), role: .cancel) { if notice?.closes == true { dismiss() } }
            } message: { Text(notice?.text ?? "") }
            .errorAlert($errorMessage)
    }

    private var removals: some View {
        page
            .alert(cardText("removeTitle", "Remove this reward?"), isPresented: shown($removing), presenting: removing) { reward in
                Button(t("tapMobile.stampCard.tierRemoveButton"), role: .destructive) { Task { await remove(reward, confirm: false) } }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: { _ in Text(cardText("removeBody", "It comes off the card straight away.")) }
            .alert(cardText("waitingTitle", "Rewards already earned"), isPresented: shown($waiting), presenting: waiting) { waiting in
                Button(cardText("removeAnyway", "Remove anyway"), role: .destructive) { Task { await remove(waiting.reward, confirm: true) } }
                Button(cardText("keep", "Keep it"), role: .cancel) {}
            } message: { waiting in
                Text(waiting.customers == 1
                     ? cardText("waitingOne", "1 customer has earned this reward and not used it. They lose it if you remove it.")
                     : cardText("waitingMany", "{{count}} customers have earned this reward and not used it. They lose it if you remove it.", ["count": waiting.customers]))
            }
            .confirmationDialog(changing?.title ?? "", isPresented: shown($changing), titleVisibility: .visible, presenting: changing) { picture in
                Button(cardText("chooseAnother", "Choose another photo")) { choose(picture) }
                Button(t("tapMobile.stampCard.tierRemoveButton"), role: .destructive) { form.look[keyPath: picture.url] = nil }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            }
    }

    private func shown<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    // MARK: The page

    private var page: some View {
        Form {
            rewards
            frequency
            LoyaltyLockScreenSection(form: $form, businessName: businessName)
            appearance
            name
            if let programme { status(isOn: programme.isActive) }
        }
        .disabled(isBusy)
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var rewards: some View {
        ForEach(Array(form.rewards.enumerated()), id: \.element.id) { index, reward in
            Section {
                RewardFields(reward: binding(reward))
                if index > 0 {
                    Button(t("tapMobile.stampCard.tierRemoveButton"), role: .destructive) {
                        // One never saved has nothing to ask about.
                        if reward.isSaved { removing = reward } else { drop(reward) }
                    }
                    .accessibilityLabel(cardText("removeA11y", "Remove reward {{number}}", ["number": index + 1]))
                }
            } header: {
                if index == 0 { Text(cardText("tiers", "Reward tiers")) }
                else { Text(cardText("rewardNumber", "Reward {{number}}", ["number": index + 1])) }
            }
        }
        Section {
            if form.canAddReward {
                Button { form.addReward() } label: { Label(cardText("addReward", "Add a reward tier"), systemImage: "plus.circle.fill") }
            }
        } footer: {
            let stamps = form.rewards[0].stamps
            Text(cardText("tiersNote", "Up to {{max}} rewards. The same stamps count towards each one, and each comes round again: a reward at {{stamps}} stamps is ready at {{stamps}}, {{twice}} and so on.",
                          ["max": LoyaltyCardForm.maxRewards, "stamps": stamps, "twice": stamps * 2]))
        }
    }

    /// By id: a reward can go while its box is still open.
    private func binding(_ reward: LoyaltyCardForm.Reward) -> Binding<LoyaltyCardForm.Reward> {
        Binding { form.rewards.first { $0.id == reward.id } ?? reward } set: { new in
            if let index = form.rewards.firstIndex(where: { $0.id == reward.id }) { form.rewards[index] = new }
        }
    }

    private var frequency: some View {
        let chosen = LoyaltyCardForm.Frequency(cooldown: form.cooldown)
        return Section {
            Picker(selection: Binding { chosen } set: { if $0 != chosen { form.cooldown = $0.rawValue } }) {
                ForEach(LoyaltyCardForm.Frequency.allCases, id: \.self) { Text($0.title).tag($0) }
            } label: { Text(cardText("frequencyLabel", "The same customer can collect a stamp")) }
                .pickerStyle(.navigationLink)
        } header: {
            Text(cardText("frequency", "Stamp frequency"))
        } footer: {
            Text(cardText("frequencyNote", "Never more than one stamp a day. When you add a stamp too soon from a customer's page, the app asks you first."))
        }
    }

    private var appearance: some View {
        Section {
            LoyaltyWalletCard(form: form, businessName: businessName, uploading: uploading) { picture in
                if form.look[keyPath: picture.url] == nil { choose(picture) } else { changing = picture }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            colour(t("tapMobile.stampCard.bgColourLabel"), \.bgColor, LoyaltyCardForm.plainBackground)
            colour(t("tapMobile.stampCard.textColourLabel"), \.textColor, LoyaltyCardForm.plainText)
            if form.isHardToRead {
                Label(cardText("hardToRead", "These two colours are close, so the words may be hard to read."), systemImage: "exclamationmark.circle")
                    .font(.footnote)
            }
        } header: {
            Text(cardText("appearance", "Appearance"))
        } footer: {
            Text(cardText("appearanceNote", "This is the card customers keep in Apple Wallet or Google Wallet. Tap the logo or the picture to change it. It can look a little different on each phone."))
        }
    }

    private func colour(_ title: String, _ key: WritableKeyPath<PassAppearance, String?>, _ plain: String) -> some View {
        ColorPicker(title, selection: Binding { Color(hexString: form.look[keyPath: key]) ?? Color(hexString: plain) ?? .white }
                    set: { form.look[keyPath: key] = $0.hexString }, supportsOpacity: false)
    }

    private var name: some View {
        Section {
            TextField(cardText("name", "Name"), text: $form.name)
            TextField(cardText("description", "Description (optional)"), text: $form.description, axis: .vertical)
        } header: {
            Text(cardText("name", "Name"))
        } footer: {
            if !isNew { Text(cardText("nameNote", "Customers who already have your card keep it. It updates by itself when you save.")) }
        }
    }

    private func status(isOn: Bool) -> some View {
        Section {
            LabeledContent(cardText("status", "Status"), value: isOn ? cardText("isOn", "Stamp card on") : cardText("isOff", "Stamp card off"))
            if isOn {
                Button(role: .destructive) { isTurningOff = true } label: { Label(cardText("off", "Turn stamps off"), systemImage: "circle.slash").foregroundStyle(.red) }
            } else {
                Button { Task { await turnStamps(on: true) } } label: { Label(cardText("on", "Turn stamps on"), systemImage: "checkmark.circle") }
            }
        } header: {
            Text(cardText("status", "Status"))
        } footer: {
            Text(isOn ? cardText("onNote", "Customers keep their card and their stamps, and carry on where they were if you turn stamps on again.")
                      : cardText("offNote", "Customers can't join or collect stamps. The ones they have are kept for when you turn this on."))
        }
    }

    // MARK: Loading and saving

    private func load() async {
        do {
            if locations.current == nil { await locations.load() } // for the name on the card and the address
            start(from: try await api.loyaltyProgramme())
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func start(from loaded: LoyaltyProgramme?) {
        programme = loaded
        saved = LoyaltyCardForm(loaded, businessName: businessName)
        form = saved
        isUnsure = false
    }

    private func check() {
        if let problem = form.problem { errorMessage = problem; return }
        if let effect = form.stampsWarning(since: saved) { warning = effect } else { Task { await save() } }
    }

    private func save() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let wasNew = isNew
        if isUnsure {
            // Saving again after a lost answer would add its new rewards twice.
            guard let done = try? await wentThrough() else {
                errorMessage = t("tapMobile.stampCard.errorSaveBody")
                return
            }
            if done { return finish(wasNew: wasNew) }
        }
        do {
            try await api.saveLoyaltyCard(form.body(since: saved))
        } catch {
            // No answer, or a fault that can come after part of it was saved.
            let status = (error as? APIError)?.statusCode
            isUnsure = status == nil || status! >= 500
            if isUnsure, (try? await wentThrough()) == true { return finish(wasNew: wasNew) }
            errorMessage = isUnsure ? t("tapMobile.stampCard.errorSaveBody") : error.localizedDescription
            return
        }
        // Saved. If it can't be read back, the next save looks first.
        if let now = try? await api.loyaltyProgramme() { start(from: now) } else { isUnsure = true }
        finish(wasNew: wasNew)
    }

    /// Reads the saved card. The same as the form: the last save did go through. Otherwise the form stays, but
    /// what the server has is what the next save is compared with.
    private func wentThrough() async throws -> Bool {
        let now = try await api.loyaltyProgramme()
        let stored = LoyaltyCardForm(now, businessName: businessName)
        if now != nil, stored.isSameCard(as: form) { start(from: now); return true }
        // Rewards from a save that got part of the way have ids now.
        for index in form.rewards.indices where !form.rewards[index].isSaved {
            let mine = form.rewards[index]
            if let match = stored.rewards.first(where: { theirs in theirs.isSame(as: mine) && !form.rewards.contains { $0.id == theirs.id } }) {
                form.rewards[index] = match
            }
        }
        programme = now
        saved = stored
        return false
    }

    private func finish(wasNew: Bool) {
        notice = Notice(text: wasNew ? cardText("created", "Your loyalty card is ready. Customers can join and collect stamps.")
                                     : cardText("saved", "Saved. Customers' cards update by themselves."), closes: wasNew)
    }

    private func turnStamps(on: Bool) async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await api.setStamps(on: on)
            programme?.isActive = on
        } catch {
            errorMessage = t("tapMobile.stampCard.errorSaveBody")
        }
    }

    private func remove(_ reward: LoyaltyCardForm.Reward, confirm: Bool) async {
        isBusy = true
        defer { isBusy = false }
        do {
            if let customers = try await api.removeReward(reward.id, confirm: confirm) {
                waiting = Waiting(reward: reward, customers: customers)
            } else {
                drop(reward)
            }
        } catch {
            errorMessage = cardText("removeFailed", "The reward wasn't removed. Please try again.")
        }
    }

    private func drop(_ reward: LoyaltyCardForm.Reward) {
        form.rewards.removeAll { $0.id == reward.id }
        saved.rewards.removeAll { $0.id == reward.id }
    }

    // MARK: Pictures

    private func choose(_ picture: CardPicture) {
        choosing = picture
        isPicking = true
    }

    private func use(_ item: PhotosPickerItem) async {
        defer { picked = nil; uploading = nil }
        guard let picture = choosing else { return }
        uploading = picture
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                  let file = picture.file(image) else {
                errorMessage = cardText("badPhoto", "That photo can't be used. Try another one.")
                return
            }
            form.look[keyPath: picture.url] = try await api.uploadBrandingImage(file, type: picture.rawValue, isPNG: picture == .logo)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension LoyaltyCardForm.Reward {
    /// The same reward, whatever its id.
    func isSame(as other: Self) -> Bool {
        kind == other.kind && value == other.value && stamps == other.stamps && (kind != .custom || name.trimmed == other.name.trimmed)
    }
}

extension LoyaltyCardForm.Frequency {
    var title: String {
        switch self {
        case .daily: cardText("daily", "Once a day")
        case .half: cardText("half", "At least 12 hours apart")
        case .full: cardText("full", "At least 24 hours apart")
        }
    }
}

enum CardPicture: String {
    case logo, cover

    var title: String { self == .logo ? cardText("logo", "Logo") : cardText("picture", "Picture") }
    var url: WritableKeyPath<PassAppearance, String?> { self == .logo ? \.logoUrl : \.coverUrl }

    /// Smaller than the server's limit, and drawn again, so without where the photo was taken.
    func file(_ image: UIImage) -> Data? {
        let longest: CGFloat = self == .logo ? 660 : 1600
        let scale = min(1, longest / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = self == .cover
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let draw: (UIGraphicsImageRendererContext) -> Void = { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return self == .logo ? renderer.pngData(actions: draw) : renderer.jpegData(withCompressionQuality: 0.85, actions: draw)
    }
}

// MARK: - One reward

/// What they get, and after how many stamps, drawn as the stamps on the card.
private struct RewardFields: View {
    @Binding var reward: LoyaltyCardForm.Reward

    var body: some View {
        Picker(cardText("reward", "Reward"), selection: $reward.kind) {
            ForEach(LoyaltyCardForm.RewardKind.allCases, id: \.self) { kind in
                switch kind {
                case .custom: Text(cardText("kindCustom", "Something else")).tag(kind)
                case .percent: Text(cardText("kindPercent", "Percent off")).tag(kind)
                case .fixed: Text(cardText("kindFixed", "Pounds off")).tag(kind)
                }
            }
        }
        switch reward.kind {
        case .custom: TextField(cardText("customPrompt", "What do they get? Like a free coffee"), text: $reward.name, axis: .vertical)
        case .percent: amount(cardText("kindPercent", "Percent off"), "10")
        case .fixed: amount(cardText("kindFixed", "Pounds off"), "5.00")
        }
        Stepper(value: $reward.stamps, in: 1...LoyaltyCardForm.maxStamps) {
            LabeledContent(cardText("stampsNeeded", "Stamps needed"), value: "\(reward.stamps)")
        }
        if reward.stamps <= 30 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 20, maximum: 20), spacing: 7)], alignment: .leading, spacing: 7) {
                ForEach(0..<reward.stamps, id: \.self) { _ in Circle().fill(Theme.loyaltyAccent.opacity(0.45)).frame(width: 20, height: 20) }
            }
            .accessibilityHidden(true)
        }
    }

    private func amount(_ title: String, _ prompt: String) -> some View {
        LabeledContent(title) {
            TextField(title, text: $reward.amount, prompt: Text(prompt)).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Lock screen

/// The card on a customer's lock screen when they're close by. The place comes from the business's address, or a
/// tap on the map: the app never asks where the phone is.
private struct LoyaltyLockScreenSection: View {
    @Binding var form: LoyaltyCardForm
    let businessName: String

    @Environment(LocationStore.self) private var locations
    @State private var address = ""
    @State private var isFinding = false
    @State private var notFound = false
    @State private var camera: MapCameraPosition = .automatic

    private var message: Binding<String> {
        Binding { form.look.lockScreenMessage ?? "" } set: {
            let text = String($0.prefix(LoyaltyCardForm.messageMax))
            form.look.lockScreenMessage = text.isEmpty ? nil : text
        }
    }

    /// What the card says without a message.
    private var suggestion: String { t("tapMobile.lockScreen.defaultMessage") }

    var body: some View {
        Section {
            Toggle(t("tapMobile.lockScreen.toggleLabel"), isOn: $form.showNearby)
                .onChange(of: form.showNearby) { _, on in if on { Task { await start() } } }
                // On this row, not the section: that would run it for every row. Never moves the map again on scrolling back.
                .task { if form.showNearby, address.isEmpty { await start() } }
            if form.showNearby {
                preview.listRowInsets(EdgeInsets())
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(cardText("message", "Message"))
                        Spacer()
                        Text(cardText("messageCount", "{{count}} of {{max}}", ["count": message.wrappedValue.count, "max": LoyaltyCardForm.messageMax])).monospacedDigit()
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                    TextField(cardText("message", "Message"), text: message, prompt: Text(suggestion), axis: .vertical)
                }
                HStack {
                    TextField(cardText("address", "Address or postcode"), text: $address)
                        .textContentType(.fullStreetAddress).submitLabel(.search).onSubmit { Task { await find() } }
                    if isFinding { ProgressView() } else {
                        Button(cardText("find", "Find")) { Task { await find() } }
                            .buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44).disabled(address.nilIfBlank == nil)
                    }
                }
                map.listRowInsets(EdgeInsets())
            }
        } header: {
            Text(t("tapMobile.lockScreen.title"))
        } footer: {
            Text(note)
        }
    }

    private var note: String {
        if !form.showNearby { return t("tapMobile.lockScreen.hint") }
        if notFound { return cardText("notFound", "We couldn't find that address. Try the postcode, or tap your business on the map.") }
        return form.place == nil
            ? cardText("noPlace", "We don't know where your business is yet, so the card can't show. Tap Find, or tap it on the map.")
            : cardText("checkPlace", "Check the pin is on your business. Tap the map to move it.")
    }

    /// A lock screen, near enough. A picture, so it doesn't grow with the text size.
    private var preview: some View {
        VStack(spacing: 10) {
            Text("12:40").font(.system(size: 40, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8).fill(Color(hexString: form.look.bgColor) ?? .white).frame(width: 38, height: 38)
                    .overlay {
                        if let logo = form.look.logoUrl { RemoteImage(url: logo, contentMode: .fit).padding(4) }
                        else { Image(systemName: "star.fill").foregroundStyle(Color(hexString: form.look.textColor) ?? .black) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(businessName.nilIfBlank ?? form.name).font(.system(size: 14, weight: .semibold))
                    Text(form.look.lockScreenMessage?.nilIfBlank ?? suggestion).font(.system(size: 14)).lineLimit(2)
                }
                .foregroundStyle(.black)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0x2B3A55), Color(hex: 0x7A5B7A)], startPoint: .top, endPoint: .bottom))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(cardText("lockPreview", "Example of the lock screen: {{message}}", ["message": form.look.lockScreenMessage?.nilIfBlank ?? suggestion]))
    }

    private var map: some View {
        MapReader { reader in
            Map(position: $camera) {
                if let place = form.place {
                    Marker(businessName.nilIfBlank ?? cardText("yourBusiness", "Your business"),
                           coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
                }
            }
            .onTapGesture { point in
                guard let spot = reader.convert(point, from: .local) else { return }
                notFound = false
                form.place = (spot.latitude, spot.longitude)
            }
        }
        .frame(height: 260)
        .accessibilityLabel(form.place == nil ? cardText("mapEmpty", "Map. Your business isn't on it yet.") : cardText("mapPin", "Map with a pin on your business"))
    }

    private func start() async {
        if address.isEmpty { address = locations.current?.addressSummary ?? "" }
        if let place = form.place { show(place) } else { await find() }
    }

    private func find() async {
        guard let text = address.nilIfBlank, !isFinding else { return }
        isFinding = true
        defer { isFinding = false }
        guard let spot = try? await CLGeocoder().geocodeAddressString(text).first?.location?.coordinate else { notFound = true; return }
        notFound = false
        form.place = (spot.latitude, spot.longitude)
        show((spot.latitude, spot.longitude))
    }

    private func show(_ place: (latitude: Double, longitude: Double)) {
        camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                                            latitudinalMeters: 300, longitudinalMeters: 300))
    }
}

// MARK: - The card

/// The card as Wallet shows it: logo and name with the stamps on the right, the picture, a row for each reward, and
/// the code. Wallet decides the rest, so there's nothing else to move or add. Keep in step with the website's
/// `lib/loyalty/card-face.ts`. A picture, so it doesn't grow with the text size.
struct LoyaltyWalletCard: View {
    let form: LoyaltyCardForm
    let businessName: String
    var uploading: CardPicture?
    let edit: (CardPicture) -> Void

    /// Wallet has room for two rows; the rest are on the card's back.
    static let rows = 2
    /// More circles than this don't fit in one line.
    static let circles = 10

    private var text: Color { Color(hexString: form.look.textColor) ?? .black }
    private var name: String { businessName.nilIfBlank ?? form.name }
    /// The nearest first.
    private var rewards: [LoyaltyCardForm.Reward] { form.rewards.sorted { $0.stamps < $1.stamps } }

    var body: some View {
        VStack(spacing: 0) {
            top
            Button { edit(.cover) } label: { strip.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(form.look.coverUrl == nil ? cardText("addPicture", "Add a picture") : cardText("changePicture", "Change the picture"))
            VStack(alignment: .leading, spacing: 12) {
                ForEach(rewards.prefix(Self.rows)) { row($0) }
                if rewards.count > Self.rows {
                    Text(cardText("moreOnBack", "{{count}} more on the back of the card", ["count": rewards.count - Self.rows])).font(.system(size: 12)).opacity(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, 12)
            .accessibilityHidden(true)
            code.padding(.top, 36).padding(.bottom, 18)
        }
        .foregroundStyle(text)
        .background(Color(hexString: form.look.bgColor) ?? .white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)) }
        // The card's shadow, not one for each word on it.
        .compositingGroup()
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .frame(maxWidth: 380)
        .frame(maxWidth: .infinity)
        .disabled(uploading != nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cardText("cardA11y", "Your loyalty card: {{name}}", ["name": name]) + ", "
                            + rewards.map { "\($0.title), \(stampsText($0.stamps))" }.joined(separator: ", "))
    }

    private var top: some View {
        HStack(spacing: 10) {
            Button { edit(.logo) } label: { logo.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(form.look.logoUrl == nil ? cardText("addLogo", "Add your logo") : cardText("changeLogo", "Change the logo"))
            Text(name).font(.system(size: 17, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(cardText("stampsHeading", "STAMPS")).font(.system(size: 11, weight: .medium)).opacity(0.8)
                Text("0/\(rewards[0].stamps)").font(.system(size: 22, weight: .light)).monospacedDigit()
            }
            .fixedSize()
        }
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 8)
    }

    /// Straight on the card's colour, as Wallet does: a logo with a white background shows as a white box there too.
    @ViewBuilder
    private var logo: some View {
        if uploading == .logo {
            ProgressView().frame(width: 44, height: 44)
        } else if let url = form.look.logoUrl {
            RemoteImage(url: url, contentMode: .fit).frame(height: 44)
        } else {
            RoundedRectangle(cornerRadius: 9).fill(text.opacity(0.12)).frame(width: 44, height: 44)
                .overlay { Image(systemName: "camera.fill").font(.system(size: 14)).opacity(0.7) }
        }
    }

    /// Wallet's own shape for a card's picture, cut to fit.
    private var strip: some View {
        text.opacity(0.07)
            .aspectRatio(375 / 123, contentMode: .fit)
            .overlay {
                if uploading == .cover {
                    ProgressView().controlSize(.large)
                } else if let url = form.look.coverUrl {
                    RemoteImage(url: url)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.fill").font(.system(size: 24))
                        Text(cardText("tapToAdd", "Tap to add a picture")).font(.system(size: 14))
                    }
                    .opacity(0.8)
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if form.look.coverUrl != nil {
                    Image(systemName: "camera.fill").font(.system(size: 13)).foregroundStyle(.black).frame(width: 30, height: 30)
                        .background(.white, in: Circle()).padding(8)
                }
            }
    }

    private func row(_ reward: LoyaltyCardForm.Reward) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(reward.title) · \(stampsText(reward.stamps))").font(.system(size: 12, weight: .medium)).lineLimit(1).opacity(0.8)
            HStack(spacing: 7) {
                if reward.stamps <= Self.circles {
                    ForEach(0..<reward.stamps, id: \.self) { _ in
                        Circle().strokeBorder(text, lineWidth: 1.5).frame(maxWidth: 24, maxHeight: 24).aspectRatio(1, contentMode: .fit)
                    }
                } else {
                    Text("0/\(reward.stamps)").font(.system(size: 22, weight: .light)).monospacedDigit().fixedSize()
                }
            }
            .frame(height: 26)
        }
    }

    private var code: some View {
        VStack(spacing: 5) {
            if let sample = Self.sample { Image(uiImage: sample).interpolation(.none).resizable().frame(width: 140, height: 140) }
            Text("Powered by Linxwell").font(.system(size: 12)).foregroundStyle(.black)
        }
        .padding(.horizontal, 9).padding(.top, 9).padding(.bottom, 6)
        .background(.white, in: RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
    }

    /// A real code, but nobody's card: each customer's has their own.
    private static let sample: UIImage? = {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data("https://linxwell.app/l/c/example-of-a-customers-own-card".utf8)
        filter.correctionLevel = "M"
        return filter.outputImage.flatMap { image in CIContext().createCGImage(image, from: image.extent).map { UIImage(cgImage: $0) } }
    }()
}
