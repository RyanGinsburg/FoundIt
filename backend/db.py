import datetime
import secrets

from flask_sqlalchemy import SQLAlchemy #type: ignore

db = SQLAlchemy()

# Allowed values for item fields. Edit CATEGORIES if the designers want different ones.
CATEGORIES = [
    "electronics",
    "clothing",
    "keys",
    "wallet",
    "id_card",
    "bag",
    "books",
    "jewelry",
    "water_bottle",
    "other",
]
ITEM_TYPES = ["lost", "found"]

# Where a found item is right now:
#   desk    - dropped off at a lost-and-found desk (see DESK_LOCATIONS)
#   keeping - the finder is holding it
#   left    - the finder left it where they found it
CUSTODY_TYPES = ["desk", "keeping", "left"]

# Desks a finder can pick when they drop an item off. This is a simple starter
# list for the demo; FoundIt is not officially connected to any of these desks.
DESK_LOCATIONS = [
    "Barton Hall Lost & Found",
    "Olin Library",
    "Uris Library",
    "Mann Library",
    "Willard Straight Hall",
    "Duffield Hall",
]


def utc_now():
    """
    Returns the current time in UTC. SQLite has no time zones,
    so every timestamp is stored as UTC.
    """
    return datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)


def format_time(time):
    """
    Turns a stored UTC datetime into an ISO 8601 string, like "2026-11-22T20:15:03Z".
    Swift's ISO8601DateFormatter can read this format directly.
    """
    if time is None:
        return None
    return time.replace(microsecond=0).isoformat() + "Z"


def new_reference_code():
    """
    Short code an owner can show at a desk, like "A1B2C3".
    """
    return secrets.token_hex(3).upper()


class User(db.Model):
    """
    User model. One user has many items, claims, messages, and notifications.
    """

    __tablename__ = "users"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    name = db.Column(db.String, nullable=False)
    email = db.Column(db.String, nullable=False, unique=True)
    # Only the hash is stored, never the plaintext password
    password_hash = db.Column(db.String, nullable=False)
    # Login token the app sends back in the Authorization header
    session_token = db.Column(db.String, nullable=True, unique=True)
    session_expiration = db.Column(db.DateTime, nullable=True)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)

    items = db.relationship("Item", back_populates="user", cascade="delete")
    claims = db.relationship("Claim", back_populates="claimant", cascade="delete")
    messages = db.relationship("Message", back_populates="sender", cascade="delete")
    notifications = db.relationship("Notification", back_populates="user", cascade="delete")

    def serialize(self):
        """
        Serializes the logged-in user's own account.
        Never includes the password hash or session token.
        """
        lost_count = 0
        found_count = 0
        returned_count = 0
        for item in self.items:
            if item.type == "lost":
                lost_count += 1
            else:
                found_count += 1
            if item.status == "returned":
                returned_count += 1

        return {
            "id": self.id,
            "name": self.name,
            "email": self.email,
            "lost_count": lost_count,
            "found_count": found_count,
            "returned_count": returned_count,
            "created_at": format_time(self.created_at),
        }

    def simple_serialize(self):
        """
        Public view of a user, used when nesting inside other objects.
        Email is left out so it is not shown to strangers.
        """
        return {
            "id": self.id,
            "name": self.name,
        }


class Item(db.Model):
    """
    Item model. Used for both lost reports and found reports (see the type column).
    Nobody can browse items: only the person who posted an item can see all of it.
    """

    __tablename__ = "items"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), nullable=False)
    title = db.Column(db.String, nullable=False)
    description = db.Column(db.String, nullable=False)
    category = db.Column(db.String, nullable=False)
    location = db.Column(db.String, nullable=False)  # where it was lost / found
    item_date = db.Column(db.Date, nullable=False)
    type = db.Column(db.String, nullable=False)  # "lost" or "found"
    status = db.Column(db.String, nullable=False, default="active")  # "active" or "returned"
    # When the report was first submitted. Never changes.
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)
    returned_at = db.Column(db.DateTime, nullable=True)

    # LOST reports only. Details only the real owner would know (stickers,
    # scratches, serial number...). Set once when the report is created and
    # can never be edited.
    private_details = db.Column(db.String, nullable=True)

    # FOUND reports only. Where the item is now (see CUSTODY_TYPES).
    custody_type = db.Column(db.String, nullable=True)
    desk_location = db.Column(db.String, nullable=True)  # only when custody_type is "desk"
    # True once the finder has been reminded that they're still holding the item
    reminder_sent = db.Column(db.Boolean, nullable=False, default=False)

    user = db.relationship("User", back_populates="items")
    photos = db.relationship("ItemPhoto", back_populates="item", cascade="delete")
    # Claims on this found item
    claims = db.relationship(
        "Claim", foreign_keys="Claim.item_id", back_populates="item", cascade="delete"
    )
    # Claims made using this lost report. They are kept (not deleted) if the
    # lost report is deleted, so a claim's locked snapshot can't be erased.
    claims_from_report = db.relationship(
        "Claim", foreign_keys="Claim.lost_item_id", back_populates="lost_item"
    )
    lost_matches = db.relationship(
        "Match", foreign_keys="Match.lost_item_id", back_populates="lost_item", cascade="delete"
    )
    found_matches = db.relationship(
        "Match", foreign_keys="Match.found_item_id", back_populates="found_item", cascade="delete"
    )
    notifications = db.relationship("Notification", back_populates="item", cascade="delete")

    def serialize(self):
        """
        Full view of an item. Only sent to the person who posted it.
        """
        return {
            "id": self.id,
            "title": self.title,
            "description": self.description,
            "category": self.category,
            "location": self.location,
            "item_date": self.item_date.isoformat(),
            "type": self.type,
            "status": self.status,
            "private_details": self.private_details,
            "custody_type": self.custody_type,
            "desk_location": self.desk_location,
            "created_at": format_time(self.created_at),
            "returned_at": format_time(self.returned_at),
            "photos": [p.serialize() for p in self.photos],
        }

    def preview_serialize(self):
        """
        Text-only preview of a found item, shown to an owner in their matches
        BEFORE they claim it. No description and no photos, since those could
        reveal details a fake claimant would copy.
        """
        return {
            "id": self.id,
            "title": self.title,
            "category": self.category,
            "location": self.location,
            "item_date": self.item_date.isoformat(),
            "custody_type": self.custody_type,
            "desk_location": self.desk_location,
            "created_at": format_time(self.created_at),
        }

    def claimant_serialize(self):
        """
        What an owner sees AFTER claiming a found item: the preview plus the
        description and photos.
        """
        data = self.preview_serialize()
        data["description"] = self.description
        data["status"] = self.status
        data["photos"] = [p.serialize() for p in self.photos]
        return data

    def simple_serialize(self):
        """
        Short version of an item for nesting inside claims and conversations.
        """
        return {
            "id": self.id,
            "title": self.title,
            "category": self.category,
            "type": self.type,
            "status": self.status,
            "user": self.user.simple_serialize(),
        }

    def approved_claim(self):
        """
        Returns this item's approved claim, or None if there isn't one.
        """
        for claim in self.claims:
            if claim.status == "approved":
                return claim
        return None

    def can_view_photos(self, user):
        """
        Photos of a found item are only shown to the finder and to people
        who have submitted a claim on it.
        """
        if user.id == self.user_id:
            return True
        for claim in self.claims:
            if claim.claimant_id == user.id:
                return True
        return False


class ItemPhoto(db.Model):
    """
    ItemPhoto model. The image file lives on disk in the uploads folder;
    the database only stores its filename.
    """

    __tablename__ = "item_photos"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=False)
    filename = db.Column(db.String, nullable=False)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)

    item = db.relationship("Item", back_populates="photos")

    def serialize(self):
        """
        Serializes a photo. The app loads the image from base URL + url,
        sending its Authorization header (the route checks who can see it).
        """
        return {
            "id": self.id,
            "url": f"/api/photos/{self.id}/",
        }


class Match(db.Model):
    """
    Match model. A possible match between a lost report and a found report,
    saved when either report is created. Only the owner of the lost report sees it.
    """

    __tablename__ = "matches"
    __table_args__ = (db.UniqueConstraint("lost_item_id", "found_item_id"),)
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    lost_item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=False)
    found_item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=False)
    score = db.Column(db.Float, nullable=False)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)

    lost_item = db.relationship("Item", foreign_keys=[lost_item_id], back_populates="lost_matches")
    found_item = db.relationship("Item", foreign_keys=[found_item_id], back_populates="found_matches")

    def my_claim(self):
        """
        Returns the owner's claim on the found item, or None if they haven't claimed it.
        """
        for claim in self.found_item.claims:
            if claim.claimant_id == self.lost_item.user_id:
                return claim
        return None

    def serialize(self):
        """
        Serializes a match for the owner of the lost report.
        """
        claim = self.my_claim()
        return {
            "id": self.id,
            "lost_item_id": self.lost_item_id,
            "score": self.score,
            "found_item": self.found_item.preview_serialize(),
            "claim_id": claim.id if claim else None,
            "created_at": format_time(self.created_at),
        }


class Claim(db.Model):
    """
    Claim model. An owner saying "this might be mine" about a found item.

    When a claim is created, the owner's private details are COPIED into
    ownership_details. There is no route that edits them, so the finder always
    sees exactly what the owner wrote before seeing any photos.

    status:
        pending      - waiting for the finder to review (custody "keeping")
        approved     - finder approved; a conversation is open
        declined     - finder declined
        self_pickup  - no finder review; owner picks it up from the desk or spot
        withdrawn    - the owner took the claim back
    """

    __tablename__ = "claims"
    # One claim per person per found item, ever (even after withdrawing),
    # so nobody can see the photos and then try again with better details
    __table_args__ = (db.UniqueConstraint("item_id", "claimant_id"),)
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=False)  # the found item
    claimant_id = db.Column(db.Integer, db.ForeignKey("users.id"), nullable=False)
    # The lost report this claim came from (set to null if that report is deleted later)
    lost_item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=True)
    # Locked snapshot of the lost report's private details and submission time
    ownership_details = db.Column(db.String, nullable=False)
    lost_report_submitted_at = db.Column(db.DateTime, nullable=False)
    status = db.Column(db.String, nullable=False, default="pending")
    reference_code = db.Column(db.String, nullable=False, default=new_reference_code)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)  # when the claim was made

    item = db.relationship("Item", foreign_keys=[item_id], back_populates="claims")
    lost_item = db.relationship("Item", foreign_keys=[lost_item_id], back_populates="claims_from_report")
    claimant = db.relationship("User", back_populates="claims")
    # One-to-one: an approved claim has at most one conversation
    conversation = db.relationship(
        "Conversation", back_populates="claim", uselist=False, cascade="delete"
    )
    notifications = db.relationship("Notification", back_populates="claim", cascade="delete")

    def pickup_info(self):
        """
        Next steps for the claimant, based on where the item is.
        """
        item = self.item
        if item.custody_type == "desk":
            instructions = (
                f"Go to {item.desk_location} and bring your Cornell ID. Show this claim "
                f"(reference {self.reference_code}). Ownership is checked in person at the desk."
            )
        elif item.custody_type == "left":
            instructions = (
                "The finder left this item where they found it. Go to the location to "
                "pick it up. It may no longer be there."
            )
        else:
            instructions = (
                "The finder is holding this item and will review your claim. If they "
                "approve it, a conversation opens so you can arrange a pickup."
            )
        return {
            "custody_type": item.custody_type,
            "location": item.location,
            "desk_location": item.desk_location,
            "reference_code": self.reference_code,
            "instructions": instructions,
        }

    def serialize(self, viewer):
        """
        Serializes a claim for either the claimant or the finder.
        """
        data = {
            "id": self.id,
            "status": self.status,
            "custody_type": self.item.custody_type,
            "reference_code": self.reference_code,
            "lost_report_submitted_at": format_time(self.lost_report_submitted_at),
            "created_at": format_time(self.created_at),
            "conversation_id": self.conversation.id if self.conversation else None,
        }
        if viewer.id == self.claimant_id:
            # Claimant: their own details, the unlocked found item, and next steps
            data["lost_item_id"] = self.lost_item_id
            data["ownership_details"] = self.ownership_details
            data["item"] = self.item.claimant_serialize()
            data["pickup"] = self.pickup_info()
        else:
            # Finder: who claimed it. They only need the ownership details when
            # they are the one deciding (custody "keeping"); desk claims are
            # checked in person and left items aren't checked at all.
            data["claimant"] = self.claimant.simple_serialize()
            data["item"] = self.item.simple_serialize()
            if self.item.custody_type == "keeping":
                data["ownership_details"] = self.ownership_details
            else:
                data["ownership_details"] = None
        return data


class Conversation(db.Model):
    """
    Conversation model. Created when a finder approves a claim, and shared
    by exactly two people: the finder and the claimant.
    """

    __tablename__ = "conversations"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    claim_id = db.Column(db.Integer, db.ForeignKey("claims.id"), nullable=False, unique=True)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)

    claim = db.relationship("Claim", back_populates="conversation")
    messages = db.relationship(
        "Message",
        back_populates="conversation",
        cascade="delete",
        order_by="Message.id",
    )

    def finder(self):
        return self.claim.item.user

    def claimant(self):
        return self.claim.claimant

    def has_participant(self, user):
        """
        Returns True if user is the finder or the claimant.
        """
        return user.id == self.finder().id or user.id == self.claimant().id

    def other_person(self, user):
        """
        Returns the participant who isn't user.
        """
        if user.id == self.finder().id:
            return self.claimant()
        return self.finder()

    def last_message(self):
        if len(self.messages) == 0:
            return None
        return self.messages[-1]

    def serialize(self, current_user):
        """
        Serializes a conversation from current_user's point of view,
        so the app knows who the "other person" is.
        """
        last = self.last_message()
        return {
            "id": self.id,
            "claim_id": self.claim_id,
            "item": self.claim.item.simple_serialize(),
            "other_user": self.other_person(current_user).simple_serialize(),
            "last_message": last.serialize() if last else None,
            "created_at": format_time(self.created_at),
        }


class Message(db.Model):
    """
    Message model. One message inside a conversation.
    """

    __tablename__ = "messages"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    conversation_id = db.Column(db.Integer, db.ForeignKey("conversations.id"), nullable=False)
    sender_id = db.Column(db.Integer, db.ForeignKey("users.id"), nullable=False)
    content = db.Column(db.String, nullable=False)
    timestamp = db.Column(db.DateTime, nullable=False, default=utc_now)

    conversation = db.relationship("Conversation", back_populates="messages")
    sender = db.relationship("User", back_populates="messages")

    def serialize(self):
        return {
            "id": self.id,
            "conversation_id": self.conversation_id,
            "sender": self.sender.simple_serialize(),
            "content": self.content,
            "timestamp": format_time(self.timestamp),
        }


class Notification(db.Model):
    """
    Notification model. One entry in a user's inbox. The app fetches these
    with a GET request (no push notifications yet).

    type is one of:
        new_match, claim_received, claim_approved, claim_declined,
        new_message, item_returned, keeping_reminder
    """

    __tablename__ = "notifications"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), nullable=False)
    type = db.Column(db.String, nullable=False)
    text = db.Column(db.String, nullable=False)
    item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=True)
    claim_id = db.Column(db.Integer, db.ForeignKey("claims.id"), nullable=True)
    read = db.Column(db.Boolean, nullable=False, default=False)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)

    user = db.relationship("User", back_populates="notifications")
    item = db.relationship("Item", back_populates="notifications")
    claim = db.relationship("Claim", back_populates="notifications")

    def serialize(self):
        conversation = self.claim.conversation if self.claim else None
        return {
            "id": self.id,
            "type": self.type,
            "text": self.text,
            "item_id": self.item_id,
            "claim_id": self.claim_id,
            "conversation_id": conversation.id if conversation else None,
            "read": self.read,
            "created_at": format_time(self.created_at),
        }
