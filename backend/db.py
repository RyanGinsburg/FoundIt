import datetime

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


class User(db.Model):
    """
    User model. One user has many items, claims, and messages.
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
    """

    __tablename__ = "items"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id"), nullable=False)
    title = db.Column(db.String, nullable=False)
    description = db.Column(db.String, nullable=False)
    category = db.Column(db.String, nullable=False)
    location = db.Column(db.String, nullable=False)
    item_date = db.Column(db.Date, nullable=False)
    type = db.Column(db.String, nullable=False)  # "lost" or "found"
    status = db.Column(db.String, nullable=False, default="active")  # "active" or "returned"
    # Shown to people who want to claim a found item, e.g. "What sticker is on the laptop?"
    verification_question = db.Column(db.String, nullable=True)
    # PRIVATE: the finder's note about the right answer. Only the owner ever sees it.
    verification_answer = db.Column(db.String, nullable=True)
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)
    returned_at = db.Column(db.DateTime, nullable=True)

    user = db.relationship("User", back_populates="items")
    claims = db.relationship("Claim", back_populates="item", cascade="delete")
    photos = db.relationship("ItemPhoto", back_populates="item", cascade="delete")

    def serialize(self, include_private=False):
        """
        Serializes an item. Pass include_private=True only when the
        logged-in user owns this item.
        """
        data = {
            "id": self.id,
            "title": self.title,
            "description": self.description,
            "category": self.category,
            "location": self.location,
            "item_date": self.item_date.isoformat(),
            "type": self.type,
            "status": self.status,
            "verification_question": self.verification_question,
            "created_at": format_time(self.created_at),
            "returned_at": format_time(self.returned_at),
            "user": self.user.simple_serialize(),
            "photos": [p.serialize() for p in self.photos],
        }
        if include_private:
            data["verification_answer"] = self.verification_answer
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
        Serializes a photo. The app loads the image from base URL + url.
        """
        return {
            "id": self.id,
            "url": f"/uploads/{self.filename}",
        }


class Claim(db.Model):
    """
    Claim model. A user's request to get back a found item.
    """

    __tablename__ = "claims"
    id = db.Column(db.Integer, primary_key=True, autoincrement=True)
    item_id = db.Column(db.Integer, db.ForeignKey("items.id"), nullable=False)
    claimant_id = db.Column(db.Integer, db.ForeignKey("users.id"), nullable=False)
    # The claimant's answer to the verification question
    answer = db.Column(db.String, nullable=False)
    status = db.Column(db.String, nullable=False, default="pending")  # "pending", "approved", "declined"
    created_at = db.Column(db.DateTime, nullable=False, default=utc_now)

    item = db.relationship("Item", back_populates="claims")
    claimant = db.relationship("User", back_populates="claims")
    # One-to-one: an approved claim has at most one conversation
    conversation = db.relationship(
        "Conversation", back_populates="claim", uselist=False, cascade="delete"
    )

    def serialize(self):
        """
        Serializes a claim. Only sent to the claimant and the finder,
        since the answer is private.
        """
        return {
            "id": self.id,
            "item": self.item.simple_serialize(),
            "claimant": self.claimant.simple_serialize(),
            "answer": self.answer,
            "status": self.status,
            "created_at": format_time(self.created_at),
            "conversation_id": self.conversation.id if self.conversation else None,
        }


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

    def last_message(self):
        if len(self.messages) == 0:
            return None
        return self.messages[-1]

    def serialize(self, current_user):
        """
        Serializes a conversation from current_user's point of view,
        so the app knows who the "other person" is.
        """
        if current_user.id == self.finder().id:
            other_user = self.claimant()
        else:
            other_user = self.finder()

        last = self.last_message()
        return {
            "id": self.id,
            "claim_id": self.claim_id,
            "item": self.claim.item.simple_serialize(),
            "other_user": other_user.simple_serialize(),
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
