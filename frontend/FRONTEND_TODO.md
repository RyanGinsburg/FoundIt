# FoundIt iOS: What's Left to Build

## How it works

FoundIt matches people who lost something with people who found it. A finder reports a found item with a photo. An owner reports a lost item and adds **private details**: something only the real owner would know, like "bear sticker on the bottom." Private details can't be edited later. The backend automatically matches lost and found reports that look similar.

Nobody can browse found items. An owner only sees a match's title, category, location and date. To see the description and photo, they tap **"This might be mine,"** which sends their private details to the finder as a claim. The finder compares those details to the item and approves or declines. If they approve, a chat opens so the two can arrange a pickup.

## What needs to be done

1. **Edit `AuthLoginView.swift`:** change the password hint from "At least 6 characters" to "At least 8 characters." Emails must end in @cornell.edu.
2. **Edit `DemoTabView.swift`:** rename it `MainTabView` and use these tabs: Home, My Reports, Claims, Messages, Profile. Remove the Browse tab, because users can't browse items.
3. **Edit `HomeView.swift`:** make "Found Something" open Report Found and "Lost Something" open Report Lost. Replace the "Recent Founds" grid with the user's own recent reports, and remove the "1,200+ items returned" banner.
4. **Create `ReportFoundView.swift`:** a form with title, category picker, description, location, date found, and up to 5 photos.
5. **Create `ReportLostView.swift`:** the same form without photos, plus a required **private details** field. Warn the user that it can't be edited later, and ask them to confirm before submitting.
6. **Create `MyReportsView.swift`:** a list of the user's own lost and found reports, each showing title, Lost or Found, location, date and status.
7. **Create `LostReportView.swift`:** shows one lost report, its private details, and its matches. Matches show title, category, location and date only, **no photo or description**.
8. **Create `MatchView.swift`:** shows a match's preview, a locked photo placeholder, and a **"This might be mine"** button with a confirmation.
9. **Create `MyClaimView.swift`:** after claiming, shows the item's photo and description, the owner's locked private details, and the claim status (Waiting for finder, Approved, Declined). If approved, shows a "Message the finder" button.
10. **Create `FoundReportView.swift`:** shows one found report with its photos, and a list of claims on it.
11. **Create `ClaimsView.swift`:** a tab with two lists: claims on items I found, and claims I made.
12. **Create `ReviewClaimView.swift`:** shows the claimant's name and private details in large text, with **Approve** and **Decline** buttons.
13. **Edit `MessageView.swift`:** a list of chats (other person's name, item, last message), and a chat screen with message bubbles and a text box.
14. **Edit the notifications sheet in `HomeView.swift`:** a list of notifications like "New possible match for your lost report."
15. **Edit `AccountView.swift`:** shows name, email, counts of lost, found and returned items, and a Log Out button.
16. **Delete `logInView.swift` and `ContentView.swift`:** these are unused early drafts.

Put each new screen in its own file to avoid merge conflicts, and use the colors in `Theme.swift`.
