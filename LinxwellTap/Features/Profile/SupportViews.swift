import SwiftUI

// MARK: - Models (hooks/use-support-tickets.ts)

struct SupportTicket: Decodable, Identifiable, Hashable {
    var id: String
    var category: String
    var subject: String
    var status: String
    var priority: String?
    var hasUnreadReply: Bool?
    var createdAt: String
    var updatedAt: String?
    var resolvedAt: String?

    var isOpen: Bool { status == "open" || status == "in_progress" }
}

struct SupportMessage: Decodable, Identifiable, Hashable {
    var id: String
    var ticketId: String
    var senderType: String
    var body: String
    var createdAt: String
}

private let ticketCategories: [(key: String, label: String)] = [
    ("general", "General"), ("booking", "Booking"), ("account", "Account"), ("billing", "Billing"),
    ("technical", "Technical Issue"), ("voice_ai", "Voice AI"), ("onboarding", "Onboarding"),
    ("feature_request", "Feature Request"),
]

private func statusLabel(_ status: String) -> (String, StatusVariant) {
    switch status {
    case "open": ("Open", .info)
    case "in_progress": ("In Progress", .warning)
    case "resolved": ("Resolved", .success)
    case "closed": ("Closed", .neutral)
    default: (status.capitalizedFirst, .neutral)
    }
}

// MARK: - Supabase reads

/// Minimal PostgREST reader for tables the RN app queries directly through Supabase
/// (row-level security scopes rows to the signed-in tenant via the Clerk JWT).
enum SupabaseREST {
    enum Failure: LocalizedError {
        case notConfigured, notSignedIn, http(Int)
        var errorDescription: String? {
            switch self {
            case .notConfigured: "Supabase isn't configured (SupabaseURL / SupabaseAnonKey in Info.plist)."
            case .notSignedIn: "Sign in to view support tickets."
            case .http(let code): "Failed to load (\(code))."
            }
        }
    }

    static func select<T: Decodable>(_ table: String, query: String, session: SessionStore) async throws -> [T] {
        let base = Configuration.supabaseURL, key = Configuration.supabaseAnonKey
        guard !base.isEmpty, !key.isEmpty, let url = URL(string: "\(base)/rest/v1/\(table)?\(query)") else {
            throw Failure.notConfigured
        }
        guard let jwt = await session.clerkToken(template: "supabase") else { throw Failure.notSignedIn }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Failure.http((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([T].self, from: data)
    }
}

/// The `error` text from a `/api/support/tickets…` response (e.g. "This ticket is closed."), if any.
private func serverMessage(_ error: Error) -> String? {
    if case .httpError(_, _, let message, _)? = error as? APIError { return message }
    return nil
}

// Writes go through the backend routes (server sets tenant_id / sender_type); reads use SupabaseREST above.
private struct CreateTicketBody: Encodable { let category: String; let subject: String; let message: String }
private struct ReplyBody: Encodable { let message: String }
private struct MarkReadBody: Encodable {
    let markRead = true
    enum CodingKeys: String, CodingKey { case markRead = "mark_read" }
}

// MARK: - Support ((profile-stack)/support.tsx)

struct SupportView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var tickets: [SupportTicket] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var showCreate = false
    @State private var selected: SupportTicket?

    private var openCount: Int { tickets.filter(\.isOpen).count }
    private var unreadCount: Int { tickets.filter { $0.hasUnreadReply == true }.count }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Get help from our team or report an issue").foregroundStyle(.secondary)
                    if openCount > 0 || unreadCount > 0 {
                        HStack(spacing: 12) {
                            if openCount > 0 { Text("\(openCount) open ticket\(openCount == 1 ? "" : "s")") }
                            if unreadCount > 0 {
                                Text("\(unreadCount) with new repl\(unreadCount == 1 ? "y" : "ies")").foregroundStyle(Theme.brandBlue)
                            }
                        }
                        .font(.caption.weight(.medium))
                    }
                }
                .listRowBackground(Color.clear)
            }

            Section("Your tickets") {
                if isLoading && tickets.isEmpty {
                    ProgressView()
                } else if let loadError, tickets.isEmpty {
                    Text(loadError).font(.footnote).foregroundStyle(.secondary)
                } else if tickets.isEmpty {
                    VStack(spacing: 10) {
                        Text("Have a question, found a bug, or want to request a feature?\nWe typically respond within a few hours.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Create your first ticket") { showCreate = true }.buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                ForEach(tickets) { ticket in
                    Button { selected = ticket } label: { TicketRow(ticket: ticket) }
                        .foregroundStyle(.primary)
                }
            }

            Section("Quick contact") {
                contactRow("questionmark.circle", "Help", "Found something broken? Let us know.") {
                    mail("support@linxwell.co.uk", "Bug Report")
                }
                contactRow("envelope", "Contact us", "Questions, ideas, or anything else — we read everything.") {
                    mail("hello@linxwell.co.uk", "Hello")
                }
                contactRow("star", "Book a demo", "Want a walkthrough? Leave your email and we'll arrange a call.") {
                    mail("hello@linxwell.co.uk", "Book a Demo")
                }
            }

            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "book").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("How it works").font(.subheadline.weight(.medium))
                        Text("The guide to each part of Linxwell.").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            ForEach(["Feedback", "Services", "Loyalty", "Wi-Fi"], id: \.self) {
                                Text($0).font(.caption2.weight(.medium))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(t("mobile.drawerNav.support"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCreate = true } label: { Label("New Ticket", systemImage: "plus") }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $showCreate, onDismiss: { Task { await load() } }) { CreateTicketSheet() }
        .navigationDestination(item: $selected) { ticket in TicketDetailView(ticket: ticket) }
        .onChange(of: selected) { old, new in if old != nil && new == nil { Task { await load() } } }
    }

    private func contactRow(_ icon: String, _ title: String, _ desc: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(.secondary).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(desc).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.forward").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    private func mail(_ to: String, _ subject: String) {
        if let url = URL(string: "mailto:\(to)?subject=\(subject.queryEncoded)") { openURL(url) }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            tickets = try await SupabaseREST.select("support_tickets", query: "select=*&order=created_at.desc", session: session)
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}

private struct TicketRow: View {
    let ticket: SupportTicket

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if ticket.hasUnreadReply == true {
                Circle().fill(Theme.brandBlue).frame(width: 8, height: 8).padding(.top, 6)
                    .accessibilityLabel("New reply")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(ticket.subject).font(.subheadline.weight(.medium)).lineLimit(2)
                HStack(spacing: 6) {
                    let status = statusLabel(ticket.status)
                    StatusPill(label: status.0, variant: status.1)
                    Text(ticketCategories.first { $0.key == ticket.category }?.label ?? ticket.category)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Formatting.relative(ticket.updatedAt ?? ticket.createdAt)).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Ticket detail

private struct TicketDetailView: View {
    let ticket: SupportTicket

    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @State private var messages: [SupportMessage] = []
    @State private var isLoading = true
    @State private var reply = ""
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        let status = statusLabel(ticket.status)
                        StatusPill(label: status.0, variant: status.1)
                        Text(ticketCategories.first { $0.key == ticket.category }?.label ?? ticket.category)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if isLoading && messages.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(messages) { message in
                        let mine = message.senderType == "salon"
                        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                            Text(message.body)
                                .textSelection(.enabled)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .foregroundStyle(mine ? .white : .primary)
                                .background(mine ? Theme.brandBlue : Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 16))
                            Text("\(mine ? "You" : "Linxwell") · \(Formatting.relative(message.createdAt))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                        .id(message.id)
                    }
                }
                .padding(16)
            }
            .background(Theme.backgroundPrimary)
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Group {
                if ticket.isOpen {
                    HStack(spacing: 8) {
                        TextField("Type your reply...", text: $reply, axis: .vertical)
                            .lineLimit(1...5)
                            .onChange(of: reply) { _, v in if v.count > 2000 { reply = String(v.prefix(2000)) } }
                        Button { Task { await send() } } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                            .disabled(reply.nilIfBlank == nil || isSending)
                            .accessibilityLabel("Send reply")
                    }
                } else {
                    Text("This ticket has been \(ticket.status == "resolved" ? "resolved" : "closed").")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .padding(12)
            .background(.bar)
        }
        .navigationTitle(ticket.subject)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if ticket.hasUnreadReply == true {
                try? await api.send(APIRoutes.Support.ticket(ticket.id), method: .patch, body: MarkReadBody())
            }
            await loadMessages()
        }
        .errorAlert($errorMessage)
    }

    private func loadMessages() async {
        isLoading = true
        defer { isLoading = false }
        let query = "select=*&ticket_id=eq.\(ticket.id.queryEncoded)&order=created_at.asc"
        messages = (try? await SupabaseREST.select("support_ticket_messages", query: query, session: session)) ?? messages
    }

    private func send() async {
        guard let text = reply.nilIfBlank else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await api.send(APIRoutes.Support.messages(ticket.id), method: .post, body: ReplyBody(message: text))
            reply = ""
            await loadMessages()
        } catch {
            errorMessage = serverMessage(error) ?? "Failed to send reply. Please try again."
        }
    }
}

// MARK: - New ticket

private struct CreateTicketSheet: View {
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var category = "general"
    @State private var subject = ""
    @State private var message = ""
    @State private var isCreating = false
    @State private var notice: (title: String, body: String, close: Bool)?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Category", selection: $category) {
                    ForEach(ticketCategories, id: \.key) { Text($0.label).tag($0.key) }
                }
                Section("Subject") {
                    TextField("Brief description of your issue", text: $subject)
                        .onChange(of: subject) { _, v in if v.count > 200 { subject = String(v.prefix(200)) } }
                }
                Section("Message") {
                    TextField("Describe your issue in detail...", text: $message, axis: .vertical)
                        .lineLimit(6...12)
                        .onChange(of: message) { _, v in if v.count > 5000 { message = String(v.prefix(5000)) } }
                }
            }
            .navigationTitle("New Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isCreating ? "Sending..." : "Submit") { Task { await submit() } }.disabled(isCreating)
                }
            }
            .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK") { if notice?.close == true { dismiss() } }
            } message: { Text(notice?.body ?? "") }
        }
    }

    private func submit() async {
        guard let subjectText = subject.nilIfBlank, let messageText = message.nilIfBlank else {
            notice = ("Missing fields", "Subject and message are required.", false)
            return
        }
        isCreating = true
        defer { isCreating = false }
        do {
            try await api.send(APIRoutes.Support.tickets, method: .post,
                               body: CreateTicketBody(category: category, subject: subjectText, message: messageText))
            notice = ("Ticket created", "We'll get back to you soon.", true)
        } catch {
            notice = ("Error", serverMessage(error) ?? "Failed to create ticket. Please try again.", false)
        }
    }
}
