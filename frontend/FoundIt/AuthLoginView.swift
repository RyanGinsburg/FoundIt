import SwiftUI

struct LoginView: View {
    @Environment(AuthManager.self) private var auth

    @State private var isSignUp = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var rememberMe = true
    @FocusState private var focusedField: Field?

    private enum Field { case name, email, password }

    private var canSubmit: Bool {
        !email.isEmpty && !password.isEmpty && (!isSignUp || !name.isEmpty)
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        card
                    }
                    .frame(minHeight: geo.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .onAppear { email = auth.rememberedEmail }
    }

    // MARK: - Header (logo + name)

    private var header: some View {
        VStack(spacing: 10) {
            LogoMark(size: 80)

            Text("FoundIt")
                .font(.system(size: 36, weight: .heavy))
                .foregroundStyle(.white)

            Text("Lost it. FoundIt.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.top, 60)
        .padding(.bottom, 36)
    }

    // MARK: - Form card

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isSignUp ? "Create account" : "Welcome!")
                .font(.title.bold())

            Text(isSignUp
                 ? "Join FoundIt to report and find lost items on campus."
                 : "Log in to report lost items or help return found ones.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)

            if isSignUp {
                labeledField("Name") {
                    TextField("Your name", text: $name)
                        .textContentType(.name)
                        .focused($focusedField, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .email }
                }
            }

            labeledField("Email") {
                TextField("", text: $email, prompt: Text(verbatim: "you@cornell.edu").foregroundStyle(Theme.textSecondary))
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
            }

            labeledField("Password") {
                SecureField("At least 8 characters", text: $password)
                    .textContentType(isSignUp ? .newPassword : .password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { if canSubmit { submit() } }
            }

            Toggle("Remember me", isOn: $rememberMe)
                .font(.subheadline)
                .tint(Theme.primary)

            if let error = auth.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            Button(isSignUp ? "Sign Up" : "Log In", action: submit)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSubmit)

            HStack {
                Spacer()
                Text(isSignUp ? "Already have an account?" : "New to FoundIt?")
                    .foregroundStyle(Theme.textSecondary)
                Button(isSignUp ? "Log in" : "Sign up") {
                    withAnimation {
                        isSignUp.toggle()
                        auth.errorMessage = nil
                    }
                }
                .fontWeight(.semibold)
                .tint(Theme.primary)
                Spacer()
            }
            .font(.subheadline)
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)
                .fill(Theme.surface)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    // MARK: - Helpers

    private func labeledField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content()
                .padding(14)
                .background(Theme.control, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func submit() {
        focusedField = nil
        if isSignUp {
            auth.signUp(name: name, email: email, password: password, remember: rememberMe)
        } else {
            auth.logIn(email: email, password: password, remember: rememberMe)
        }
    }
}

#Preview {
    LoginView()
        .environment(AuthManager())
}
