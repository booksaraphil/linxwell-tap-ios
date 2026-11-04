import SwiftUI

/// Sign-in / sign-up view — will use Clerk iOS SDK.
///
/// Clerk iOS SDK provides `SignInView` and `SignUpView` components,
/// or you can use their headless API for custom UI.
///
/// TODO: Add ClerkSDK import and configure once SPM package is added.
/// For now this is a placeholder that matches the auth flow.
struct SignInView: View {
    @Environment(SessionStore.self) private var session
    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                // Logo
                Text("Linxwell Tap")
                    .font(.app(28, weight: .bold))
                    .foregroundStyle(Theme.brandBlue)

                // Email field
                VStack(alignment: .leading, spacing: 8) {
                    Text("Email")
                        .font(.app(14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    TextField("your@email.com", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(12)
                        .background(Theme.backgroundSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                // Password field
                VStack(alignment: .leading, spacing: 8) {
                    Text("Password")
                        .font(.app(14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .padding(12)
                        .background(Theme.backgroundSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if let error {
                    Text(error)
                        .font(.app(13))
                        .foregroundStyle(.red)
                }

                // Sign in button
                Button {
                    Task { await signIn() }
                } label: {
                    if isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Sign In")
                            .font(.app(16, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(Theme.brandBlue)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .disabled(isLoading)

                // Sign up link
                NavigationLink {
                    SignUpView()
                } label: {
                    Text("Don't have an account? **Sign up**")
                        .font(.app(14))
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer()
            }
            .padding(24)
            .background(Theme.backgroundPrimary)
            .navigationBarHidden(true)
        }
    }

    private func signIn() async {
        isLoading = true
        error = nil

        // TODO: Replace with Clerk iOS SDK sign-in
        // 1. clerk.signIn.create(strategy: .password, identifier: email, password: password)
        // 2. Handle MFA if secondFactor is needed
        // 3. On success, read publicMetadata and call session.setSession(...)

        isLoading = false
    }
}

struct SignUpView: View {
    @Environment(SessionStore.self) private var session
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        VStack(spacing: 24) {
            Text("Create Account")
                .font(.app(24, weight: .bold))

            TextField("Email", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(12)
                .background(Theme.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            SecureField("Password", text: $password)
                .textContentType(.newPassword)
                .padding(12)
                .background(Theme.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            Button("Sign Up") {
                // TODO: Clerk iOS SDK sign-up
                // 1. clerk.signUp.create(...)
                // 2. Handle email verification
                // 3. If guest token exists, call GuestSessionManager.claimWorkspace(...)
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(Theme.brandBlue)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            Spacer()
        }
        .padding(24)
        .background(Theme.backgroundPrimary)
    }
}
