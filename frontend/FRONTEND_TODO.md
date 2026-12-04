# FoundIt iOS: Screens and Status

## How it works

FoundIt matches people who lost something with people who found it. A finder reports a found item with a photo. An owner reports a lost item and adds **private details**: something only the real owner would know, like "bear sticker on the bottom." Private details can't be edited later. The backend automatically matches lost and found reports that look similar.

Nobody can browse found items. An owner only sees a match's title, category, location and date. To see the description and photo, they tap **"This might be mine,"** which sends their private details to the finder as a claim. The finder compares those details to the item and approves or declines. If they approve, a chat opens so the two can arrange a pickup.

## Status: done

Everything on the original list is built and connected to the backend.

| Screen | File | What it does |
|---|---|---|
| Tab bar | `MainTabView.swift` | Home, My Reports, Claims, Chats, Profile |
| Home | `HomeView.swift` | Lost Something / Found Something buttons, 4 most recent reports, notification bell with unread dot |
| Notifications | `HomeView.swift` (`HomeNotificationsSheet`) | Unread rows in bold, "Mark all read", tapping opens the chat, claim, or report |
| Report Lost / Found | `ReportForm.swift` | Lost: required private details with a confirmation. Found: custody, desk, up to 5 photos (resized before upload) |
| My Reports | `MyReportsView.swift` | All / Lost / Found filter and search |
| One report | `ReportDetail.swift` | Lost: matches with "This might be mine". Found: claims on it. Mark returned / "I got it back", Edit, Delete |
| Edit report | `EditReportView.swift` | Change fields, custody, and photos. Private details are locked |
| Claims | `ClaimsView.swift` | Claims on my found items and claims I made. Approve / Decline, Withdraw, pickup info and reference code, "Message the finder/owner" |
| Chats | `MessageView.swift` | Chat list; chat bubbles, refreshes every 5 seconds, 📍 button to send a meeting spot |
| Meeting spot | `CampusMapView.swift` | Opened from a chat: search a Cornell building and send it as a message |
| Profile | `AccountView.swift` | Name, email, report counts, list of your reports, Edit name, Log Out |

Shared pieces: `APIClient.swift` (every backend call and the data models), `AuthManager.swift` (login state; an expired login sends you back to the login screen), `StatusLabels.swift` (friendly status text and the Lost/Found badge).

## Ideas for later

- Push notifications instead of checking the bell
- Live chat updates instead of refreshing every 5 seconds
- App icon and a real logo (`LogoMark` in `Theme.swift` is a placeholder)
