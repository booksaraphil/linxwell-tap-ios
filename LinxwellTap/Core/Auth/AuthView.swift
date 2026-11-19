import SwiftUI
import Clerk
import AuthenticationServices

/// Sign-in — ports `(auth)/sign-in.tsx`.
///
/// Flow:
/// 1. Email + password → `SignIn.create(.identifier(email, password:))`
/// 2. `complete` → session active → AuthManager syncs metadata → RootView routes
/// 3. `needs_first_factor` / `needs_second_factor` with `email_code` →
///    prepare factor, user enters 6-digit code, attempt factor.
struct SignInView: View {
    @Environment(AuthManager.self) private var auth
    var onSignUp: () -> Void = {}
    var onContinueAsGuest: () -> Void = {}

    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var error: String?
    @State private var isSubmitting = false
    @State private var signIn: SignIn?
    @State private var pendingVerification = false
    @State private var pendingFirstFactor = false
    @State private var isGoogleLoading = false
    @FocusState private var focusedField: Field?

    private enum Field { case email, password, code }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Linxwell")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.brandBlue)
                    Text(pendingVerification ? t("mobile.auth.signIn.subtitleVerification") : t("mobile.auth.signIn.subtitle"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 48)

                if pendingVerification {
                    verificationForm
                } else {
                    credentialsForm
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.backgroundPrimary)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Forms

    private var credentialsForm: some View {
        VStack(spacing: 16) {
            SocialSignInButtons(isGoogleLoading: isGoogleLoading,
                                onApple: { Task { await handleSocial { try await auth.continueWithApple() } } },
                                onGoogle: { Task { await handleSocial { try await auth.continueWithGoogle() } } })
                .disabled(isSubmitting)
            OAuthDivider()

            labeledField(t("mobile.auth.signIn.emailLabel")) {
                TextField(t("mobile.auth.signIn.emailPlaceholder"), text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
                    .accessibilityLabel(t("mobile.auth.signIn.emailAccessibility"))
            }
            labeledField(t("mobile.auth.signIn.passwordLabel")) {
                SecureField(t("mobile.auth.signIn.passwordPlaceholder"), text: $password)
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await handleSignIn() } }
                    .accessibilityLabel(t("mobile.auth.signIn.passwordAccessibility"))
            }

            if let error { InlineErrorBanner(message: error) }

            Button {
                Task { await handleSignIn() }
            } label: {
                if isSubmitting { ProgressView().tint(.white) } else { Text(t("mobile.auth.signIn.signInButton")) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSubmitting)
            .accessibilityLabel(t("mobile.auth.signIn.signInAccessibility"))

            Button(action: onSignUp) {
                Text(t("mobile.auth.signIn.noAccount")) + Text(t("mobile.auth.signIn.signUpLink")).bold()
            }
            .font(.subheadline)
            .tint(Theme.brandBlue)
            .padding(.top, 8)
            .accessibilityLabel(t("mobile.auth.signIn.signUpAccessibility"))

            Button("Continue as guest", action: onContinueAsGuest)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var verificationForm: some View {
        VStack(spacing: 16) {
            labeledField(t("mobile.auth.signIn.verificationCodeLabel")) {
                TextField(t("mobile.auth.signIn.verificationCodePlaceholder"), text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.title3.monospacedDigit())
                    .focused($focusedField, equals: .code)
                    .onChange(of: code) { _, newValue in
                        if newValue.count > 6 { code = String(newValue.prefix(6)) }
                    }
                    .accessibilityLabel(t("mobile.auth.signIn.verificationCodeAccessibility"))
            }

            if let error { InlineErrorBanner(message: error) }

            Button {
                Task { await handleVerifyCode() }
            } label: {
                if isSubmitting { ProgressView().tint(.white) } else { Text(t("mobile.auth.signIn.verifyCodeButton")) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSubmitting)
            .accessibilityLabel(t("mobile.auth.signIn.verifyCodeAccessibility"))

            Button(t("mobile.auth.signIn.resendCode")) { Task { await handleResendCode() } }
                .font(.subheadline)
                .tint(Theme.brandBlue)
                .disabled(isSubmitting)
                .accessibilityLabel(t("mobile.auth.signIn.resendCodeAccessibility"))

            Button(t("mobile.auth.signIn.backToSignIn")) {
                pendingVerification = false
                pendingFirstFactor = false
                code = ""
                error = nil
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .disabled(isSubmitting)
            .accessibilityLabel(t("mobile.auth.signIn.backToSignInAccessibility"))
        }
        .onAppear { focusedField = .code }
    }

    // MARK: - Actions

    private func handleSignIn() async {
        guard email.nilIfBlank != nil, !password.isEmpty else {
            error = t("mobile.auth.signIn.errorEmailPassword")
            return
        }
        error = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let result = try await SignIn.create(strategy: .identifier(email.trimmed, password: password))
            signIn = result
            authLog.notice("SignIn.create status=\(String(describing: result.status), privacy: .public)")

            switch result.status {
            case .complete:
                await auth.didCompleteAuth(createdSessionId: result.createdSessionId)
            case .needsFirstFactor:
                if let factor = result.supportedFirstFactors?.first(where: { $0.strategy == "email_code" }) {
                    signIn = try await result.prepareFirstFactor(strategy: .emailCode(emailAddressId: factor.emailAddressId))
                    pendingFirstFactor = true
                    pendingVerification = true
                } else {
                    error = t("mobile.auth.signIn.errorUnsupportedVerification")
                }
            // `needsClientTrust`: password sign-in from a new device — Clerk verifies it
            // with an email code via the second-factor endpoints (as ClerkUI does).
            case .needsSecondFactor, .needsClientTrust:
                if result.supportedSecondFactors?.contains(where: { $0.strategy == "email_code" }) == true {
                    signIn = try await result.prepareSecondFactor(strategy: .emailCode())
                    pendingVerification = true
                } else {
                    error = t("mobile.auth.signIn.errorUnsupportedVerification")
                }
            default:
                authLog.error("Unhandled sign-in status: \(String(describing: result.status), privacy: .public)")
                error = t("mobile.auth.signIn.errorAdditionalSteps")
            }
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }

    /// Google / Apple: completes directly, or continues into the email-code step for a new device.
    private func handleSocial(_ start: () async throws -> AuthManager.SocialAuthOutcome) async {
        error = nil
        isGoogleLoading = true
        defer { isGoogleLoading = false }
        do {
            switch try await start() {
            case .completed, .cancelled:
                break
            case .needsVerification(let result):
                signIn = try await result.prepareSecondFactor(strategy: .emailCode())
                pendingFirstFactor = false
                pendingVerification = true
            }
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }

    private func handleVerifyCode() async {
        guard let signIn else { return }
        guard let trimmedCode = code.nilIfBlank else {
            error = t("mobile.auth.signIn.errorVerificationCode")
            return
        }
        error = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let result = pendingFirstFactor
                ? try await signIn.attemptFirstFactor(strategy: .emailCode(code: trimmedCode))
                : try await signIn.attemptSecondFactor(strategy: .emailCode(code: trimmedCode))
            self.signIn = result
            authLog.notice("SignIn verify status=\(String(describing: result.status), privacy: .public)")
            if result.status == .complete {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                await auth.didCompleteAuth(createdSessionId: result.createdSessionId)
            } else {
                error = t("mobile.auth.signIn.errorVerificationIncomplete")
            }
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }

    private func handleResendCode() async {
        guard let signIn else { return }
        error = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            if pendingFirstFactor {
                let factor = signIn.supportedFirstFactors?.first(where: { $0.strategy == "email_code" })
                self.signIn = try await signIn.prepareFirstFactor(strategy: .emailCode(emailAddressId: factor?.emailAddressId))
            } else {
                self.signIn = try await signIn.prepareSecondFactor(strategy: .emailCode())
            }
            code = ""
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }
}

/// Sign-up — ports `(auth)/sign-up.tsx` (email + password, then email-code verification).
struct SignUpView: View {
    @Environment(AuthManager.self) private var auth
    var onSignIn: () -> Void = {}
    var onContinueAsGuest: () -> Void = {}

    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var error: String?
    @State private var isSubmitting = false
    @State private var signUp: SignUp?
    @State private var pendingVerification = false
    @State private var isGoogleLoading = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Linxwell")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.brandBlue)
                    Text(pendingVerification ? t("mobile.auth.signUp.subtitleVerification") : t("mobile.auth.signUp.subtitle"))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 48)

                if pendingVerification {
                    VStack(spacing: 16) {
                        labeledField(t("mobile.auth.signUp.verificationCodeLabel")) {
                            TextField(t("mobile.auth.signUp.verificationCodePlaceholder"), text: $code)
                                .textContentType(.oneTimeCode)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.center)
                                .font(.title3.monospacedDigit())
                                .onChange(of: code) { _, newValue in
                                    if newValue.count > 6 { code = String(newValue.prefix(6)) }
                                }
                                .accessibilityLabel(t("mobile.auth.signUp.verificationCodeAccessibility"))
                        }
                        if let error { InlineErrorBanner(message: error) }
                        Button {
                            Task { await handleVerification() }
                        } label: {
                            if isSubmitting { ProgressView().tint(.white) } else { Text(t("mobile.auth.signUp.verifyEmailButton")) }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isSubmitting)
                        .accessibilityLabel(t("mobile.auth.signUp.verifyEmailAccessibility"))

                        Button(t("mobile.auth.signUp.backToSignUp")) {
                            pendingVerification = false
                            code = ""
                            error = nil
                        }
                        .font(.subheadline)
                        .tint(Theme.brandBlue)
                    }
                } else {
                    VStack(spacing: 16) {
                        SocialSignInButtons(isGoogleLoading: isGoogleLoading,
                                            onApple: { Task { await handleSocial { try await auth.continueWithApple() } } },
                                            onGoogle: { Task { await handleSocial { try await auth.continueWithGoogle() } } })
                            .disabled(isSubmitting)
                        OAuthDivider()

                        labeledField(t("mobile.auth.signUp.emailLabel")) {
                            TextField(t("mobile.auth.signUp.emailPlaceholder"), text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityLabel(t("mobile.auth.signUp.emailAccessibility"))
                        }
                        labeledField(t("mobile.auth.signUp.passwordLabel")) {
                            SecureField(t("mobile.auth.signUp.passwordPlaceholder"), text: $password)
                                .textContentType(.newPassword)
                                .submitLabel(.go)
                                .onSubmit { Task { await handleSignUp() } }
                                .accessibilityLabel(t("mobile.auth.signUp.passwordAccessibility"))
                        }
                        if let error { InlineErrorBanner(message: error) }
                        Button {
                            Task { await handleSignUp() }
                        } label: {
                            if isSubmitting { ProgressView().tint(.white) } else { Text(t("mobile.auth.signUp.signUpButton")) }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isSubmitting)
                        .accessibilityLabel(t("mobile.auth.signUp.signUpAccessibility"))

                        Button(action: onSignIn) {
                            Text(t("mobile.auth.signUp.hasAccount")) + Text(t("mobile.auth.signUp.signInLink")).bold()
                        }
                        .font(.subheadline)
                        .tint(Theme.brandBlue)
                        .padding(.top, 8)
                        .accessibilityLabel(t("mobile.auth.signUp.signInAccessibility"))

                        Button("Continue as guest", action: onContinueAsGuest)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.backgroundPrimary)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func handleSignUp() async {
        guard email.nilIfBlank != nil else {
            error = t("mobile.auth.signUp.errorEmail")
            return
        }
        guard password.count >= 8 else {
            error = t("mobile.auth.signUp.errorPasswordLength")
            return
        }
        error = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let created = try await SignUp.create(strategy: .standard(emailAddress: email.trimmed, password: password))
            signUp = try await created.prepareVerification(strategy: .emailCode)
            pendingVerification = true
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }

    /// Google / Apple sign-up. An account that already exists simply signs in.
    private func handleSocial(_ start: () async throws -> AuthManager.SocialAuthOutcome) async {
        error = nil
        isGoogleLoading = true
        defer { isGoogleLoading = false }
        do {
            if case .needsVerification = try await start() {
                // Existing account on a new device: the sign-in screen handles the
                // email-code step, so send them there to tap Google again.
                onSignIn()
            }
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }

    private func handleVerification() async {
        guard let signUp else { return }
        guard let trimmedCode = code.nilIfBlank else {
            error = t("mobile.auth.signUp.errorVerificationCode")
            return
        }
        error = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let result = try await signUp.attemptVerification(strategy: .emailCode(code: trimmedCode))
            self.signUp = result
            if result.status == .complete {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                await auth.didCompleteAuth(createdSessionId: result.createdSessionId)
            } else {
                error = t("mobile.auth.signUp.errorVerificationIncomplete")
            }
        } catch {
            self.error = AuthManager.message(for: error)
        }
    }
}

// MARK: - Social sign-in buttons

/// Sign in with Apple + Continue with Google, at equal prominence (App Review 4.8).
struct SocialSignInButtons: View {
    var isGoogleLoading = false
    let onApple: () -> Void
    let onGoogle: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            // Custom button per Apple's HIG (Apple logo, "Continue with Apple", black/white).
            // Not `SignInWithAppleButton`: that starts its own authorization request, and
            // Clerk's `SignInWithAppleHelper` already runs one — using both would double-present.
            Button(action: onApple) {
                HStack(spacing: 8) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 18, weight: .medium))
                        .accessibilityHidden(true)
                    Text("Continue with Apple")
                        .font(.body.weight(.medium))
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                .background(colorScheme == .dark ? Color.white : Color.black, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Continue with Apple")
            GoogleAuthButton(isLoading: isGoogleLoading, action: onGoogle)
        }
    }
}

// MARK: - Google button

/// "Continue with Google" — matches the web `GoogleOAuthButton` (white, bordered, official G).
struct GoogleAuthButton: View {
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if isLoading {
                    ProgressView()
                } else {
                    Image("GoogleLogo")
                        .resizable()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                }
                Text(t("tapAuth.continueWithGoogle", default: "Continue with Google"))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color(uiColor: .label))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(uiColor: .separator)))
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .accessibilityLabel(t("tapAuth.continueWithGoogle", default: "Continue with Google"))
    }
}

/// "or" divider between social sign-in and the email form.
struct OAuthDivider: View {
    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Color(uiColor: .separator)).frame(height: 1)
            Text(t("tapAuth.oauthDivider", default: "or").uppercased())
                .font(.caption)
                .foregroundStyle(.secondary)
            Rectangle().fill(Color(uiColor: .separator)).frame(height: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Shared field chrome

/// Label above a rounded input, matching the RN auth forms.
@ViewBuilder
func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(label)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
        content()
            .padding(12)
            .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
    }
}
