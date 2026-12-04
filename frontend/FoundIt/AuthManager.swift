import SwiftUI
import Observation

/// Login state for the whole app, backed by the real server.
@Observable
final class AuthManager {
    var isLoggedIn = APIClient.shared.token != nil
    var userName = ""
    /// The logged-in user's id. The chat uses it to put your own messages on the right.
    var userID: Int?
    var errorMessage: String?

    var rememberedEmail: String {
        UserDefaults.standard.string(forKey: "rememberedEmail") ?? ""
    }

    @ObservationIgnored private var sessionObserver: NSObjectProtocol?

    init() {
        // Any request that comes back 401 means the saved token stopped working.
        sessionObserver = NotificationCenter.default.addObserver(
            forName: .sessionExpired, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.sessionExpired() }
        }

        // Already have a token from last time? Load the user's name.
        if isLoggedIn {
            Task { await loadMe() }
        }
    }

    func signUp(name: String, email: String, password: String, remember: Bool) {
        Task {
            do {
                let user = try await APIClient.shared.register(name: name, email: email, password: password)
                finishLogin(user, email: email, remember: remember)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func logIn(email: String, password: String, remember: Bool) {
        Task {
            do {
                let user = try await APIClient.shared.login(email: email, password: password)
                finishLogin(user, email: email, remember: remember)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func logOut() {
        isLoggedIn = false
        userName = ""
        userID = nil
        Task { await APIClient.shared.logout() }
    }

    /// Called after the user changes their name on the Profile screen.
    func updateUser(_ user: User) {
        userName = user.name
        userID = user.id
    }

    private func sessionExpired() {
        // Ignore the 401 from logging out with an already-expired token
        guard isLoggedIn else { return }
        isLoggedIn = false
        userName = ""
        userID = nil
        errorMessage = "Your session expired. Please log in again."
    }

    private func loadMe() async {
        // If the token expired (or the database was reset), the 401 posts
        // .sessionExpired and sessionExpired() logs out. Other errors (like the
        // server being off) keep you logged in; the screens show the error.
        if let user = try? await APIClient.shared.me() {
            updateUser(user)
        }
    }

    private func finishLogin(_ user: User, email: String, remember: Bool) {
        errorMessage = nil
        updateUser(user)
        if remember {
            UserDefaults.standard.set(email, forKey: "rememberedEmail")
        } else {
            UserDefaults.standard.removeObject(forKey: "rememberedEmail")
        }
        isLoggedIn = true
    }
}
