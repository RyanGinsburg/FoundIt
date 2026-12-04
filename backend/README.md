# FoundIt Backend

FoundIt is a privacy-focused lost-and-found app for Cornell students. Users **can't browse other people's items**. Owners post lost reports with private details only they would know, finders post found reports, and the backend matches them automatically. An owner sees a text-only preview of each match and must claim it (locking in their original private details) before they can see the found item's description and photos.

All routes except register, login, and options need the header `Authorization: Bearer <session_token>`.

## Models

### User
- id, name, email (unique, must be @cornell.edu), password_hash, session_token, session_expiration, created_at
- One-to-many with Items, Claims, Messages, and Notifications

### Item
- id, user_id, title, description, category, location, item_date, created_at (original submission time), returned_at
- type: "lost" or "found"
- status: "active" or "returned"
- private_details (**lost only**, required, can never be edited, only visible to the owner)
- custody_type (**found only**): "desk", "keeping", or "left"
- desk_location (only when custody_type is "desk", from a fixed list)
- reminder_sent (whether a finder who is keeping the item has been reminded)
- Belongs to one User
- One-to-many with ItemPhotos, Claims (on a found item), and Matches

### ItemPhoto
- id, item_id, filename, created_at
- Belongs to one Item

### Match
- id, lost_item_id, found_item_id, score (0–100), created_at
- Belongs to one lost Item and one found Item (each pair is saved only once)

### Claim
- id, item_id (the found item), claimant_id, lost_item_id, created_at (claim time)
- ownership_details: locked copy of the lost report's private_details
- lost_report_submitted_at: locked copy of when the lost report was submitted
- status: "pending", "approved", "declined", "self_pickup", or "withdrawn"
- reference_code: short code to show at a desk
- Belongs to one found Item, one lost Item, and one User (the claimant)
- One-to-one with Conversation (created when the finder approves the claim)
- One user can claim a found item only once, even after withdrawing

### Conversation
- id, claim_id, created_at
- Belongs to one Claim; one-to-many with Messages

### Message
- id, conversation_id, sender_id, content, timestamp
- Belongs to one Conversation and one User (the sender)

### Notification
- id, user_id, type, text, item_id, claim_id, read, created_at
- type: new_match, claim_received, claim_approved, claim_declined, new_message, item_returned, keeping_reminder
- Belongs to one User, and optionally one Item and one Claim

## API (Endpoints)

### Options
- GET /api/options/ — Allowed categories, custody types, and desk locations

### Users
- POST /api/register/ — Create an account
- POST /api/login/ — Log in and get a session token
- POST /api/logout/ — Log out
- GET /api/users/me/ — Get your account
- PATCH /api/users/me/ — Change your name
- GET /api/users/me/items/ — Get your own lost and found reports (`?type=`, `?status=`)

### Items
- POST /api/items/ — Create a lost report (needs `private_details`) or a found report (needs `custody_type`, plus `desk_location` for desks). Matching runs right away.
- GET /api/items/\<id\>/ — Get one of **your own** items
- PATCH /api/items/\<id\>/ — Edit your item. `private_details` can't be changed; custody can only change before anyone claims it.
- DELETE /api/items/\<id\>/ — Delete your item
- POST /api/items/\<id\>/return/ — Mark your item returned (claimants are notified)

### Matches
- GET /api/items/\<id\>/matches/ — Possible matches for **your lost report**, best first. Text-only previews (no description or photos).

Saved matches survive report edits and expiration. Unclaimed matches are hidden
when their score is too low or the found report is returned or older than the
retention limit. Matches with an existing claim stay visible, including after
the lost report is marked recovered. A hidden match can reappear with the same
ID without sending another match notification. New claims still require both
reports to be active, within the retention limit, and above the match threshold.

### Claims
- POST /api/matches/\<id\>/claims/ — "This might be mine." Creates a claim with a locked copy of your private details. No body needed.
- GET /api/claims/\<id\>/ — Get a claim (claimant or finder only)
- GET /api/items/\<id\>/claims/ — All claims on your found item
- GET /api/claims/submitted/ — Claims you made
- GET /api/claims/received/ — Claims on your found items (`?status=`)
- PATCH /api/claims/\<id\>/ — Finder approves or declines (`{"status": "approved"}`). Only for items the finder is keeping.
- DELETE /api/claims/\<id\>/ — Withdraw your claim (kept as "withdrawn")

How a claim works depends on custody:
- **keeping**: claim is "pending" until the finder reviews it. Approving opens a conversation.
- **desk**: claim is "self_pickup". The owner gets pickup instructions and a reference code; ownership is checked in person at the desk.
- **left**: claim is "self_pickup". The owner sees where it was left. It may no longer be there.

### Photos
- POST /api/items/\<id\>/photos/ — Upload a photo to your item (multipart, field `photo`, up to 5)
- GET /api/photos/\<id\>/ — Get a photo file. Only the poster and people who claimed the item can see it.
- DELETE /api/items/\<id\>/photos/\<photo_id\>/ — Delete a photo

### Messages
- GET /api/conversations/ — Your conversations
- GET /api/conversations/\<id\>/messages/ — Messages in a conversation
- POST /api/conversations/\<id\>/messages/ — Send a message

### Notifications
- GET /api/notifications/ — Your inbox, newest first (`?unread=true`)
- POST /api/notifications/\<id\>/read/ — Mark one as read
- POST /api/notifications/read-all/ — Mark all as read

## Settings

These are app settings, not official Cornell policy:
- `LISTING_RETENTION_DAYS` (default 90): reports older than this aren't matched
- `KEEPING_REMINDER_DAYS` (default 7): when a finder keeping an item gets a reminder

## Running

From the repo root:

```
./backend/run.sh           # sets up venv on the first run, then starts on port 8000
```

Or by hand, from `backend/`:

```
python3 -m venv venv
venv/bin/pip install -r requirements.txt
venv/bin/python app.py                     # runs on port 8000
venv/bin/python -m unittest test_app -v    # tests
```
