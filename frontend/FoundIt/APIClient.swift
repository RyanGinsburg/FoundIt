import SwiftUI
import UIKit

// MARK: - Config

enum APIConfig {
    // Simulator: localhost works.
    // Real iPhone: use your Mac's Wi-Fi IP, e.g. "http://192.168.1.23:8000"
    static let baseURL = "http://localhost:8000"
}

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Every JSON response looks like {"success": true, "data": ...}
/// or {"success": false, "error": "..."}.
private struct Envelope<T: Decodable>: Decodable {
    let success: Bool
    let data: T?
    let error: String?
}

// MARK: - Client

final class APIClient {
    static let shared = APIClient()

    /// Saved login token. nil means logged out.
    var token: String? {
        get { UserDefaults.standard.string(forKey: "sessionToken") }
        set { UserDefaults.standard.set(newValue, forKey: "sessionToken") }
    }

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase   // "custody_type" -> custodyType
        return d
    }()

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase     // itemDate -> "item_date"
        return e
    }()

    private func makeRequest(_ method: String, _ path: String) -> URLRequest {
        var req = URLRequest(url: URL(string: APIConfig.baseURL + path)!)
        req.httpMethod = method
        if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    /// Sends a JSON request and returns the decoded "data" field.
    func request<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil) async throws -> T {
        var req = makeRequest(method, path)
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try encoder.encode(body)
        }
        return try await send(req)
    }

    private func send<T: Decodable>(_ req: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        // A 401 on a request that sent a token means the login expired (or the
        // database was reset). Login's own 401 ("Incorrect email or password")
        // sends no token, so it falls through and shows the server's message.
        if status == 401, req.value(forHTTPHeaderField: "Authorization") != nil {
            token = nil
            NotificationCenter.default.post(name: .sessionExpired, object: nil)
            throw APIError(message: "Your session expired. Please log in again.")
        }

        let envelope: Envelope<T>
        do {
            envelope = try decoder.decode(Envelope<T>.self, from: data)
        } catch {
            #if DEBUG
            print("Couldn't decode \(req.httpMethod ?? "") \(req.url?.path ?? ""):", error)
            #endif
            throw APIError(message: status >= 500 ? "Server error (\(status))" : "Unexpected server response")
        }
        if envelope.success, let value = envelope.data {
            return value
        }
        throw APIError(message: envelope.error ?? "Something went wrong")
    }

    /// Shrinks a photo so its longest side is at most 1600 px and re-encodes it
    /// as JPEG. Full-size iPhone photos can be over the server's 5 MB limit.
    static func jpegForUpload(_ imageData: Data) -> Data? {
        guard let image = UIImage(data: imageData) else { return nil }
        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.7)
    }

    /// Uploads a photo to an item (multipart/form-data, field name "photo").
    /// Pass the raw picker data: it's resized and converted to JPEG here.
    func uploadPhoto(itemID: Int, imageData: Data) async throws -> Photo {
        guard let jpegData = Self.jpegForUpload(imageData) else {
            throw APIError(message: "Unable to read photo")
        }
        let boundary = UUID().uuidString
        var req = makeRequest("POST", "/api/items/\(itemID)/photos/")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"photo\"; filename=\"photo.jpg\"\r\n".utf8))
        body.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpegData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body
        return try await send(req)
    }

    /// Loads a photo. Photos need the login token, so AsyncImage can't be used.
    func loadImage(_ path: String) async throws -> UIImage {
        let req = makeRequest("GET", path)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else {
            throw APIError(message: "Couldn't load photo")
        }
        return image
    }
}

// MARK: - Models (property names are camelCase versions of the JSON keys)

struct User: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let email: String?          // only on your own account
    let lostCount: Int?         // these three are only on your own account
    let foundCount: Int?
    let returnedCount: Int?
}

struct AuthResponse: Codable {
    let sessionToken: String
    let user: User
}

struct Photo: Codable, Identifiable, Hashable {
    let id: Int
    let url: String             // e.g. "/api/photos/1/" -> load with AuthImage
}

/// One struct for every version of an item the server sends.
/// Fields the server leaves out for a given screen are nil.
struct Item: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let category: String
    let location: String?
    let itemDate: String?       // "2026-11-19"
    let type: String?           // "lost" or "found"
    let status: String?         // "active" or "returned"
    let description: String?
    let privateDetails: String? // only on your own lost reports
    let custodyType: String?    // "keeping", "desk", "left" (found items)
    let deskLocation: String?
    let createdAt: String?
    let returnedAt: String?
    let photos: [Photo]?
    let user: User?
}

struct Match: Codable, Identifiable, Hashable {
    let id: Int
    let lostItemId: Int
    let score: Double
    let foundItem: Item         // text-only preview: no description, no photos
    let claimId: Int?           // set once you've claimed it
}

struct Pickup: Codable, Hashable {
    let custodyType: String?
    let location: String?
    let deskLocation: String?
    let referenceCode: String
    let instructions: String
}

struct Claim: Codable, Identifiable, Hashable {
    let id: Int
    let status: String          // "pending", "approved", "declined", "self_pickup", "withdrawn"
    let custodyType: String?
    let referenceCode: String
    let ownershipDetails: String?
    let lostReportSubmittedAt: String
    let createdAt: String
    let conversationId: Int?
    let item: Item
    let pickup: Pickup?         // owner's view only
    let claimant: User?         // finder's view only
}

struct Message: Codable, Identifiable, Hashable {
    let id: Int
    let conversationId: Int
    let sender: User
    let content: String
    let timestamp: String
}

struct Conversation: Codable, Identifiable, Hashable {
    let id: Int
    let claimId: Int
    let item: Item
    let otherUser: User
    let lastMessage: Message?
}

struct AppNotification: Codable, Identifiable, Hashable {
    let id: Int
    let type: String
    let text: String
    let itemId: Int?
    let claimId: Int?
    let conversationId: Int?
    var read: Bool
    let createdAt: String
}

struct Options: Codable {
    let categories: [String]
    let custodyTypes: [String]
    let deskLocations: [String]
}

/// Body for creating a lost or found report. nil fields are left out of the JSON.
struct NewItem: Encodable {
    var title: String
    var description: String
    var category: String
    var location: String
    var itemDate: String        // "YYYY-MM-DD"
    var type: String            // "lost" or "found"
    var privateDetails: String? = nil   // required for lost
    var custodyType: String? = nil      // required for found: "keeping"
    var deskLocation: String? = nil     // only when custodyType == "desk"
}

/// Body for editing a report. Only the non-nil fields are sent, so the server
/// only changes what the user edited. private_details can never be edited.
struct ItemUpdate: Encodable {
    var title: String? = nil
    var description: String? = nil
    var category: String? = nil
    var location: String? = nil
    var itemDate: String? = nil
    var custodyType: String? = nil
    var deskLocation: String? = nil
}

/// The server's date format for item_date: "2026-11-19".
enum APIDate {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(from date: Date) -> String { formatter.string(from: date) }
    static func date(from string: String?) -> Date? { string.flatMap(formatter.date(from:)) }
}

extension Notification.Name {
    /// Posted when the server rejects the saved login token.
    static let sessionExpired = Notification.Name("sessionExpired")
    /// Posted after something changes a tab badge (a chat was read, a claim reviewed).
    static let badgesChanged = Notification.Name("badgesChanged")
}

// MARK: - Endpoints

extension APIClient {
    func register(name: String, email: String, password: String) async throws -> User {
        let response: AuthResponse = try await request("POST", "/api/register/",
            body: ["name": name, "email": email, "password": password])
        token = response.sessionToken
        return response.user
    }

    func login(email: String, password: String) async throws -> User {
        let response: AuthResponse = try await request("POST", "/api/login/",
            body: ["email": email, "password": password])
        token = response.sessionToken
        return response.user
    }

    func logout() async {
        let _: [String: String]? = try? await request("POST", "/api/logout/")
        token = nil
    }

    func me() async throws -> User {
        try await request("GET", "/api/users/me/")
    }

    func myItems() async throws -> [Item] {
        try await request("GET", "/api/users/me/items/")
    }

    func updateName(_ name: String) async throws -> User {
        try await request("PATCH", "/api/users/me/", body: ["name": name])
    }

    func createItem(_ item: NewItem) async throws -> Item {
        try await request("POST", "/api/items/", body: item)
    }

    func getItem(id: Int) async throws -> Item {
        try await request("GET", "/api/items/\(id)/")
    }

    func updateItem(id: Int, _ changes: ItemUpdate) async throws -> Item {
        try await request("PATCH", "/api/items/\(id)/", body: changes)
    }

    /// Also deletes the report's photos, matches, and (for found items) its claims and chats.
    func deleteItem(id: Int) async throws {
        let _: Item = try await request("DELETE", "/api/items/\(id)/")
    }

    /// Found report: handed back to the owner. Lost report: the owner got it back.
    func markReturned(id: Int) async throws -> Item {
        try await request("POST", "/api/items/\(id)/return/")
    }

    func deletePhoto(itemID: Int, photoID: Int) async throws {
        let _: Photo = try await request("DELETE", "/api/items/\(itemID)/photos/\(photoID)/")
    }

    func matches(lostItemID: Int) async throws -> [Match] {
        try await request("GET", "/api/items/\(lostItemID)/matches/")
    }

    /// "This might be mine"
    func claim(matchID: Int) async throws -> Claim {
        try await request("POST", "/api/matches/\(matchID)/claims/")
    }

    func submittedClaims() async throws -> [Claim] {
        try await request("GET", "/api/claims/submitted/")
    }

    func receivedClaims() async throws -> [Claim] {
        try await request("GET", "/api/claims/received/")
    }

    /// Claims on one of my found items.
    func itemClaims(itemID: Int) async throws -> [Claim] {
        try await request("GET", "/api/items/\(itemID)/claims/")
    }

    func getClaim(id: Int) async throws -> Claim {
        try await request("GET", "/api/claims/\(id)/")
    }

    func reviewClaim(id: Int, approve: Bool) async throws -> Claim {
        try await request("PATCH", "/api/claims/\(id)/", body: ["status": approve ? "approved" : "declined"])
    }

    /// Only works while the claim is pending or self_pickup.
    func withdrawClaim(id: Int) async throws -> Claim {
        try await request("DELETE", "/api/claims/\(id)/")
    }

    func conversations() async throws -> [Conversation] {
        try await request("GET", "/api/conversations/")
    }

    func messages(conversationID: Int) async throws -> [Message] {
        try await request("GET", "/api/conversations/\(conversationID)/messages/")
    }

    func sendMessage(conversationID: Int, content: String) async throws -> Message {
        try await request("POST", "/api/conversations/\(conversationID)/messages/", body: ["content": content])
    }

    func notifications(unreadOnly: Bool = false) async throws -> [AppNotification] {
        try await request("GET", unreadOnly ? "/api/notifications/?unread=true" : "/api/notifications/")
    }

    func markNotificationRead(id: Int) async throws {
        let _: AppNotification = try await request("POST", "/api/notifications/\(id)/read/")
    }

    func markAllNotificationsRead() async throws {
        let _: [String: String] = try await request("POST", "/api/notifications/read-all/")
    }

    func options() async throws -> Options {
        try await request("GET", "/api/options/")
    }
}

// MARK: - Photo view

/// Use instead of AsyncImage for any photo from the server.
struct AuthImage: View {
    let path: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ProgressView()
            }
        }
        .task(id: path) {
            image = try? await APIClient.shared.loadImage(path)
        }
    }
}
