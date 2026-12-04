import datetime
import json
import os
import re
import secrets
import uuid

from flask import Flask, jsonify, request, send_from_directory #type: ignore
from werkzeug.security import check_password_hash, generate_password_hash #type: ignore

from db import CATEGORIES, CUSTODY_TYPES, DESK_LOCATIONS, ITEM_TYPES, db, utc_now
from db import Claim, Conversation, Item, ItemPhoto, Match, Message, Notification, User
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

# App settings, NOT official Cornell policy. Change them with environment variables.
# Reports older than this are no longer used for matching.
LISTING_RETENTION = datetime.timedelta(days=int(os.environ.get("LISTING_RETENTION_DAYS", 90)))
# A finder who is keeping an item gets a reminder after this long.
KEEPING_REMINDER = datetime.timedelta(days=int(os.environ.get("KEEPING_REMINDER_DAYS", 7)))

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
    if not isinstance(value, str) or re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value) is None:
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
    if user is None or user.session_expiration is None or user.session_expiration <= utc_now():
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


def check_custody(custody_type, desk_location):
    """
    Returns an error message if the custody fields are invalid, otherwise None.
    """
    if custody_type not in CUSTODY_TYPES:
        return f"custody_type must be one of: {', '.join(CUSTODY_TYPES)}"
    if custody_type == "desk" and desk_location not in DESK_LOCATIONS:
        return f"desk_location must be one of: {', '.join(DESK_LOCATIONS)}"
    return None


def notify(user, notification_type, text, item=None, claim=None):
    """
    Adds a notification to a user's inbox. The caller commits.
    """
    notification = Notification(user=user, type=notification_type, text=text, item=item, claim=claim)
    db.session.add(notification)


def is_matchable(item):
    """Only active reports inside the retention period can be matched or claimed."""
    return item.status == "active" and item.created_at >= utc_now() - LISTING_RETENTION


def create_matches(item):
    """
    Compares a lost or found report against active reports of the other type
    and saves any new possible matches. The owner of the lost report gets one
    notification per new match. Runs whenever a report is created or edited.
    """
    # Keep each saved pair so its id, claim link, and notification history
    # survive edits and expiration. Visibility is decided when listing matches.
    existing_matches = list(item.lost_matches if item.type == "lost" else item.found_matches)
    for match in existing_matches:
        match.score = matching.score_match(match.lost_item, match.found_item)["score"]

    if not is_matchable(item):
        db.session.commit()
        return

    if item.type == "lost":
        other_type = "found"
        limit = matching.MAX_MATCHES
    else:
        other_type = "lost"
        # A new found item can be a match for any number of owners
        limit = None

    candidates = Item.query.filter(
        Item.type == other_type,
        Item.status == "active",
        Item.user_id != item.user_id,
        Item.created_at >= utc_now() - LISTING_RETENTION,
    ).all()

    for candidate, result in matching.find_matches(item, candidates, limit=limit):
        if item.type == "lost":
            lost_item, found_item = item, candidate
        else:
            lost_item, found_item = candidate, item

        existing = Match.query.filter_by(lost_item_id=lost_item.id, found_item_id=found_item.id).first()
        if existing is not None:
            # Already matched (and already notified). Just refresh the score.
            existing.score = result["score"]
            continue

        db.session.add(Match(lost_item=lost_item, found_item=found_item, score=result["score"]))
        notify(
            lost_item.user,
            "new_match",
            f"New possible match for your lost report \"{lost_item.title}\"",
            item=lost_item,
        )
    db.session.commit()


def send_keeping_reminders(user):
    """
    Reminds a finder about found items they've been holding for a while.
    Called when they load their notifications, so no background job is needed.
    """
    for item in user.items:
        if (
            item.type == "found"
            and item.custody_type == "keeping"
            and item.status == "active"
            and not item.reminder_sent
            and item.created_at <= utc_now() - KEEPING_REMINDER
        ):
            notify(
                user,
                "keeping_reminder",
                f"You're still holding \"{item.title}\". If no one has claimed it, consider "
                "dropping it off at a lost-and-found desk and updating the report.",
                item=item,
            )
            item.reminder_sent = True
    db.session.commit()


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


# -- OPTIONS ROUTE ---------------------------------------------------------


@app.route("/api/options/", methods=["GET"])
def get_options():
    """
    Endpoint for the allowed categories, custody types, and desk locations,
    so the app can build its pickers.
    """
    return success_response(
        {
            "categories": CATEGORIES,
            "custody_types": CUSTODY_TYPES,
            "desk_locations": DESK_LOCATIONS,
        }
    )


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
    if re.fullmatch(r"[^@\s]+@cornell\.edu", email) is None:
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
    This is the only way to list items: there is no route for browsing other people's.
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
    return success_response([item.serialize() for item in items])


# -- ITEM ROUTES -----------------------------------------------------------


@app.route("/api/items/", methods=["POST"])
def create_item():
    """
    Endpoint for reporting a lost or found item.
    Lost reports need private_details. Found reports need custody_type
    (and desk_location when custody_type is "desk").
    Matching runs right away, in both directions.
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

    if item_type == "lost":
        private_details = clean_text(body.get("private_details"))
        if private_details is None:
            return failure_response(
                "Lost reports need private_details (something only the owner would know)", 400
            )
        item.private_details = private_details
    else:
        custody_type = body.get("custody_type")
        desk_location = body.get("desk_location")
        error = check_custody(custody_type, desk_location)
        if error is not None:
            return failure_response(error, 400)
        item.custody_type = custody_type
        if custody_type == "desk":
            item.desk_location = desk_location

    db.session.add(item)
    db.session.commit()
    create_matches(item)
    return success_response(item.serialize(), 201)


@app.route("/api/items/<int:item_id>/", methods=["GET"])
def get_item(item_id):
    """
    Endpoint for getting one of your own items by id.
    (A claimant sees a found item through their claim instead.)
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only view your own items", 403)
    return success_response(item.serialize())


@app.route("/api/items/<int:item_id>/", methods=["PATCH"])
def update_item(item_id):
    """
    Endpoint for editing your own active report. Send only the fields to change.
    private_details can never be changed. Type and status can't be changed here
    (use the return route for status). Custody can only change before anyone claims the item.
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

    if "private_details" in body:
        return failure_response("private_details can't be changed after the report is submitted", 400)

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
        # Match the same timezone allowance used when creating a report.
        if item_date > datetime.date.today() + datetime.timedelta(days=1):
            return failure_response("item_date can't be in the future", 400)
        item.item_date = item_date

    # e.g. the finder was keeping it, then dropped it off at Barton Hall
    if item.type == "found" and ("custody_type" in body or "desk_location" in body):
        for claim in item.claims:
            if claim.status in ["pending", "approved", "self_pickup"]:
                return failure_response("Custody can't change after someone has claimed this item", 409)
        custody_type = body.get("custody_type", item.custody_type)
        desk_location = body.get("desk_location", item.desk_location)
        error = check_custody(custody_type, desk_location)
        if error is not None:
            return failure_response(error, 400)
        item.custody_type = custody_type
        item.desk_location = desk_location if custody_type == "desk" else None

    db.session.commit()
    # The edit may create new matches (existing ones are never duplicated)
    create_matches(item)
    return success_response(item.serialize())


@app.route("/api/items/<int:item_id>/", methods=["DELETE"])
def delete_item(item_id):
    """
    Endpoint for deleting your own report. Its photos, matches, claims,
    conversations, and messages are deleted too. Deleting a lost report
    does NOT delete claims made from it (their locked snapshot stays).
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only delete your own items", 403)

    data = item.serialize()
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
    for a lost report). Returned items stop being matched, and anyone with
    an open claim on a returned found item is notified.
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
    for claim in item.claims:
        if claim.status in ["pending", "approved", "self_pickup"]:
            notify(
                claim.claimant,
                "item_returned",
                f"The found item \"{item.title}\" has been marked as returned.",
                claim=claim,
            )
    db.session.commit()
    return success_response(item.serialize())


# -- MATCH ROUTES ----------------------------------------------------------


@app.route("/api/items/<int:item_id>/matches/", methods=["GET"])
def get_item_matches(item_id):
    """
    Endpoint for the owner of a lost report to see its possible matches,
    best first. Each match is a text-only preview: no description, no photos.
    Finders don't get matches, since that would show them other people's lost reports.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    item = Item.query.filter_by(id=item_id).first()
    if item is None:
        return failure_response("Item not found")
    if item.user_id != user.id:
        return failure_response("You can only see matches for your own items", 403)
    if item.type != "lost":
        return failure_response("Matches are only shown for lost reports", 400)

    matches = []
    for match in item.lost_matches:
        # Claims remain reachable even if either report changes or expires,
        # or the owner marks the lost report recovered. Only unclaimed matches
        # are hidden when the found report expires/returns or the score drops.
        if match.my_claim() is not None or (
            is_matchable(match.found_item) and match.score >= matching.MIN_MATCH_SCORE
        ):
            matches.append(match)
    matches.sort(key=lambda match: match.score, reverse=True)
    return success_response([match.serialize() for match in matches])


# -- CLAIM ROUTES ----------------------------------------------------------


@app.route("/api/matches/<int:match_id>/claims/", methods=["POST"])
def create_claim(match_id):
    """
    Endpoint for "This might be mine". Creates a claim on the matched found item
    with a LOCKED copy of the lost report's private details and submission time.
    No request body is needed. After this succeeds, the owner can see the
    found item's description and photos.

    Custody "keeping": status is "pending" until the finder reviews it.
    Custody "desk" or "left": status is "self_pickup" (no finder review).
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    match = Match.query.filter_by(id=match_id).first()
    if match is None:
        return failure_response("Match not found")
    lost_item = match.lost_item
    found_item = match.found_item
    if lost_item.user_id != user.id:
        return failure_response("You can only claim from your own matches", 403)
    if lost_item.status != "active":
        return failure_response("Your lost report is already marked as recovered", 409)
    if found_item.status != "active":
        return failure_response("This item has already been returned", 409)
    if not is_matchable(lost_item) or not is_matchable(found_item):
        return failure_response("This match has expired", 409)
    if match.score < matching.MIN_MATCH_SCORE:
        return failure_response("This match no longer qualifies", 409)
    if found_item.user_id == user.id:
        return failure_response("You can't claim your own item", 403)
    if Claim.query.filter_by(item_id=found_item.id, claimant_id=user.id).first() is not None:
        return failure_response("You already claimed this item", 409)
    if found_item.custody_type == "keeping" and found_item.approved_claim() is not None:
        return failure_response("The finder already approved another claim for this item", 409)

    if found_item.custody_type == "keeping":
        status = "pending"
    else:
        status = "self_pickup"

    claim = Claim(
        item=found_item,
        claimant=user,
        lost_item=lost_item,
        ownership_details=lost_item.private_details,
        lost_report_submitted_at=lost_item.created_at,
        status=status,
    )
    db.session.add(claim)
    notify(
        found_item.user,
        "claim_received",
        f"Someone claimed the item you found: \"{found_item.title}\"",
        item=found_item,
        claim=claim,
    )
    db.session.commit()
    return success_response(claim.serialize(user), 201)


@app.route("/api/claims/<int:claim_id>/", methods=["GET"])
def get_claim(claim_id):
    """
    Endpoint for getting one claim. Only the claimant and the finder can see it.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    claim = Claim.query.filter_by(id=claim_id).first()
    if claim is None:
        return failure_response("Claim not found")
    if user.id != claim.claimant_id and user.id != claim.item.user_id:
        return failure_response("You can't view this claim", 403)
    return success_response(claim.serialize(user))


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

    return success_response([claim.serialize(user) for claim in item.claims])


@app.route("/api/claims/submitted/", methods=["GET"])
def get_submitted_claims():
    """
    Endpoint for getting the claims the logged-in user has made.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    claims = Claim.query.filter_by(claimant_id=user.id).order_by(Claim.created_at.desc()).all()
    return success_response([claim.serialize(user) for claim in claims])


@app.route("/api/claims/received/", methods=["GET"])
def get_received_claims():
    """
    Endpoint for getting claims other people made on the logged-in user's found items.
    Optional query parameter: ?status=pending|approved|declined|self_pickup|withdrawn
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
    return success_response([claim.serialize(user) for claim in claims])


@app.route("/api/claims/<int:claim_id>/", methods=["PATCH"])
def review_claim(claim_id):
    """
    Endpoint for the finder to approve or decline a pending claim on an item
    they are keeping. Approving a claim opens a conversation between the
    finder and the claimant.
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
    if item.custody_type != "keeping":
        return failure_response(
            "Only claims on items the finder is keeping are reviewed in the app", 400
        )
    if claim.status != "pending":
        return failure_response(f"This claim was already {claim.status}", 409)

    if new_status == "approved":
        if item.status != "active":
            return failure_response("This item has already been returned", 409)
        if item.approved_claim() is not None:
            return failure_response("Another claim on this item is already approved", 409)
        db.session.add(Conversation(claim=claim))
        notify(
            claim.claimant,
            "claim_approved",
            f"Your claim on \"{item.title}\" was approved. You can now message the finder.",
            claim=claim,
        )
    else:
        notify(
            claim.claimant,
            "claim_declined",
            f"Your claim on \"{item.title}\" was declined.",
            claim=claim,
        )

    claim.status = new_status
    db.session.commit()
    return success_response(claim.serialize(user))


@app.route("/api/claims/<int:claim_id>/", methods=["DELETE"])
def withdraw_claim(claim_id):
    """
    Endpoint for a claimant to take back their own claim. The claim is kept
    with status "withdrawn" (not deleted), so the same person can't claim
    the item again with different details.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    claim = Claim.query.filter_by(id=claim_id).first()
    if claim is None:
        return failure_response("Claim not found")
    if claim.claimant_id != user.id:
        return failure_response("You can only withdraw your own claims", 403)
    if claim.status not in ["pending", "self_pickup"]:
        return failure_response(f"A claim that was {claim.status} can't be withdrawn", 409)

    claim.status = "withdrawn"
    db.session.commit()
    return success_response(claim.serialize(user))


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
    filename = f"{uuid.uuid4().hex}.{extension}"
    photo.save(os.path.join(UPLOAD_FOLDER, filename))

    item_photo = ItemPhoto(item_id=item.id, filename=filename)
    db.session.add(item_photo)
    db.session.commit()
    return success_response(item_photo.serialize(), 201)


@app.route("/api/photos/<int:photo_id>/", methods=["GET"])
def get_photo(photo_id):
    """
    Endpoint for loading a photo's image file. Requires login. Only the person
    who posted the item, or someone who has claimed it, can see it.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    photo = ItemPhoto.query.filter_by(id=photo_id).first()
    if photo is None:
        return failure_response("Photo not found")
    if not photo.item.can_view_photos(user):
        return failure_response("Claim this item before viewing its photos", 403)
    return send_from_directory(UPLOAD_FOLDER, photo.filename)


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


# -- MESSAGING ROUTES ------------------------------------------------------


@app.route("/api/conversations/", methods=["GET"])
def get_conversations():
    """
    Endpoint for getting the logged-in user's conversations, most recent first.
    Conversations only exist for approved claims on items the finder is keeping.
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
    Endpoint for sending a message in a conversation. The other person gets
    a notification, unless they already have an unread one for this conversation.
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

    other = conversation.other_person(user)
    unread = Notification.query.filter_by(
        user_id=other.id, type="new_message", claim_id=conversation.claim_id, read=False
    ).first()
    if unread is None:
        notify(other, "new_message", f"New message from {user.name}", claim=conversation.claim)

    db.session.commit()
    return success_response(message.serialize(), 201)


# -- NOTIFICATION ROUTES ---------------------------------------------------


@app.route("/api/notifications/", methods=["GET"])
def get_notifications():
    """
    Endpoint for getting the logged-in user's inbox, newest first.
    Optional query parameter: ?unread=true to only get unread ones.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    send_keeping_reminders(user)

    query = Notification.query.filter_by(user_id=user.id)
    if request.args.get("unread") == "true":
        query = query.filter_by(read=False)
    notifications = query.order_by(Notification.id.desc()).all()
    return success_response([n.serialize() for n in notifications])


@app.route("/api/notifications/<int:notification_id>/read/", methods=["POST"])
def read_notification(notification_id):
    """
    Endpoint for marking one of your notifications as read.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    notification = Notification.query.filter_by(id=notification_id).first()
    if notification is None or notification.user_id != user.id:
        return failure_response("Notification not found")

    notification.read = True
    db.session.commit()
    return success_response(notification.serialize())


@app.route("/api/notifications/read-all/", methods=["POST"])
def read_all_notifications():
    """
    Endpoint for marking all of your notifications as read.
    """
    user = get_current_user()
    if user is None:
        return failure_response("Unauthorized", 401)

    for notification in user.notifications:
        notification.read = True
    db.session.commit()
    return success_response({"message": "All notifications marked as read"})


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000, debug=True)
