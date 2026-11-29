import SwiftUI
import Observation

/// Replace with the real users database when the backend exists.
@Observable
final class AuthManager {
    var isLoggedIn = false
    var userName = ""
    var errorMessage: String?

    private struct Account: Codable {
        var name: String
        var email: String
        var password: String
    }

    private let accountsKey = "foundit.accounts"
    private let sessionKey = "foundit.sessionEmail"

    var rememberedEmail: String {
        UserDefaults.standard.string(forKey: sessionKey) ?? ""
    }

    init() {
        // Auto-login if "Remember me" was checked last time
        if let email = UserDefaults.standard.string(forKey: sessionKey),
           let account = loadAccounts().first(where: { $0.email == email }) {
            userName = account.name
            isLoggedIn = true
        }
    }

    // MARK: - Public

    @discardableResult
    func signUp(name: String, email: String, password: String, remember: Bool) -> Bool {
        let cleanEmail = email.trimmingCharacters(in: .whitespaces).lowercased()
        let cleanName = name.trimmingCharacters(in: .whitespaces)

        guard !cleanName.isEmpty else { return fail("Please enter your name.") }
        guard isValidEmail(cleanEmail) else { return fail("Please enter a valid email.") }
        guard password.count >= 6 else { return fail("Password must be at least 6 characters.") }

        var accounts = loadAccounts()
        guard !accounts.contains(where: { $0.email == cleanEmail }) else {
            return fail("An account with that email already exists.")
        }

        accounts.append(Account(name: cleanName, email: cleanEmail, password: password))
        saveAccounts(accounts)
        finishLogin(name: cleanName, email: cleanEmail, remember: remember)
        return true
    }

    @discardableResult
    func logIn(email: String, password: String, remember: Bool) -> Bool {
        let cleanEmail = email.trimmingCharacters(in: .whitespaces).lowercased()

        guard isValidEmail(cleanEmail) else { return fail("Please enter a valid email.") }
        guard let account = loadAccounts().first(where: { $0.email == cleanEmail }),
              account.password == password else {
            return fail("Incorrect email or password.")
        }

        finishLogin(name: account.name, email: cleanEmail, remember: remember)
        return true
    }

    func logOut() {
        UserDefaults.standard.removeObject(forKey: sessionKey)
        userName = ""
        isLoggedIn = false
    }

    // MARK: - Private

    private func finishLogin(name: String, email: String, remember: Bool) {
        errorMessage = nil
        userName = name
        if remember {
            UserDefaults.standard.set(email, forKey: sessionKey)
        } else {
            UserDefaults.standard.removeObject(forKey: sessionKey)
        }
        isLoggedIn = true
    }

    private func fail(_ message: String) -> Bool {
        errorMessage = message
        return false
    }

    private func isValidEmail(_ email: String) -> Bool {
        email.contains("@") && email.contains(".") && !email.hasSuffix(".")
    }

    private func loadAccounts() -> [Account] {
        guard let data = UserDefaults.standard.data(forKey: accountsKey),
              let accounts = try? JSONDecoder().decode([Account].self, from: data) else { return [] }
        return accounts
    }

    private func saveAccounts(_ accounts: [Account]) {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: accountsKey)
        }
    }
}
