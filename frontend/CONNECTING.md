# FoundIt iOS: Connecting to the Backend

> **Done.** Every screen now uses the real backend. See [FRONTEND_TODO.md](FRONTEND_TODO.md) for which file does what. This guide is kept as reference for running the backend and how the API calls work; file names below that changed: `DemoTabView` is now `MainTabView`, and `logInView.swift` and `ContentView.swift` were deleted.
**Contents**
1. [What we're building](#1-what-were-building)
2. [Setup (15 min)](#2-setup-15-min)
3. [Rules that shape the UI](#3-rules-that-shape-the-ui)
4. [What's already in the project](#4-whats-already-in-the-project)
5. [Step 0: networking (do this first)](#5-step-0-networking-do-this-first)
6. [Screens to build](#6-screens-to-build)
7. [Who does what](#7-who-does-what)
8. [Testing and the demo](#8-testing-and-the-demo)
9. [Troubleshooting](#9-troubleshooting)
10. [API cheat sheet](#10-api-cheat-sheet)
11. [Appendix: code to copy](#appendix-code-to-copy)

---

## 1. What we're building

FoundIt connects people who **found** something with people who **lost** it. Its distinctive feature: you can't browse found items, and you only see a found item's photo **after** you've described your item in a way you can't change.

### The demo story (build exactly this)

| Step | Who | What happens |
|---|---|---|
| 1 | Fiona and Owen | Both sign up with @cornell.edu emails |
| 2 | **Fiona** (finder) | Reports a found item: "Blue water bottle, Olin Library," **keeping it**, adds a photo |
| 3 | **Owen** (owner) | Reports a lost item: "Blue Hydro Flask, Olin Library," plus **private details**: *"Bear sticker on the bottom, dent near the lid"* |
| 4 | Owen | Opens his lost report and sees a **match**: text only, no photo |
| 5 | Owen | Taps **"This might be mine"**. His private details are locked into a claim, and **now** he can see the description and photo |
| 6 | **Fiona** | Sees Owen's claim with his locked details, compares them to the bottle, and taps **Approve** |
| 7 | Both | *(optional)* A chat opens so they can arrange a pickup |

Use one simulator and log out / log in to switch between Fiona and Owen.

---

## 2. Setup (15 min)

### Get the code
```bash
git checkout main
git pull
```

### Run the backend (on one laptop)
```bash
cd backend
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
python app.py              # runs on http://localhost:8000
```
Leave this terminal open. To check it's up, open http://localhost:8000/api/options/ in a browser; you should see JSON.

To **start over with an empty database**, stop the server, delete `backend/instance/foundit.db`, and start it again.

### Run the app
1. Open `frontend/FoundIt.xcodeproj` in Xcode.
2. Pick an iPhone simulator and press **Run** (⌘R).
3. **The simulator can reach `http://localhost:8000` directly.** On a real iPhone, see [Troubleshooting](#9-troubleshooting).

### Explore the API without the app (optional, useful)
Import `backend/postman_collection.json` into Postman and run it top to bottom. It runs the whole demo story, and you can see every request and response.

---

## 3. Rules that shape the UI

The server enforces these, so the app has to be designed around them:

| Rule | What it means for the app |
|---|---|
| **No browsing** | There's no "all items" feed. Users only see **their own reports**, **matches for their lost reports**, and **claims on items they found**. |
| **Private details can't be edited** | Report Lost needs a `private_details` field. Warn the user it can't be changed later. Encourage details **you couldn't see in a photo** (what's inside, lock screen, serial number). |
| **Text-only match preview** | A match shows title, category, location and date. **No description, no photo** until the owner claims it. |
| **Photo after claiming** | After "This might be mine," the claim response includes the description and photos. |
| **Photos need the login token** | **Don't use `AsyncImage`.** Use the `AuthImage` view from the appendix. |
| **Finder approves** | Only the finder can approve or decline, and they see the owner's locked `ownership_details`. |
| **Passwords: 8+ characters, @cornell.edu email** | Rosita's login screen says "At least 6 characters"; **change it to 8**. |

**For the demo, found items always use `custody_type: "keeping"`.** The server also supports `"desk"` and `"left"` (see [Stretch goals](#stretch-goals)), but they aren't needed for the demo. The server requires the field, so always send `"keeping"` even with no picker.

---

## 4. What's already in the project

All in `frontend/FoundIt/` (Xcode builds every file in this folder automatically):

| File | What it is | Status |
|---|---|---|
| `FoundItApp.swift` | App entry. Shows `LoginView` when logged out, `DemoTabView` when logged in. | ✅ Keep |
| `AuthLoginView.swift` | Rosita's login/sign-up screen (struct is `LoginView`) | ✅ UI done; works with the new `AuthManager` |
| `AuthManager.swift` | Login state. **Currently fake** (saves accounts on the phone). | 🔁 **Replace** with the appendix version |
| `HomeView.swift` | Rosita's home: greeting, Lost/Found buttons, recent grid | 🟡 Wire the buttons; swap the sample grid for your reports |
| `DemoTabView.swift` | Temporary tab bar (Home, Browse, Messages, Profile) | 🟡 Becomes the real tab bar (see below) |
| `Theme.swift` | Colors and `LogoMark` | ✅ Use everywhere |
| `logInView.swift`, `AccountView.swift`, `MessageView.swift`, `ContentView.swift` | Early drafts | ⚪ Unused; reuse ideas or ignore |

---

## 5. Step 0: networking (do this first)

Every screen depends on this, so **one person does it first, about 30 minutes.**

1. **Create `frontend/FoundIt/APIClient.swift`** and paste in the [APIClient code](#apiclientswift) from the appendix. It gives you:
   - `APIClient.shared`: one function per backend route (`login`, `createItem`, `matches`, `claim`, ...)
   - Swift models: `Item`, `Match`, `Claim`, `Message`, `Conversation`, `User`, ...
   - `AuthImage(path:)`: shows a server photo with the login token attached
   - Login token storage
2. **Replace everything in `AuthManager.swift`** with the [AuthManager code](#authmanagerswift). Same property names as Rosita's version, so `LoginView`, `HomeView` and `DemoTabView` work unchanged.
3. Change the password placeholder in `AuthLoginView.swift` from "At least 6 characters" to **"At least 8 characters"**.
4. Run the app, sign up with a @cornell.edu email, and check you land on the Home tab. Then log out (Profile tab) and log back in.

This code has been compiled against this project's settings and tested against the real server's responses.

### How to call the API from a view
```swift
struct MyReportsView: View {
    @State private var items: [Item] = []
    @State private var errorMessage: String?

    var body: some View {
        List(items) { item in
            Text(item.title)
        }
        .task {
            do {
                items = try await APIClient.shared.myItems()
            } catch {
                errorMessage = error.localizedDescription   // show this in the UI
            }
        }
    }
}
```
Errors from the server come back as readable messages (for example, "Incorrect email or password"), so you can show `error.localizedDescription` directly.

**JSON keys become camelCase in Swift:** `custody_type` → `custodyType`, `lost_item_id` → `lostItemId` (note: `Id`, not `ID`).

---

## 6. Screens to build

Suggested tabs (edit `DemoTabView`): **Home · My Reports · Claims · Messages (optional) · Profile**

### Core (needed for the demo)

#### ① Login / Sign up: ✅ done after Step 0
Nothing else to do once `AuthManager` is replaced.

#### ② Home
- **"Found Something"** opens Report Found (a sheet or navigation push).
- **"Lost Something"** opens Report Lost.
- Replace the hard-coded "Recent Founds" grid with the user's own reports (`APIClient.shared.myItems()`), or remove it.
- Remove the hard-coded "1,200+ items returned" banner and the red dot on the bell.

#### ③ Report Found
Form fields: **title, description, category picker, location, date picker, photo picker**.
```swift
let item = try await APIClient.shared.createItem(NewItem(
    title: title,
    description: description,
    category: category,            // one of the categories, e.g. "water_bottle"
    location: location,
    itemDate: dateString,          // "YYYY-MM-DD", see below
    type: "found",
    custodyType: "keeping"
))
if let jpeg { _ = try await APIClient.shared.uploadPhoto(itemID: item.id, jpegData: jpeg) }
```
- **Categories:** get them from `APIClient.shared.options().categories`, or hard-code: `electronics, clothing, keys, wallet, id_card, bag, books, jewelry, water_bottle, other`. To display them nicely: `category.replacingOccurrences(of: "_", with: " ").capitalized`.
- **Date to string:** `date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())` gives `"2026-11-19"`. The date can't be in the future.
- **Photo:** use `PhotosPicker` and convert to JPEG (the server accepts jpg/png/heic/webp up to 5 MB, so JPEG at 0.6 quality is safe):
  ```swift
  if let data = try await pickedPhoto.loadTransferable(type: Data.self),
     let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.6) { ... }
  ```
  (`import PhotosUI` at the top of the file.)
- **Done when:** after submitting, the item appears in My Reports with its photo.

#### ④ Report Lost
Form fields: **title, description, category, location, date, private details** (no photo).
```swift
let item = try await APIClient.shared.createItem(NewItem(
    title: title, description: description, category: category,
    location: location, itemDate: dateString, type: "lost",
    privateDetails: privateDetails
))
```
- Label the private details field clearly, e.g. **"Details only you would know"**, with a hint like *"What's inside? Lock screen? Serial number? A scratch underneath?"* and the warning **"You can't edit this later."**
- Matching runs automatically when the report is created. If a similar found item exists, the match is ready right away.
- **Done when:** the report appears in My Reports.

#### ⑤ My Reports → Matches
- **My Reports list:** `APIClient.shared.myItems()`. Show title, "Lost" or "Found" (`item.type`), and status.
- **Tap a lost report** to open its matches: `APIClient.shared.matches(lostItemID: item.id)`, best match first.
- Each match row shows `match.foundItem.title`, `.location`, `.itemDate`. **No photo** (there isn't one in a match).
- If `match.claimId != nil`, the owner already claimed it; show "Claimed" and open the claim instead.
- Empty state: *"No matches yet. We'll check every time something new is found."*
- **Tap a found report** (as the finder) to open its claims (screen ⑦).
- Use `.refreshable { }` so users can pull to refresh.
- **Done when:** Owen's lost report shows Fiona's water bottle as a match.

#### ⑥ Match detail → "This might be mine" → photo revealed
- **Before claiming:** show the text preview (title, category, location, date) and a big **"This might be mine"** button. Under it: *"Your private details will be locked and sent to the finder. You'll see the photo after this."*
- **On tap:** `let claim = try await APIClient.shared.claim(matchID: match.id)`
- **After claiming**, show:
  - photos: `ForEach(claim.item.photos ?? []) { AuthImage(path: $0.url).frame(height: 240).clipped() }`
  - `claim.item.description`
  - "Your locked details: `claim.ownershipDetails`"
  - status: `"pending"` = "Waiting for the finder," `"approved"` = "Approved! Message the finder," `"declined"` = "The finder declined."
  - `claim.pickup?.instructions` (the server writes this text for you)
- To reopen later, use `APIClient.shared.submittedClaims()` and find the claim by `match.claimId`.
- **Done when:** Owen taps the button and immediately sees the photo.

#### ⑦ Finder: claims → approve / decline
- List: `APIClient.shared.receivedClaims()`. Show `claim.item.title`, `claim.claimant?.name`, and `claim.status`.
- Detail: show **`claim.ownershipDetails`** prominently (it's what the finder compares to the real item), plus "Reported lost on `claim.lostReportSubmittedAt`".
- If `claim.status == "pending"`, show **Approve** and **Decline**:
  ```swift
  let updated = try await APIClient.shared.reviewClaim(id: claim.id, approve: true)
  // updated.conversationId is now set, so you can open chat
  ```
- Only one claim per item can be approved.
- **Done when:** Fiona approves Owen's claim and Owen's claim shows "Approved."

### Stretch goals

| # | Feature | How |
|---|---|---|
| ⑧ | **Chat** | `conversations()` for the list (show `otherUser.name`, `lastMessage?.content`); `messages(conversationID:)` and `sendMessage(conversationID:content:)` for the thread. Reload every few seconds or with pull-to-refresh. A chat only exists after a claim is approved. |
| ⑨ | **Inbox** | `notifications()` gives a list of `text` + `createdAt`. Use `type` to decide where tapping goes (`new_match` → item `itemId`, `claim_received` → claims, `claim_approved` → claim / chat). |
| ⑩ | **Desk / left custody** | Add a picker to Report Found: `custodyType` = `"keeping"`, `"desk"` (also send `deskLocation` from `options().deskLocations`) or `"left"`. Desk and left claims have status `"self_pickup"`: no approval; show `claim.pickup.instructions` (desk claims include a reference code). |
| ⑪ | **Profile** | `APIClient.shared.me()` gives name, email and counts. Log out with `auth.logOut()`. |

### Out of scope (don't build)
Editing or deleting reports, withdrawing claims, push notifications, browsing or searching, email verification.

---

## 7. Who does what

| Person | Tasks | Order |
|---|---|---|
| **A** | Step 0 (networking + AuthManager), ② Home, ⑪ Profile | **Step 0 first**, then share it with everyone |
| **B** | ③ Report Found, ④ Report Lost | Build the form layouts while A does Step 0, then connect them |
| **C** | ⑤ My Reports → Matches, ⑥ Claim, ⑦ Finder review | Layouts first, then connect them; ⑧ Chat if there's time |

**Avoid merge conflicts:** put each screen in **its own new file** (`ReportFoundView.swift`, `MatchesView.swift`, ...). Only one person edits `DemoTabView.swift` and `AuthManager.swift`. Commit and pull often. Never commit `xcuserdata/` changes.

---

## 8. Testing and the demo

### Test the full flow
1. Sign up as **Fiona** (`fiona@cornell.edu`) and report a found water bottle with a photo.
2. Log out. Sign up as **Owen** (`owen@cornell.edu`) and report a lost Hydro Flask at Olin with private details.
3. Owen: My Reports → his lost report → match → "This might be mine" → the photo appears.
4. Log out, log in as Fiona: Claims → Owen's claim → Approve.
5. Log in as Owen: the claim shows Approved (and chat, if built).

**Make matches happen:** use the **same category**, similar **title words**, similar **location** (for example, "Olin Library" for both), and dates within a few days. A match needs a score of 45 out of 100; the same category alone isn't enough.

### Demo day checklist
- [ ] Delete `backend/instance/foundit.db` for a clean start, then start the server.
- [ ] Turn the laptop's sleep off; keep the server terminal open.
- [ ] Rehearse the full flow at least twice.
- [ ] Use a real-looking photo of a water bottle (put it in the simulator's Photos by dragging it in).
- [ ] Backup plan: if the app breaks, run the Postman collection to show the backend working.

---

## 9. Troubleshooting

| Problem | Fix |
|---|---|
| **"Could not connect to the server"** | Is `python app.py` running? Open http://localhost:8000/api/options/ in a browser to check. |
| **"App Transport Security has blocked a cleartext HTTP load"** | Target **FoundIt → Info** tab → add **App Transport Security Settings** → inside it add **Allow Arbitrary Loads = YES**. (Fine for a hackathon; not for the App Store.) |
| **Running on a real iPhone** | The phone can't use `localhost`. Find your Mac's IP (System Settings → Wi-Fi → Details), set `APIConfig.baseURL = "http://<that IP>:8000"`, and keep both on the same Wi-Fi. You'll likely need the ATS fix above too. |
| **"Unauthorized"** | Not logged in, or the token is from an old database. Log out and log in again. |
| **Logged in but everything fails after resetting the database** | The saved token belongs to the deleted database. Log out and sign up again (`AuthManager` also does this automatically on launch). |
| **No matches showing** | See "Make matches happen" above. Matches never show for your own items, so use two different accounts. |
| **Photo shows a spinner forever** | Use `AuthImage`, not `AsyncImage`. The owner only sees the photo **after** claiming. |
| **"Please use a @cornell.edu email" / "Password must be at least 8 characters"** | Server rules, as the messages say. |
| **Decoding error** | Model property names must be camelCase versions of the JSON keys (`lostItemId`, not `lostItemID`). Compare with the [cheat sheet](#10-api-cheat-sheet). |

---

## 10. API cheat sheet

Every response is `{"success": true, "data": ...}` or `{"success": false, "error": "message"}`. `APIClient` unwraps this for you. All routes except register, login and options need the login token (`APIClient` adds it).

| Screen | Method | Route | `APIClient` function |
|---|---|---|---|
| Sign up | POST | `/api/register/` | `register(name:email:password:)` |
| Log in | POST | `/api/login/` | `login(email:password:)` |
| Log out | POST | `/api/logout/` | `logout()` |
| Profile | GET | `/api/users/me/` | `me()` |
| My Reports | GET | `/api/users/me/items/` | `myItems()` |
| Report Lost / Found | POST | `/api/items/` | `createItem(_:)` |
| Add photo | POST | `/api/items/<id>/photos/` | `uploadPhoto(itemID:jpegData:)` |
| Show photo | GET | `/api/photos/<id>/` | `AuthImage(path: photo.url)` |
| Matches | GET | `/api/items/<lost id>/matches/` | `matches(lostItemID:)` |
| "This might be mine" | POST | `/api/matches/<id>/claims/` | `claim(matchID:)` |
| My claims (owner) | GET | `/api/claims/submitted/` | `submittedClaims()` |
| Claims on my items (finder) | GET | `/api/claims/received/` | `receivedClaims()` |
| Approve / decline | PATCH | `/api/claims/<id>/` | `reviewClaim(id:approve:)` |
| Chats | GET | `/api/conversations/` | `conversations()` |
| Messages | GET / POST | `/api/conversations/<id>/messages/` | `messages(conversationID:)`, `sendMessage(conversationID:content:)` |
| Inbox | GET | `/api/notifications/` | `notifications()` |
| Pickers | GET | `/api/options/` | `options()` |

Full backend docs: [`backend/README.md`](../backend/README.md).

### Example: a match (what Owen sees before claiming)
```json
{
  "id": 1,
  "lost_item_id": 2,
  "score": 77.1,
  "claim_id": null,
  "found_item": {
    "id": 1,
    "title": "Blue water bottle",
    "category": "water_bottle",
    "location": "Olin Library 2nd floor",
    "item_date": "2026-11-19",
    "custody_type": "keeping",
    "desk_location": null,
    "created_at": "2026-11-29T23:45:59Z"
  }
}
```

### Example: a claim, owner's view (right after "This might be mine")
```json
{
  "id": 1,
  "status": "pending",
  "custody_type": "keeping",
  "reference_code": "EBAA8F",
  "ownership_details": "Bear sticker on the bottom, dent near the lid",
  "lost_report_submitted_at": "2026-11-29T23:45:59Z",
  "conversation_id": null,
  "lost_item_id": 2,
  "item": {
    "id": 1,
    "title": "Blue water bottle",
    "description": "Hydro Flask, blue, has stickers",
    "category": "water_bottle",
    "location": "Olin Library 2nd floor",
    "item_date": "2026-11-19",
    "status": "active",
    "photos": [{ "id": 1, "url": "/api/photos/1/" }]
  },
  "pickup": {
    "custody_type": "keeping",
    "location": "Olin Library 2nd floor",
    "desk_location": null,
    "reference_code": "EBAA8F",
    "instructions": "The finder is holding this item and will review your claim. If they approve it, a conversation opens so you can arrange a pickup."
  }
}
```

### Example: a claim, finder's view (`receivedClaims()`)
```json
{
  "id": 1,
  "status": "pending",
  "custody_type": "keeping",
  "ownership_details": "Bear sticker on the bottom, dent near the lid",
  "lost_report_submitted_at": "2026-11-29T23:45:59Z",
  "claimant": { "id": 2, "name": "Owen Owner" },
  "item": { "id": 1, "title": "Blue water bottle", "category": "water_bottle", "status": "active", "type": "found" },
  "conversation_id": null
}
```

---

## Appendix: code to copy

### APIClient.swift
Create `frontend/FoundIt/APIClient.swift` with exactly this:

```swift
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
        let (data, _) = try await URLSession.shared.data(for: req)
        let envelope = try decoder.decode(Envelope<T>.self, from: data)
        if envelope.success, let value = envelope.data {
            return value
        }
        throw APIError(message: envelope.error ?? "Something went wrong")
    }

    /// Uploads a JPEG to an item (multipart/form-data, field name "photo").
    func uploadPhoto(itemID: Int, jpegData: Data) async throws -> Photo {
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
    let read: Bool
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

private struct Empty: Codable {}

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

    func createItem(_ item: NewItem) async throws -> Item {
        try await request("POST", "/api/items/", body: item)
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

    func reviewClaim(id: Int, approve: Bool) async throws -> Claim {
        try await request("PATCH", "/api/claims/\(id)/", body: ["status": approve ? "approved" : "declined"])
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

    func notifications() async throws -> [AppNotification] {
        try await request("GET", "/api/notifications/")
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
```

### AuthManager.swift
Replace **everything** in `frontend/FoundIt/AuthManager.swift` with this:

```swift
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
```
