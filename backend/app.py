import datetime
import json
import os
import secrets
import uuid

from flask import Flask, jsonify, request, send_from_directory #type: ignore
from werkzeug.security import check_password_hash, generate_password_hash #type: ignore

from db import CATEGORIES, ITEM_TYPES, db, utc_now
from db import Claim, Conversation, Item, ItemPhoto, Message, User
import matching

# define db filename (an environment variable lets the tests use a separate database)
db_filename = os.environ.get("DB_FILENAME", "foundit.db")
app = Flask(__name__)

# setup config
app.config["SQLALCHEMY_DATABASE_URI"] = f"sqlite:///{db_filename}"
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False
app.config["SQLALCHEMY_ECHO"] = False  # set to True to print every SQL query
# Reject uploads bigger than 5 MB
app.config["MAX_CONTENT_LENGTH"] = 5 * 1024 * 1024

# Photos are saved in this folder on the server's disk
BACKEND_FOLDER = os.path.dirname(os.path.abspath(__file__))
UPLOAD_FOLDER = os.environ.get("UPLOAD_FOLDER", os.path.join(BACKEND_FOLDER, "uploads"))
os.makedirs(UPLOAD_FOLDER, exist_ok=True)
ALLOWED_PHOTO_EXTENSIONS = {"jpg", "jpeg", "png", "heic", "webp"}
MAX_PHOTOS_PER_ITEM = 5

SESSION_LENGTH = datetime.timedelta(days=7)

# initialize app
db.init_app(app)
with app.app_context():
    db.create_all()


# -- HELPERS ---------------------------------------------------------------


# generalized response formats
def success_response(data, code=200):
    return jsonify({"success": True, "data": data}), code


def failure_response(message, code=404):
    return jsonify({"success": False, "error": message}), code


def get_body():
    """
    Reads the JSON request body. Returns None if it is missing or not valid JSON,
    so routes can return a 400 instead of crashing.
    """
    # request.get_data() is like request.data, but it still works if the client
    # forgets to send the "Content-Type: application/json" header
    try:
        body = json.loads(request.get_data())
    except ValueError:
        return None
    if not isinstance(body, dict):
        return None
    return body


def clean_text(value):
    """
    Returns value with extra spaces removed, or None if it isn't a non-empty string.
    """
    if not isinstance(value, str) or value.strip() == "":
        return None
    return value.strip()


def parse_date(value):
    """
    Turns "2026-11-20" into a date. Returns None if the format is wrong.
    """
    if not isinstance(value, str):
        return None
    try:
        return datetime.date.fromisoformat(value)
    except ValueError:
        return None


def get_current_user():
    """
    Finds the logged-in user from the request header
        Authorization: Bearer <session_token>
    Returns None if the token is missing, wrong, or expired.
    """
    header = request.headers.get("Authorization")
    if header is None or not header.startswith("Bearer "):
        return None
    token = header[len("Bearer "):].strip()
    if token == "":
        return None

    user = User.query.filter_by(session_token=token).first()
    if user is None or user.session_expiration < utc_now():
        return None
    return user


def start_session(user):
    """
    Gives the user a new random session token that lasts SESSION_LENGTH.
    secrets.token_hex makes tokens that are impossible to guess.
    """
    user.session_token = secrets.token_hex(32)
    user.session_expiration = utc_now() + SESSION_LENGTH
    return user.session_token


def delete_photo_file(filename):
    path = os.path.join(UPLOAD_FOLDER, filename)
    if os.path.exists(path):
        os.remove(path)


# Return JSON (instead of Flask's default HTML pages) for common errors
@app.errorhandler(404)
def not_found(error):
    return failure_response("Route not found", 404)


@app.errorhandler(405)
def method_not_allowed(error):
    return failure_response("Method not allowed", 405)


@app.errorhandler(413)
def file_too_large(error):
    return failure_response("File is too large (max 5 MB)", 413)


# -- USER ROUTES -----------------------------------------------------------


@app.route("/api/register/", methods=["POST"])
def register():
    """
    Endpoint for creating an account. Returns the user and a session token.
    """
    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)

    name = clean_text(body.get("name"))
    email = clean_text(body.get("email"))
    password = body.get("password")
    if name is None or email is None or not isinstance(password, str):
        return failure_response("Missing name, email, or password", 400)

    email = email.lower()
    if not email.endswith("@cornell.edu") or email == "@cornell.edu":
        return failure_response("Please use a @cornell.edu email", 400)
    if len(password) < 8:
        return failure_response("Password must be at least 8 characters", 400)
    if User.query.filter_by(email=email).first() is not None:
        return failure_response("An account with this email already exists", 409)

    user = User(name=name, email=email, password_hash=generate_password_hash(password))
    token = start_session(user)
    db.session.add(user)
    db.session.commit()
    return success_response({"user": user.serialize(), "session_token": token}, 201)


@app.route("/api/login/", methods=["POST"])
def login():
    """
    Endpoint for logging in. Returns the user and a new session token.
    """
    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)

    email = clean_text(body.get("email"))
    password = body.get("password")
    if email is None or not isinstance(password, str):
        return failure_response("Missing email or password", 400)

    user = User.query.filter_by(email=email.lower()).first()
    # Same message for "no such user" and "wrong password" so attackers
    # can't use this route to check which emails have accounts
    if user is None or not check_password_hash(user.password_hash, password):
        return failure_response("Incorrect email or password", 401)

    token = start_session(user)
    db.session.commit()
    return success_response({"user": user.serialize(), "session_token": token})


@app.route("/api/logout/", methods=["POST"])
def logout():
    """
    Endpoint for logging out. The old session token stops working.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    user.session_token = None
    user.session_expiration = None
    db.session.commit()
    return success_response({"message": "Logged out"})


@app.route("/api/users/me/", methods=["GET"])
def get_me():
    """
    Endpoint for getting the logged-in user's account.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)
    return success_response(user.serialize())


@app.route("/api/users/me/", methods=["PATCH"])
def update_me():
    """
    Endpoint for changing the logged-in user's name.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)
    name = clean_text(body.get("name"))
    if name is None:
        return failure_response("Missing name", 400)

    user.name = name
    db.session.commit()
    return success_response(user.serialize())


@app.route("/api/users/me/items/", methods=["GET"])
def get_my_items():
    """
    Endpoint for getting the logged-in user's own reports, including returned ones.
    Optional query parameters: ?type=lost|found and ?status=active|returned
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    query = Item.query.filter_by(user_id=user.id)
    item_type = request.args.get("type")
    if item_type is not None:
        query = query.filter_by(type=item_type)
    status = request.args.get("status")
    if status is not None:
        query = query.filter_by(status=status)

    items = query.order_by(Item.created_at.desc()).all()
    return success_response([item.serialize(include_private=True) for item in items])


# -- ITEM ROUTES -----------------------------------------------------------


@app.route("/api/items/", methods=["GET"])
def get_items():
    """
    Endpoint for browsing items. By default returns active found items, newest first.
    Optional query parameters:
        type=found|lost, status=active|returned, category=keys,
        location=olin (partial match), q=blue bottle (keyword search)
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item_type = request.args.get("type", "found")
    status = request.args.get("status", "active")
    if item_type not in ITEM_TYPES:
        return failure_response("type must be 'lost' or 'found'", 400)
    if status not in ["active", "returned"]:
        return failure_response("status must be 'active' or 'returned'", 400)

    query = Item.query.filter_by(type=item_type, status=status)

    category = request.args.get("category")
    if category is not None:
        query = query.filter_by(category=category)

    location = request.args.get("location")
    if location is not None:
        query = query.filter(Item.location.ilike(f"%{location}%"))

    # Every keyword has to appear in the title or the description
    search = request.args.get("q")
    if search is not None:
        for word in search.split():
            query = query.filter(
                db.or_(Item.title.ilike(f"%{word}%"), Item.description.ilike(f"%{word}%"))
            )

    items = query.order_by(Item.created_at.desc()).all()
    return success_response([item.serialize(include_private=item.user_id == user.id) for item in items])


@app.route("/api/items/<int:item_id>/", methods=["GET"])
def get_item(item_id):
    """
    Endpoint for getting one item by id.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    return success_response(item.serialize(include_private=item.user_id == user.id))


@app.route("/api/items/", methods=["POST"])
def create_item():
    """
    Endpoint for reporting a lost or found item.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)

    title = clean_text(body.get("title"))
    description = clean_text(body.get("description"))
    category = body.get("category")
    location = clean_text(body.get("location"))
    item_date = parse_date(body.get("item_date"))
    item_type = body.get("type")

    if title is None or description is None or location is None:
        return failure_response("Missing title, description, or location", 400)
    if category not in CATEGORIES:
        return failure_response(f"category must be one of: {', '.join(CATEGORIES)}", 400)
    if item_type not in ITEM_TYPES:
        return failure_response("type must be 'lost' or 'found'", 400)
    if item_date is None:
        return failure_response("item_date must look like YYYY-MM-DD", 400)
    # One day of slack because the phone's time zone may be ahead of the server's
    if item_date > datetime.date.today() + datetime.timedelta(days=1):
        return failure_response("item_date can't be in the future", 400)

    item = Item(
        user_id=user.id,
        title=title,
        description=description,
        category=category,
        location=location,
        item_date=item_date,
        type=item_type,
        status="active",
    )
    # Verification questions only make sense for found items
    if item_type == "found":
        item.verification_question = clean_text(body.get("verification_question"))
        item.verification_answer = clean_text(body.get("verification_answer"))

    db.session.add(item)
    db.session.commit()
    return success_response(item.serialize(include_private=True), 201)


@app.route("/api/items/<int:item_id>/", methods=["PATCH"])
def update_item(item_id):
    """
    Endpoint for editing your own active report. Send only the fields to change.
    Type and status can't be changed here (use the return route for status).
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only edit your own items", 403)
    if item.status != "active":
        return failure_response("Returned items can't be edited", 409)

    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)

    if "title" in body:
        if clean_text(body["title"]) is None:
            return failure_response("title can't be empty", 400)
        item.title = clean_text(body["title"])
    if "description" in body:
        if clean_text(body["description"]) is None:
            return failure_response("description can't be empty", 400)
        item.description = clean_text(body["description"])
    if "location" in body:
        if clean_text(body["location"]) is None:
            return failure_response("location can't be empty", 400)
        item.location = clean_text(body["location"])
    if "category" in body:
        if body["category"] not in CATEGORIES:
            return failure_response(f"category must be one of: {', '.join(CATEGORIES)}", 400)
        item.category = body["category"]
    if "item_date" in body:
        item_date = parse_date(body["item_date"])
        if item_date is None:
            return failure_response("item_date must look like YYYY-MM-DD", 400)
        item.item_date = item_date
    # Sending an empty string or null clears these optional fields
    if item.type == "found":
        if "verification_question" in body:
            item.verification_question = clean_text(body["verification_question"])
        if "verification_answer" in body:
            item.verification_answer = clean_text(body["verification_answer"])

    db.session.commit()
    return success_response(item.serialize(include_private=True))


@app.route("/api/items/<int:item_id>/", methods=["DELETE"])
def delete_item(item_id):
    """
    Endpoint for deleting your own report. Its photos, claims,
    conversations, and messages are deleted too.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only delete your own items", 403)

    data = item.serialize(include_private=True)
    filenames = [photo.filename for photo in item.photos]
    db.session.delete(item)
    db.session.commit()
    for filename in filenames:
        delete_photo_file(filename)
    return success_response(data)


@app.route("/api/items/<int:item_id>/return/", methods=["POST"])
def mark_item_returned(item_id):
    """
    Endpoint for marking your item as returned to its owner (or recovered,
    for a lost report). Returned items stop showing up when browsing.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("Only the person who posted this item can mark it returned", 403)
    if item.status == "returned":
        return failure_response("Item is already marked returned", 409)

    item.status = "returned"
    item.returned_at = utc_now()
    db.session.commit()
    return success_response(item.serialize(include_private=True))


@app.route("/api/items/<int:item_id>/matches/", methods=["GET"])
def get_item_matches(item_id):
    """
    Endpoint for finding possible matches for your report.
    A lost report is compared against active found reports, and vice versa.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only see matches for your own items", 403)

    if item.type == "lost":
        other_type = "found"
    else:
        other_type = "lost"
    candidates = Item.query.filter(
        Item.type == other_type,
        Item.status == "active",
        Item.user_id != user.id,
    ).all()

    results = []
    for candidate, result in matching.find_matches(item, candidates):
        results.append(
            {
                "item": candidate.serialize(),
                "score": result["score"],
                "breakdown": result["breakdown"],
            }
        )
    return success_response(results)


# -- PHOTO ROUTES ----------------------------------------------------------


@app.route("/api/items/<int:item_id>/photos/", methods=["POST"])
def upload_photo(item_id):
    """
    Endpoint for adding a photo to your item. Unlike the other routes, this one
    takes multipart/form-data with the image in a field named "photo".
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only add photos to your own items", 403)
    if len(item.photos) >= MAX_PHOTOS_PER_ITEM:
        return failure_response(f"An item can have at most {MAX_PHOTOS_PER_ITEM} photos", 409)

    photo = request.files.get("photo")
    if photo is None or photo.filename == "":
        return failure_response("Missing file in form field 'photo'", 400)

    extension = photo.filename.rsplit(".", 1)[-1].lower() if "." in photo.filename else ""
    if extension not in ALLOWED_PHOTO_EXTENSIONS:
        return failure_response("Photo must be jpg, jpeg, png, heic, or webp", 400)

    # Save under a random name so users can't overwrite each other's files
    # or guess file paths
    filename = f"{uuid.uuid4().hex}.{extension}"
    photo.save(os.path.join(UPLOAD_FOLDER, filename))

    item_photo = ItemPhoto(item_id=item.id, filename=filename)
    db.session.add(item_photo)
    db.session.commit()
    return success_response(item_photo.serialize(), 201)


@app.route("/api/items/<int:item_id>/photos/<int:photo_id>/", methods=["DELETE"])
def delete_photo(item_id, photo_id):
    """
    Endpoint for removing a photo from your item.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    photo = ItemPhoto.query.filter_by(id=photo_id, item_id=item_id).first()
    if photo is None:
        return failure_response("Photo not found")
    if photo.item.user_id != user.id:
        return failure_response("You can only delete photos from your own items", 403)

    data = photo.serialize()
    filename = photo.filename
    db.session.delete(photo)
    db.session.commit()
    delete_photo_file(filename)
    return success_response(data)


@app.route("/uploads/<path:filename>", methods=["GET"])
def get_uploaded_photo(filename):
    """
    Serves a photo file. No login needed, so SwiftUI's AsyncImage can load it
    directly. Filenames are random, so they can't be guessed.
    """
    return send_from_directory(UPLOAD_FOLDER, filename)


# -- CLAIM ROUTES ----------------------------------------------------------


@app.route("/api/items/<int:item_id>/claims/", methods=["POST"])
def create_claim(item_id):
    """
    Endpoint for claiming a found item. The claim starts as "pending"
    until the finder approves or declines it.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.type != "found":
        return failure_response("You can only claim found items", 400)
    if item.user_id == user.id:
        return failure_response("You can't claim your own item", 403)
    if item.status != "active":
        return failure_response("This item has already been returned", 409)
    if item.approved_claim() is not None:
        return failure_response("The finder already approved another claim for this item", 409)

    existing = Claim.query.filter_by(item_id=item.id, claimant_id=user.id, status="pending").first()
    if existing is not None:
        return failure_response("You already have a pending claim on this item", 409)

    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)
    answer = clean_text(body.get("answer"))
    if answer is None:
        return failure_response("Missing answer", 400)

    claim = Claim(item_id=item.id, claimant_id=user.id, answer=answer, status="pending")
    db.session.add(claim)
    db.session.commit()
    return success_response(claim.serialize(), 201)


@app.route("/api/items/<int:item_id>/claims/", methods=["GET"])
def get_item_claims(item_id):
    """
    Endpoint for the finder to see every claim on one of their items.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("Only the finder can see claims on this item", 403)

    return success_response([claim.serialize() for claim in item.claims])


@app.route("/api/claims/submitted/", methods=["GET"])
def get_submitted_claims():
    """
    Endpoint for getting the claims the logged-in user has made.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    claims = Claim.query.filter_by(claimant_id=user.id).order_by(Claim.created_at.desc()).all()
    return success_response([claim.serialize() for claim in claims])


@app.route("/api/claims/received/", methods=["GET"])
def get_received_claims():
    """
    Endpoint for getting claims other people made on the logged-in user's items.
    Optional query parameter: ?status=pending|approved|declined
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    status = request.args.get("status")
    claims = []
    for item in user.items:
        for claim in item.claims:
            if status is None or claim.status == status:
                claims.append(claim)
    claims.sort(key=lambda claim: claim.created_at, reverse=True)
    return success_response([claim.serialize() for claim in claims])


@app.route("/api/claims/<int:claim_id>/", methods=["PATCH"])
def review_claim(claim_id):
    """
    Endpoint for the finder to approve or decline a pending claim.
    Approving a claim opens a conversation between the finder and the claimant.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)
    new_status = body.get("status")
    if new_status not in ["approved", "declined"]:
        return failure_response("status must be 'approved' or 'declined'", 400)

    claim = Claim.query.filter_by(id=claim_id).first()
    if claim is None:
        return failure_response("Claim not found")
    item = claim.item
    if item.user_id != user.id:
        return failure_response("Only the finder can review this claim", 403)
    if claim.status != "pending":
        return failure_response(f"This claim was already {claim.status}", 409)

    if new_status == "approved":
        if item.status != "active":
            return failure_response("This item has already been returned", 409)
        if item.approved_claim() is not None:
            return failure_response("Another claim on this item is already approved", 409)
        conversation = Conversation(claim_id=claim.id)
        db.session.add(conversation)

    claim.status = new_status
    db.session.commit()
    return success_response(claim.serialize())


@app.route("/api/claims/<int:claim_id>/", methods=["DELETE"])
def withdraw_claim(claim_id):
    """
    Endpoint for a claimant to take back their own pending claim.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    claim = Claim.query.filter_by(id=claim_id).first()
    if claim is None:
        return failure_response("Claim not found")
    if claim.claimant_id != user.id:
        return failure_response("You can only withdraw your own claims", 403)
    if claim.status != "pending":
        return failure_response("Only pending claims can be withdrawn", 409)

    data = claim.serialize()
    db.session.delete(claim)
    db.session.commit()
    return success_response(data)


# -- MESSAGING ROUTES ------------------------------------------------------


@app.route("/api/conversations/", methods=["GET"])
def get_conversations():
    """
    Endpoint for getting the logged-in user's conversations, most recent first.
    A user is in a conversation if they found the item or their claim was approved.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    conversations = []
    # Conversations where this user is the claimant
    for claim in user.claims:
        if claim.conversation is not None:
            conversations.append(claim.conversation)
    # Conversations where this user is the finder
    for item in user.items:
        for claim in item.claims:
            if claim.conversation is not None:
                conversations.append(claim.conversation)

    # Sort by the newest message (or creation time if there are no messages yet)
    def last_activity(conversation):
        last = conversation.last_message()
        if last is None:
            return conversation.created_at
        return last.timestamp

    conversations.sort(key=last_activity, reverse=True)
    return success_response([c.serialize(user) for c in conversations])


@app.route("/api/conversations/<int:conversation_id>/messages/", methods=["GET"])
def get_messages(conversation_id):
    """
    Endpoint for getting all messages in a conversation, oldest first.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    conversation = Conversation.query.filter_by(id=conversation_id).first()
    if conversation is None:
        return failure_response("Conversation not found")
    if not conversation.has_participant(user):
        return failure_response("You are not part of this conversation", 403)

    return success_response([message.serialize() for message in conversation.messages])


@app.route("/api/conversations/<int:conversation_id>/messages/", methods=["POST"])
def send_message(conversation_id):
    """
    Endpoint for sending a message in a conversation.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    conversation = Conversation.query.filter_by(id=conversation_id).first()
    if conversation is None:
        return failure_response("Conversation not found")
    if not conversation.has_participant(user):
        return failure_response("You are not part of this conversation", 403)

    body = get_body()
    if body is None:
        return failure_response("Invalid JSON body", 400)
    content = clean_text(body.get("content"))
    if content is None:
        return failure_response("Missing content", 400)
    if len(content) > 2000:
        return failure_response("Message is too long (max 2000 characters)", 400)

    message = Message(conversation_id=conversation.id, sender_id=user.id, content=content)
    db.session.add(message)
    db.session.commit()
    return success_response(message.serialize(), 201)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000, debug=True)
