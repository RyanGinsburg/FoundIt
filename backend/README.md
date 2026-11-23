# FoundIt Backend

FoundIt is a lost-and-found app for Cornell students. Users can report lost and found items, claim found items, and message the finder once a claim is approved.

## Models

### User
- id
- name
- email (unique, must be a @cornell.edu email)
- password_hash
- session_token
- session_expiration
- created_at
- One-to-many relationship with Items
- One-to-many relationship with Claims
- One-to-many relationship with Messages

### Item
- id
- user_id
- title
- description
- category
- location
- item_date
- type ("lost" or "found")
- status ("active" or "returned")
- verification_question
- verification_answer (only shown to the user who posted the item)
- created_at
- returned_at
- Belongs to one User
- One-to-many relationship with Claims
- One-to-many relationship with ItemPhotos

### ItemPhoto
- id
- item_id
- filename
- created_at
- Belongs to one Item

### Claim
- id
- item_id
- claimant_id
- answer
- status ("pending", "approved", or "declined")
- created_at
- Belongs to one Item
- Belongs to one User (the claimant)
- One-to-one relationship with Conversation (created when the claim is approved)

### Conversation
- id
- claim_id
- created_at
- Belongs to one Claim
- One-to-many relationship with Messages

### Message
- id
- conversation_id
- sender_id
- content
- timestamp
- Belongs to one Conversation
- Belongs to one User (the sender)

## API (Endpoints)

### Users
- POST /api/register/ — Create an account
- POST /api/login/ — Log in and get a session token
- POST /api/logout/ — Log out
- GET /api/users/me/ — Get the current user's account
- PATCH /api/users/me/ — Update the current user's name
- GET /api/users/me/items/ — Get the current user's lost and found items

### Items
- GET /api/items/ — Get all active found items (can filter by type, status, category, location, or search with q)
- GET /api/items/<id>/ — Get an item by ID
- POST /api/items/ — Create a new lost or found item
- PATCH /api/items/<id>/ — Update an item
- DELETE /api/items/<id>/ — Delete an item
- POST /api/items/<id>/return/ — Mark an item as returned

### Photos
- POST /api/items/<id>/photos/ — Upload a photo for an item (up to 5)
- DELETE /api/items/<id>/photos/<photo_id>/ — Delete a photo
- GET /uploads/<filename> — Get a photo file

### Matching
- GET /api/items/<id>/matches/ — Get possible matches for an item, ranked by similarity score

### Claims
- POST /api/items/<id>/claims/ — Submit a claim
- GET /api/items/<id>/claims/ — Get all claims on an item (finder only)
- GET /api/claims/submitted/ — Get claims the current user submitted
- GET /api/claims/received/ — Get claims on the current user's items
- PATCH /api/claims/<id>/ — Approve or decline a claim
- DELETE /api/claims/<id>/ — Withdraw a pending claim

### Messages
- GET /api/conversations/ — Get the current user's conversations
- GET /api/conversations/<id>/messages/ — Get messages in a conversation
- POST /api/conversations/<id>/messages/ — Send a message
