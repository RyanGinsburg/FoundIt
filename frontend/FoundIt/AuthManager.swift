import SwiftUI
import Observation

/// Login state for the whole app, backed by the real server.
/// Same names as before, so LoginView, HomeView, and DemoTabView don't need changes.
@Observable
final class AuthManager {
    var isLoggedIn = APIClient.shared.token != nil
    var userName = ""
    var errorMessage: String?

    var rememberedEmail: String {
        UserDefaults.standard.string(forKey: "rememberedEmail") ?? ""
    }

    init() {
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
        Task { await APIClient.shared.logout() }
    }

    private func loadMe() async {
        do {
            userName = try await APIClient.shared.me().name
        } catch {
            // Token expired or the database was reset: log in again
            APIClient.shared.token = nil
            isLoggedIn = false
        }
    }

    private func finishLogin(_ user: User, email: String, remember: Bool) {
        errorMessage = nil
        userName = user.name
        if remember {
            UserDefaults.standard.set(email, forKey: "rememberedEmail")
        } else {
            UserDefaults.standard.removeObject(forKey: "rememberedEmail")
        }
        isLoggedIn = true
    }
}
