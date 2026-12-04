# FoundIt iOS: Screens and Status

## How it works

FoundIt matches people who lost something with people who found it. A finder reports a found item with a photo. An owner reports a lost item and adds **private details**: something only the real owner would know, like "bear sticker on the bottom." Private details can't be edited later. The backend automatically matches lost and found reports that look similar.

Nobody can browse found items. An owner only sees a match's title, category, location and date. To see the description and photo, they tap **"This might be mine,"** which sends their private details to the finder as a claim. The finder compares those details to the item and approves or declines. If they approve, a chat opens so the two can arrange a pickup.

## Status: done

Everything on the original list is built and connected to the backend.

| Screen | File | What it does |
|---|---|---|
| Tab bar | `MainTabView.swift` | Home, Map, Chats, Profile. Chats shows a badge for unread chats, Profile for claims to review |
| Home | `HomeView.swift` | Your own reports as photo cards with FOUND/LOST badges and claim counts, search, All / Found / Lost / Active chips, a floating **+ Report** button, and the notification bell |
| Notifications | `HomeView.swift` (`HomeNotificationsSheet`) | Unread rows in bold, "Mark all read", tapping opens the chat, claim, or report |
| Report Lost / Found | `ReportForm.swift` | Lost: required private details with a confirmation. Found: custody, desk, up to 5 photos (resized before upload) |
| One report | `ReportDetail.swift` | Lost: matches with "This might be mine". Found: claims on it. Mark returned / "I got it back", Edit, Delete |
| Edit report | `EditReportView.swift` | Change fields, custody, and photos. Private details are locked |
| Claims | `ClaimsView.swift` (opened from Profile → Claims) | Claims on my found items and claims I made. Approve / Decline, Withdraw, pickup info and reference code, "Message the finder/owner" |
| Chats | `MessageView.swift` | Chat list with unread dots; chat bubbles, refreshes every 5 seconds, 📍 button to send a meeting spot |
| Map | `CampusMapView.swift` | Map tab: search Cornell buildings and get walking directions. From a chat's 📍 button: send the building as a meeting spot |
| Profile | `AccountView.swift` | Name, email, report counts, Claims (with a "to review" count), list of your reports, Edit name, Log Out |

Shared pieces: `APIClient.swift` (every backend call and the data models), `AuthManager.swift` (login state; an expired login sends you back to the login screen), `StatusLabels.swift` (friendly status text and the FOUND/LOST badge), `Theme.swift` (colors and the shared button, chip, and search styles).

## Look

The app is dark-only, following the hi-fi Figma design. Colors live in `Theme.swift`:

| Name | Color | Used for |
|---|---|---|
| `Theme.background` | `#000000` | Screen background |
| `Theme.primary` | `#7ADB95` green | Main buttons, selected tab, links, FOUND badge (black text on top) |
| `Theme.control` | `#414141` | Search bar, unselected chips, text fields |
| `Theme.surface` | `#1C1C1E` | Cards and list rows |
| `Theme.lostBadge` | `#5A5B55` | LOST badge |
| `Theme.accent` | `#F5A05A` orange | Things that need attention, like claims to review |

Use `PrimaryButtonStyle` / `SecondaryButtonStyle` for buttons, `Chip` for filters, and `SearchField` for search bars, so new screens match.

## Ideas for later

- Push notifications instead of checking the bell
- Live chat updates instead of refreshing every 5 seconds
- App icon and a real logo (`LogoMark` in `Theme.swift` is a placeholder)
