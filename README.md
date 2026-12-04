# FoundIt

A privacy-first lost-and-found app for Cornell. Owners report lost items with private details only they would know, finders report found items, and the backend matches them. Nobody can browse found items: an owner claims a match, the finder checks their private details, and an approved claim opens a chat to arrange pickup.

- `backend/`: Flask + SQLite API. See [backend/README.md](backend/README.md) for every route.
- `frontend/`: SwiftUI iOS app. See [frontend/FRONTEND_TODO.md](frontend/FRONTEND_TODO.md) for which file does what.

## Run it

You need a Mac with Xcode and Python 3.

**1. Start the backend** (leave this Terminal window open):

```
./backend/run.sh
```

The first run takes a minute to install packages. It's ready when it says `Running on http://127.0.0.1:8000`.

**2. Run the app:**

```
open frontend/FoundIt.xcodeproj
```

In Xcode, pick an iPhone simulator at the top and press ▶ (`Cmd + R`).

**3. Sign up** with any `@cornell.edu` email (it doesn't have to be real) and a password of at least 8 characters.

## Try the whole flow

Use two accounts. To switch, go to **Profile → Log Out**.

1. **Account A** taps **I found something** (on a new account it's on Home; after that it's under the green **+ Report** button) and reports an item, for example "Blue water bottle", category Water Bottle, at "Olin Library", custody "I'm keeping it", with a photo.
2. **Account B** taps **I lost something** with the same title, category, and location, plus private details like "Bear sticker on the bottom". B's bell gets a green dot for the match. Open it and tap **This might be mine**.
3. **Account A** opens the claim (bell, or **Profile → Claims**), checks B's private details, and taps **Approve**, then **Message the owner**. The 📍 button sends a meeting spot.
4. **Account B** replies in **Chats**.
5. A taps **Mark as returned to owner** on the found report, and B taps **I got it back** on the lost report (both from the report's card on **Home**).

## Good to know

- **Start over:** stop the backend (`Ctrl + C`), delete `backend/instance/foundit.db`, and start it again. All accounts and reports are erased.
- **Real iPhone:** in `frontend/FoundIt/APIClient.swift`, change `baseURL` from `localhost` to your Mac's Wi-Fi IP (System Settings → Wi-Fi → Details), for example `http://192.168.1.23:8000`. The phone and Mac must be on the same Wi-Fi. You'll also need to pick your own Team under Signing & Capabilities in Xcode.
- **"Could not connect to the server"** in the app means the backend isn't running.
- **Backend tests:** `cd backend && venv/bin/python -m unittest test_app`
