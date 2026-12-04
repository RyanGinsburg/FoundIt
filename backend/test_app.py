"""
Automated tests for the FoundIt backend. Uses Python's built-in unittest and
Flask's test client, so nothing extra needs to be installed and the server
doesn't need to be running.

Run from the backend folder:
    python -m unittest test_app -v
"""

import datetime
import io
import os
import shutil
import tempfile
import unittest

# Point the app at a throwaway database and upload folder BEFORE importing it
TEST_FOLDER = tempfile.mkdtemp()
os.environ["DB_FILENAME"] = os.path.join(TEST_FOLDER, "test.db")
os.environ["UPLOAD_FOLDER"] = os.path.join(TEST_FOLDER, "uploads")

from app import app  # noqa: E402
from db import Claim, Item, Match, User, db, utc_now  # noqa: E402

FOUND_BOTTLE = {
    "title": "Blue water bottle",
    "description": "Hydro Flask, blue, has stickers",
    "category": "water_bottle",
    "location": "Olin Library 2nd floor",
    "item_date": "2026-11-19",
    "type": "found",
    "custody_type": "keeping",
}
LOST_BOTTLE = {
    "title": "Blue Hydro Flask",
    "description": "Blue water bottle with a Cornell sticker",
    "category": "water_bottle",
    "location": "Olin Library",
    "item_date": "2026-11-18",
    "type": "lost",
    "private_details": "Bear sticker on the bottom, dent near the lid",
}


class FoundItTestCase(unittest.TestCase):
    @classmethod
    def tearDownClass(cls):
        with app.app_context():
            db.session.remove()
            db.engine.dispose()
        shutil.rmtree(TEST_FOLDER)

    def setUp(self):
        # Fresh, empty tables for every test
        with app.app_context():
            db.drop_all()
            db.create_all()
        self.client = app.test_client()
        self.finder = self.register("Fiona", "ff1@cornell.edu")
        self.owner = self.register("Owen", "oo1@cornell.edu")
        self.stranger = self.register("Sam", "ss1@cornell.edu")

    # -- helpers --

    def register(self, name, email):
        response = self.client.post(
            "/api/register/",
            json={"name": name, "email": email, "password": "password123"},
        )
        self.assertEqual(response.status_code, 201)
        return response.get_json()["data"]["session_token"]

    def call(self, method, url, token=None, body=None):
        headers = {}
        if token is not None:
            headers["Authorization"] = f"Bearer {token}"
        return self.client.open(url, method=method, json=body, headers=headers)

    def create_item(self, token, body):
        response = self.call("POST", "/api/items/", token, body)
        self.assertEqual(response.status_code, 201, response.get_json())
        return response.get_json()["data"]["id"]

    def matches(self, token, lost_id):
        response = self.call("GET", f"/api/items/{lost_id}/matches/", token)
        self.assertEqual(response.status_code, 200)
        return response.get_json()["data"]

    def notifications(self, token, notification_type=None):
        data = self.call("GET", "/api/notifications/", token).get_json()["data"]
        if notification_type is None:
            return data
        return [n for n in data if n["type"] == notification_type]

    def claim(self, token, lost_id):
        """Claims the top match for a lost report. Returns the response."""
        match_id = self.matches(token, lost_id)[0]["id"]
        return self.call("POST", f"/api/matches/{match_id}/claims/", token)

    def setup_claim(self, found=FOUND_BOTTLE):
        """Finder posts an item, owner posts a lost report and claims the match."""
        found_id = self.create_item(self.finder, found)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        response = self.claim(self.owner, lost_id)
        self.assertEqual(response.status_code, 201)
        return found_id, lost_id, response.get_json()["data"]

    def approved_conversation(self):
        """Owner claims an item the finder is keeping, finder approves."""
        found_id, _, claim = self.setup_claim()
        response = self.call("PATCH", f"/api/claims/{claim['id']}/", self.finder, {"status": "approved"})
        return found_id, response.get_json()["data"]["conversation_id"]

    def upload(self, item_id, token, filename="photo.jpg", data=b"fake image bytes"):
        with io.BytesIO(data) as stream:
            response = self.client.post(
                f"/api/items/{item_id}/photos/",
                data={"photo": (stream, filename)},
                headers={"Authorization": f"Bearer {token}"},
                content_type="multipart/form-data",
            )
            # Close multipart spools even if an early rejection skipped parsing.
            response.request.close()
            response.request.environ["wsgi.input"].close()
            return response

    # -- users --

    def test_register_rejects_malformed_cornell_emails(self):
        for email in ["a@other.com@cornell.edu", "a b@cornell.edu", "@cornell.edu"]:
            with self.subTest(email=email):
                response = self.client.post("/api/register/", json={
                    "name": "Invalid email", "email": email, "password": "password123",
                })
                self.assertEqual(response.status_code, 400)

    def test_missing_or_expired_session_expiration_returns_401(self):
        for expiration in [None, utc_now() - datetime.timedelta(seconds=1)]:
            with self.subTest(expiration=expiration):
                with app.app_context():
                    User.query.filter_by(session_token=self.owner).first().session_expiration = expiration
                    db.session.commit()
                response = self.call("GET", "/api/users/me/", self.owner)
                self.assertEqual(response.status_code, 401)
                self.assertEqual(response.get_json(), {"success": False, "error": "Unauthorized"})

    def test_new_login_replaces_previous_session(self):
        response = self.client.post("/api/login/", json={
            "email": "OO1@cornell.edu", "password": "password123",
        })
        self.assertEqual(response.status_code, 200)
        new_token = response.get_json()["data"]["session_token"]
        self.assertEqual(self.call("GET", "/api/users/me/", self.owner).status_code, 401)
        self.assertEqual(self.call("GET", "/api/users/me/", new_token).status_code, 200)

    def test_create_and_edit_reject_invalid_dates(self):
        item_id = self.create_item(self.owner, LOST_BOTTLE)
        invalid_dates = [
            (datetime.date.today() + datetime.timedelta(days=3)).isoformat(),
            "20261118", "2026-W47-3", "2026-02-30", None,
        ]
        for value in invalid_dates:
            with self.subTest(value=value):
                created = self.call("POST", "/api/items/", self.owner, dict(LOST_BOTTLE, item_date=value))
                self.assertEqual(created.status_code, 400)
                edited = self.call("PATCH", f"/api/items/{item_id}/", self.owner, {
                    "title": "Should not be saved", "item_date": value,
                })
                self.assertEqual(edited.status_code, 400)
                saved = self.call("GET", f"/api/items/{item_id}/", self.owner).get_json()["data"]
                self.assertEqual(saved["title"], LOST_BOTTLE["title"])
                self.assertEqual(saved["item_date"], LOST_BOTTLE["item_date"])

    def test_edit_accepts_valid_date_and_timezone_slack(self):
        item_id = self.create_item(self.owner, LOST_BOTTLE)
        for value in ["2026-11-20", (datetime.date.today() + datetime.timedelta(days=1)).isoformat()]:
            response = self.call("PATCH", f"/api/items/{item_id}/", self.owner, {"item_date": value})
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.get_json()["data"]["item_date"], value)

    def test_edit_hides_and_restores_stale_matches_without_duplicate_notifications(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        unrelated = {
            "title": "Gold ring", "description": "Engraved band", "category": "jewelry",
            "location": "Barton", "item_date": "2026-10-01",
        }
        for item_id, token, original in [
            (found_id, self.finder, FOUND_BOTTLE), (lost_id, self.owner, LOST_BOTTLE),
        ]:
            with self.subTest(item_id=item_id):
                match_id = self.matches(self.owner, lost_id)[0]["id"]
                response = self.call("PATCH", f"/api/items/{item_id}/", token, unrelated)
                self.assertEqual(response.status_code, 200)
                self.assertEqual(self.matches(self.owner, lost_id), [])
                with app.app_context():
                    self.assertIsNotNone(db.session.get(Match, match_id))
                self.assertEqual(self.call("POST", f"/api/matches/{match_id}/claims/", self.owner).status_code, 409)
                restored = {k: original[k] for k in unrelated}
                self.assertEqual(self.call("PATCH", f"/api/items/{item_id}/", token, restored).status_code, 200)
                restored_matches = self.matches(self.owner, lost_id)
                self.assertEqual(len(restored_matches), 1)
                self.assertEqual(restored_matches[0]["id"], match_id)
                self.assertEqual(len(self.notifications(self.owner, "new_match")), 1)

    def test_valid_match_keeps_id_updates_score_and_does_not_notify_again(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        before = self.matches(self.owner, lost_id)[0]
        response = self.call("PATCH", f"/api/items/{found_id}/", self.finder, {"title": LOST_BOTTLE["title"]})
        self.assertEqual(response.status_code, 200)
        after = self.matches(self.owner, lost_id)[0]
        self.assertEqual(before["id"], after["id"])
        self.assertNotEqual(before["score"], after["score"])
        self.assertEqual(len(self.notifications(self.owner, "new_match")), 1)

    def test_stale_claimed_match_stays_visible_after_either_report_is_edited(self):
        found_id, lost_id, claim = self.setup_claim()
        match_id = self.matches(self.owner, lost_id)[0]["id"]
        for item_id, token, original in [
            (found_id, self.finder, FOUND_BOTTLE), (lost_id, self.owner, LOST_BOTTLE),
        ]:
            with self.subTest(item_id=item_id):
                response = self.call("PATCH", f"/api/items/{item_id}/", token, {
                    "title": "Ring", "description": "Gold band", "category": "jewelry", "location": "Barton",
                })
                self.assertEqual(response.status_code, 200)
                visible = self.matches(self.owner, lost_id)
                self.assertEqual([m["id"] for m in visible], [match_id])
                self.assertEqual(visible[0]["claim_id"], claim["id"])
                self.call("PATCH", f"/api/items/{item_id}/", token, {
                    k: original[k] for k in ["title", "description", "category", "location"]
                })
        response = self.call("GET", f"/api/claims/{claim['id']}/", self.finder)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.get_json()["data"]["ownership_details"], LOST_BOTTLE["private_details"])

    def test_expired_reports_cannot_be_matched_or_claimed(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        match_id = self.matches(self.owner, lost_id)[0]["id"]
        for item_id in [found_id, lost_id]:
            with self.subTest(item_id=item_id):
                with app.app_context():
                    item = db.session.get(Item, item_id)
                    original_time = item.created_at
                    item.created_at = utc_now() - datetime.timedelta(days=91)
                    db.session.commit()
                visible = self.matches(self.owner, lost_id)
                # Existing match previews depend on the found report, not the
                # lost report's age. New claims still require fresh reports.
                self.assertEqual([m["id"] for m in visible], [] if item_id == found_id else [match_id])
                self.assertEqual(self.call("POST", f"/api/matches/{match_id}/claims/", self.owner).status_code, 409)
                with app.app_context():
                    db.session.get(Item, item_id).created_at = original_time
                    db.session.commit()

    def test_editing_expired_report_does_not_create_matches(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        with app.app_context():
            db.session.get(Item, found_id).created_at = utc_now() - datetime.timedelta(days=91)
            db.session.commit()
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        self.assertEqual(self.matches(self.owner, lost_id), [])
        self.call("PATCH", f"/api/items/{found_id}/", self.finder, {"title": "Blue bottle"})
        self.assertEqual(self.matches(self.owner, lost_id), [])
        with app.app_context():
            self.assertEqual(db.session.get(Item, lost_id).lost_matches, [])

    def test_editing_expired_report_keeps_saved_matches(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        match_id = self.matches(self.owner, lost_id)[0]["id"]
        for item_id, token in [(found_id, self.finder), (lost_id, self.owner)]:
            with self.subTest(item_id=item_id):
                with app.app_context():
                    db.session.get(Item, item_id).created_at = utc_now() - datetime.timedelta(days=91)
                    db.session.commit()
                response = self.call("PATCH", f"/api/items/{item_id}/", token, {"title": "Blue bottle"})
                self.assertEqual(response.status_code, 200)
                with app.app_context():
                    self.assertIsNotNone(db.session.get(Match, match_id))
                    self.assertEqual(Match.query.count(), 1)
        self.assertEqual(len(self.notifications(self.owner, "new_match")), 1)

    def test_recovered_lost_report_keeps_claim_access(self):
        _, lost_id, claim = self.setup_claim()
        match_id = self.matches(self.owner, lost_id)[0]["id"]
        response = self.call("POST", f"/api/items/{lost_id}/return/", self.owner)
        self.assertEqual(response.status_code, 200)
        visible = self.matches(self.owner, lost_id)
        self.assertEqual([m["id"] for m in visible], [match_id])
        self.assertEqual(visible[0]["claim_id"], claim["id"])
        self.assertEqual(self.call("GET", f"/api/claims/{claim['id']}/", self.owner).status_code, 200)

    def test_claims_stay_visible_for_every_claim_status_and_expired_report(self):
        found_id, lost_id, claim = self.setup_claim()
        with app.app_context():
            db.session.get(Item, found_id).created_at = utc_now() - datetime.timedelta(days=91)
            db.session.get(Item, lost_id).created_at = utc_now() - datetime.timedelta(days=91)
            db.session.commit()
        for status in ["pending", "approved", "declined", "withdrawn", "self_pickup"]:
            with self.subTest(status=status):
                with app.app_context():
                    db.session.get(Claim, claim["id"]).status = status
                    db.session.commit()
                response = self.call("PATCH", f"/api/items/{found_id}/", self.finder, {"title": "Blue bottle"})
                self.assertEqual(response.status_code, 200)
                self.assertEqual(self.matches(self.owner, lost_id)[0]["claim_id"], claim["id"])

    def test_returned_found_item_hides_only_unclaimed_matches(self):
        found_id, lost_id, claim = self.setup_claim()
        stranger_lost = self.create_item(self.stranger, LOST_BOTTLE)
        self.assertEqual(len(self.matches(self.stranger, stranger_lost)), 1)
        self.call("POST", f"/api/items/{found_id}/return/", self.finder)
        self.assertEqual(self.matches(self.stranger, stranger_lost), [])
        self.assertEqual(self.matches(self.owner, lost_id)[0]["claim_id"], claim["id"])

    def test_register_rejects_bad_input(self):
        dup = self.client.post(
            "/api/register/",
            json={"name": "X", "email": "FF1@cornell.edu", "password": "password123"},
        )
        self.assertEqual(dup.status_code, 409)
        gmail = self.client.post(
            "/api/register/",
            json={"name": "X", "email": "x@gmail.com", "password": "password123"},
        )
        self.assertEqual(gmail.status_code, 400)
        missing = self.client.post("/api/register/", json={"email": "y@cornell.edu"})
        self.assertEqual(missing.status_code, 400)
        not_json = self.client.post("/api/register/", data="hello")
        self.assertEqual(not_json.status_code, 400)

    def test_login_and_password_not_exposed(self):
        bad = self.client.post("/api/login/", json={"email": "ff1@cornell.edu", "password": "nope"})
        self.assertEqual(bad.status_code, 401)
        good = self.client.post(
            "/api/login/", json={"email": "ff1@cornell.edu", "password": "password123"}
        )
        self.assertEqual(good.status_code, 200)
        user = good.get_json()["data"]["user"]
        self.assertNotIn("password_hash", user)
        self.assertNotIn("session_token", user)

    def test_auth_required(self):
        self.assertEqual(self.call("GET", "/api/users/me/items/").status_code, 401)
        self.assertEqual(self.call("GET", "/api/notifications/").status_code, 401)
        self.assertEqual(self.call("GET", "/api/users/me/", "made-up-token").status_code, 401)

    def test_logout_invalidates_token(self):
        self.assertEqual(self.call("POST", "/api/logout/", self.finder).status_code, 200)
        self.assertEqual(self.call("GET", "/api/users/me/", self.finder).status_code, 401)

    def test_account_counts(self):
        self.create_item(self.finder, FOUND_BOTTLE)
        self.create_item(self.finder, LOST_BOTTLE)
        me = self.call("GET", "/api/users/me/", self.finder).get_json()["data"]
        self.assertEqual(me["lost_count"], 1)
        self.assertEqual(me["found_count"], 1)

    def test_options(self):
        options = self.call("GET", "/api/options/").get_json()["data"]
        self.assertIn("Barton Hall Lost & Found", options["desk_locations"])
        self.assertEqual(options["custody_types"], ["desk", "keeping", "left"])

    # -- creating reports --

    def test_create_item_validation(self):
        bad_category = dict(FOUND_BOTTLE, category="spaceship")
        self.assertEqual(self.call("POST", "/api/items/", self.finder, bad_category).status_code, 400)
        bad_date = dict(FOUND_BOTTLE, item_date="Nov 19")
        self.assertEqual(self.call("POST", "/api/items/", self.finder, bad_date).status_code, 400)
        no_title = dict(FOUND_BOTTLE, title="  ")
        self.assertEqual(self.call("POST", "/api/items/", self.finder, no_title).status_code, 400)

    def test_lost_report_needs_private_details(self):
        no_details = dict(LOST_BOTTLE)
        del no_details["private_details"]
        self.assertEqual(self.call("POST", "/api/items/", self.owner, no_details).status_code, 400)
        response = self.call("POST", "/api/items/", self.owner, LOST_BOTTLE)
        self.assertEqual(response.status_code, 201)
        data = response.get_json()["data"]
        self.assertEqual(data["private_details"], LOST_BOTTLE["private_details"])
        self.assertIsNotNone(data["created_at"])

    def test_found_report_needs_valid_custody(self):
        no_custody = dict(FOUND_BOTTLE)
        del no_custody["custody_type"]
        self.assertEqual(self.call("POST", "/api/items/", self.finder, no_custody).status_code, 400)
        bad_custody = dict(FOUND_BOTTLE, custody_type="hidden")
        self.assertEqual(self.call("POST", "/api/items/", self.finder, bad_custody).status_code, 400)
        bad_desk = dict(FOUND_BOTTLE, custody_type="desk", desk_location="My dorm")
        self.assertEqual(self.call("POST", "/api/items/", self.finder, bad_desk).status_code, 400)
        desk = dict(FOUND_BOTTLE, custody_type="desk", desk_location="Barton Hall Lost & Found")
        data = self.call("POST", "/api/items/", self.finder, desk).get_json()["data"]
        self.assertEqual(data["custody_type"], "desk")
        self.assertEqual(data["desk_location"], "Barton Hall Lost & Found")

    # -- no browsing --

    def test_no_public_browsing(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)

        # The old browse route is gone
        self.assertEqual(self.call("GET", "/api/items/", self.stranger).status_code, 405)
        # Nobody can open someone else's report by id
        self.assertEqual(self.call("GET", f"/api/items/{found_id}/", self.owner).status_code, 403)
        self.assertEqual(self.call("GET", f"/api/items/{lost_id}/", self.finder).status_code, 403)
        self.assertEqual(self.call("GET", f"/api/items/{lost_id}/matches/", self.stranger).status_code, 403)
        # Finders don't get to see lost reports through matches
        self.assertEqual(self.call("GET", f"/api/items/{found_id}/matches/", self.finder).status_code, 400)
        # You only list your own items
        mine = self.call("GET", "/api/users/me/items/", self.stranger).get_json()["data"]
        self.assertEqual(mine, [])

    # -- private details --

    def test_private_details_cannot_be_edited(self):
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        url = f"/api/items/{lost_id}/"
        changed = self.call("PATCH", url, self.owner, {"private_details": "Frog sticker"})
        self.assertEqual(changed.status_code, 400)
        # Nonsensitive fields can still be edited
        edited = self.call("PATCH", url, self.owner, {"location": "Olin Library basement"})
        self.assertEqual(edited.status_code, 200)
        data = edited.get_json()["data"]
        self.assertEqual(data["location"], "Olin Library basement")
        self.assertEqual(data["private_details"], LOST_BOTTLE["private_details"])

    # -- matching --

    def test_matching_when_lost_report_comes_second(self):
        self.create_item(self.finder, FOUND_BOTTLE)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)

        matches = self.matches(self.owner, lost_id)
        self.assertEqual(len(matches), 1)
        preview = matches[0]["found_item"]
        self.assertEqual(preview["title"], "Blue water bottle")
        self.assertGreater(matches[0]["score"], 60)
        self.assertIsNone(matches[0]["claim_id"])
        # Text-only preview: no description, photos, or finder
        self.assertNotIn("description", preview)
        self.assertNotIn("photos", preview)
        self.assertNotIn("user", preview)
        self.assertEqual(len(self.notifications(self.owner, "new_match")), 1)
        # The finder is never told about lost reports
        self.assertEqual(self.notifications(self.finder, "new_match"), [])

    def test_matching_when_found_report_comes_second(self):
        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        self.assertEqual(self.matches(self.owner, lost_id), [])
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        self.assertEqual(len(self.matches(self.owner, lost_id)), 1)
        self.assertEqual(len(self.notifications(self.owner, "new_match")), 1)

        # Editing either report re-runs matching but never duplicates
        self.call("PATCH", f"/api/items/{found_id}/", self.finder, {"title": "Blue Hydro Flask bottle"})
        self.call("PATCH", f"/api/items/{lost_id}/", self.owner, {"description": "Blue bottle"})
        self.assertEqual(len(self.matches(self.owner, lost_id)), 1)
        self.assertEqual(len(self.notifications(self.owner, "new_match")), 1)

    def test_multiple_matches_ranked_and_weak_ones_left_out(self):
        self.create_item(self.finder, FOUND_BOTTLE)
        similar = dict(FOUND_BOTTLE, title="Blue bottle", description="Metal bottle",
                       location="Olin Library lobby", item_date="2026-11-20")
        self.create_item(self.stranger, similar)
        # Same category but nothing else in common: not enough to be a match
        gray = dict(FOUND_BOTTLE, title="Gray thermos", description="Plastic",
                    location="Gates Hall", item_date="2026-11-01")
        self.create_item(self.stranger, gray)
        keys = dict(FOUND_BOTTLE, title="Car keys", description="Toyota key", category="keys",
                    location="Duffield Hall")
        self.create_item(self.finder, keys)
        lost_id = self.create_item(self.owner, LOST_BOTTLE)

        titles = [m["found_item"]["title"] for m in self.matches(self.owner, lost_id)]
        self.assertEqual(titles, ["Blue water bottle", "Blue bottle"])

    # -- claims --

    def test_claim_locks_a_snapshot(self):
        found_id, lost_id, claim = self.setup_claim()
        lost = self.call("GET", f"/api/items/{lost_id}/", self.owner).get_json()["data"]

        self.assertEqual(claim["status"], "pending")
        self.assertEqual(claim["ownership_details"], LOST_BOTTLE["private_details"])
        self.assertEqual(claim["lost_report_submitted_at"], lost["created_at"])
        self.assertIsNotNone(claim["created_at"])
        self.assertEqual(self.matches(self.owner, lost_id)[0]["claim_id"], claim["id"])

        # Claiming again is blocked
        self.assertEqual(self.claim(self.owner, lost_id).status_code, 409)
        # Someone else can't use the owner's match
        match_id = self.matches(self.owner, lost_id)[0]["id"]
        self.assertEqual(self.call("POST", f"/api/matches/{match_id}/claims/", self.stranger).status_code, 403)
        self.assertEqual(self.call("POST", "/api/matches/999/claims/", self.owner).status_code, 404)

        # Withdrawing keeps the record, so they can't claim again with new details
        withdrawn = self.call("DELETE", f"/api/claims/{claim['id']}/", self.owner)
        self.assertEqual(withdrawn.get_json()["data"]["status"], "withdrawn")
        self.assertEqual(self.claim(self.owner, lost_id).status_code, 409)

    def test_deleting_lost_report_keeps_claim_and_blocks_reclaim(self):
        found_id, lost_id, claim = self.setup_claim()
        self.assertEqual(self.call("DELETE", f"/api/items/{lost_id}/", self.owner).status_code, 200)
        kept = self.call("GET", f"/api/claims/{claim['id']}/", self.finder).get_json()["data"]
        self.assertEqual(kept["ownership_details"], LOST_BOTTLE["private_details"])

        better = dict(LOST_BOTTLE, private_details="Copied from the photo")
        new_lost_id = self.create_item(self.owner, better)
        self.assertEqual(self.claim(self.owner, new_lost_id).status_code, 409)

    def test_who_can_see_a_claim(self):
        found_id, _, claim = self.setup_claim()
        # The stranger also lost a similar bottle and claims it
        stranger_lost = self.create_item(self.stranger, dict(LOST_BOTTLE, private_details="No stickers"))
        stranger_claim = self.claim(self.stranger, stranger_lost).get_json()["data"]

        url = f"/api/claims/{claim['id']}/"
        self.assertEqual(self.call("GET", url, self.owner).status_code, 200)
        self.assertEqual(self.call("GET", url, self.stranger).status_code, 403)
        finder_view = self.call("GET", url, self.finder).get_json()["data"]
        self.assertEqual(finder_view["ownership_details"], LOST_BOTTLE["private_details"])
        self.assertEqual(finder_view["claimant"]["name"], "Owen")

        submitted = self.call("GET", "/api/claims/submitted/", self.stranger).get_json()["data"]
        self.assertEqual([c["id"] for c in submitted], [stranger_claim["id"]])
        received = self.call("GET", "/api/claims/received/", self.finder).get_json()["data"]
        self.assertEqual(len(received), 2)
        self.assertEqual(self.call("GET", f"/api/items/{found_id}/claims/", self.owner).status_code, 403)
        self.assertEqual(len(self.notifications(self.finder, "claim_received")), 2)

    # -- photos --

    def test_photos_only_after_claiming(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        photo = self.upload(found_id, self.finder).get_json()["data"]
        photo_url = photo["url"]
        lost_id = self.create_item(self.owner, LOST_BOTTLE)

        # Before claiming: no photo in the preview, and the file is blocked
        self.assertNotIn("photos", self.matches(self.owner, lost_id)[0]["found_item"])
        self.assertEqual(self.call("GET", photo_url, self.owner).status_code, 403)
        self.assertEqual(self.call("GET", photo_url, self.stranger).status_code, 403)
        self.assertEqual(self.call("GET", photo_url).status_code, 401)
        # The finder can see their own photo
        own = self.call("GET", photo_url, self.finder)
        self.assertEqual(own.status_code, 200)
        own.close()

        # After claiming: the claim shows the description and photos
        claim = self.claim(self.owner, lost_id).get_json()["data"]
        self.assertEqual(claim["item"]["description"], FOUND_BOTTLE["description"])
        self.assertEqual(claim["item"]["photos"][0]["url"], photo_url)
        unlocked = self.call("GET", photo_url, self.owner)
        self.assertEqual(unlocked.status_code, 200)
        unlocked.close()
        self.assertEqual(self.call("GET", photo_url, self.stranger).status_code, 403)

    def test_photo_upload_rules(self):
        item_id = self.create_item(self.finder, FOUND_BOTTLE)
        self.assertEqual(self.upload(item_id, self.owner).status_code, 403)
        self.assertEqual(self.upload(item_id, self.finder, "notes.txt").status_code, 400)
        too_big = b"0" * (6 * 1024 * 1024)
        self.assertEqual(self.upload(item_id, self.finder, data=too_big).status_code, 413)

        for _ in range(5):
            self.assertEqual(self.upload(item_id, self.finder).status_code, 201)
        self.assertEqual(self.upload(item_id, self.finder).status_code, 409)

        item = self.call("GET", f"/api/items/{item_id}/", self.finder).get_json()["data"]
        self.assertEqual(len(item["photos"]), 5)
        photo_id = item["photos"][0]["id"]
        url = f"/api/items/{item_id}/photos/{photo_id}/"
        self.assertEqual(self.call("DELETE", url, self.owner).status_code, 403)
        self.assertEqual(self.call("DELETE", url, self.finder).status_code, 200)
        self.assertEqual(self.call("GET", f"/api/photos/{photo_id}/", self.finder).status_code, 404)

    # -- custody: keeping --

    def test_finder_reviews_claims_on_items_they_keep(self):
        found_id, _, claim_1 = self.setup_claim()
        stranger_lost = self.create_item(self.stranger, dict(LOST_BOTTLE, private_details="No stickers"))
        claim_2 = self.claim(self.stranger, stranger_lost).get_json()["data"]
        url_1 = f"/api/claims/{claim_1['id']}/"
        url_2 = f"/api/claims/{claim_2['id']}/"

        self.assertEqual(self.call("PATCH", url_1, self.owner, {"status": "approved"}).status_code, 403)
        self.assertEqual(self.call("PATCH", url_1, self.finder, {"status": "maybe"}).status_code, 400)
        approved = self.call("PATCH", url_1, self.finder, {"status": "approved"})
        self.assertEqual(approved.status_code, 200)
        self.assertIsNotNone(approved.get_json()["data"]["conversation_id"])
        self.assertEqual(len(self.notifications(self.owner, "claim_approved")), 1)

        self.assertEqual(self.call("PATCH", url_2, self.finder, {"status": "approved"}).status_code, 409)
        self.assertEqual(self.call("PATCH", url_1, self.finder, {"status": "declined"}).status_code, 409)
        self.assertEqual(self.call("PATCH", url_2, self.finder, {"status": "declined"}).status_code, 200)
        self.assertEqual(len(self.notifications(self.stranger, "claim_declined")), 1)

    # -- custody: desk --

    def test_desk_claims_are_checked_in_person(self):
        desk = dict(FOUND_BOTTLE, custody_type="desk", desk_location="Olin Library")
        _, _, claim = self.setup_claim(desk)

        self.assertEqual(claim["status"], "self_pickup")
        self.assertEqual(claim["pickup"]["desk_location"], "Olin Library")
        self.assertEqual(len(claim["pickup"]["reference_code"]), 6)
        self.assertIn(claim["reference_code"], claim["pickup"]["instructions"])
        self.assertIsNone(claim["conversation_id"])

        url = f"/api/claims/{claim['id']}/"
        self.assertEqual(self.call("PATCH", url, self.finder, {"status": "approved"}).status_code, 400)
        # The finder isn't the one checking, so they don't see the private details
        finder_view = self.call("GET", url, self.finder).get_json()["data"]
        self.assertIsNone(finder_view["ownership_details"])

    # -- custody: left --

    def test_left_items_need_no_approval(self):
        left = dict(FOUND_BOTTLE, custody_type="left")
        found_id, _, claim = self.setup_claim(left)

        self.assertEqual(claim["status"], "self_pickup")
        self.assertEqual(claim["pickup"]["location"], FOUND_BOTTLE["location"])
        self.assertIn("may no longer be there", claim["pickup"]["instructions"])
        self.assertEqual(
            self.call("PATCH", f"/api/claims/{claim['id']}/", self.finder, {"status": "approved"}).status_code,
            400,
        )
        # A second person can also claim it, since nobody approves claims
        stranger_lost = self.create_item(self.stranger, dict(LOST_BOTTLE, private_details="No stickers"))
        self.assertEqual(self.claim(self.stranger, stranger_lost).status_code, 201)
        self.assertEqual(self.call("GET", "/api/conversations/", self.owner).get_json()["data"], [])

    def test_custody_can_only_change_before_claims(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        url = f"/api/items/{found_id}/"
        bad = self.call("PATCH", url, self.finder, {"custody_type": "desk"})
        self.assertEqual(bad.status_code, 400)
        moved = self.call("PATCH", url, self.finder,
                          {"custody_type": "desk", "desk_location": "Barton Hall Lost & Found"})
        self.assertEqual(moved.get_json()["data"]["desk_location"], "Barton Hall Lost & Found")

        lost_id = self.create_item(self.owner, LOST_BOTTLE)
        self.claim(self.owner, lost_id)
        self.assertEqual(self.call("PATCH", url, self.finder, {"custody_type": "keeping"}).status_code, 409)

    # -- messaging --

    def test_no_conversation_before_approval(self):
        self.setup_claim()
        self.assertEqual(self.call("GET", "/api/conversations/", self.owner).get_json()["data"], [])
        self.assertEqual(self.call("GET", "/api/conversations/", self.finder).get_json()["data"], [])

    def test_messaging_between_finder_and_claimant_only(self):
        _, conversation_id = self.approved_conversation()
        url = f"/api/conversations/{conversation_id}/messages/"

        sent = self.call("POST", url, self.owner, {"content": "Meet at Olin at 3?"})
        self.assertEqual(sent.status_code, 201)
        self.call("POST", url, self.owner, {"content": "Or 4?"})
        self.assertEqual(self.call("POST", url, self.finder, {"content": "Sure"}).status_code, 201)
        self.assertEqual(self.call("POST", url, self.finder, {"content": ""}).status_code, 400)

        self.assertEqual(self.call("GET", url, self.stranger).status_code, 403)
        self.assertEqual(self.call("POST", url, self.stranger, {"content": "hi"}).status_code, 403)

        messages = self.call("GET", url, self.owner).get_json()["data"]
        self.assertEqual([m["content"] for m in messages], ["Meet at Olin at 3?", "Or 4?", "Sure"])
        conversations = self.call("GET", "/api/conversations/", self.owner).get_json()["data"]
        self.assertEqual(conversations[0]["other_user"]["name"], "Fiona")
        self.assertEqual(conversations[0]["last_message"]["content"], "Sure")

        # Two unread messages from the owner make only one notification for the finder
        message_notes = self.notifications(self.finder, "new_message")
        self.assertEqual(len(message_notes), 1)
        self.assertEqual(message_notes[0]["conversation_id"], conversation_id)

    # -- notifications --

    def test_notifications_can_be_marked_read(self):
        self.create_item(self.finder, FOUND_BOTTLE)
        self.create_item(self.owner, LOST_BOTTLE)
        self.create_item(self.owner, dict(LOST_BOTTLE, title="Blue bottle"))
        notes = self.notifications(self.owner)
        self.assertEqual(len(notes), 2)

        url = f"/api/notifications/{notes[0]['id']}/read/"
        self.assertEqual(self.call("POST", url, self.stranger).status_code, 404)
        self.assertTrue(self.call("POST", url, self.owner).get_json()["data"]["read"])
        unread = self.call("GET", "/api/notifications/?unread=true", self.owner).get_json()["data"]
        self.assertEqual(len(unread), 1)
        self.call("POST", "/api/notifications/read-all/", self.owner)
        self.assertEqual(self.call("GET", "/api/notifications/?unread=true", self.owner).get_json()["data"], [])

    def test_keeping_reminder_sent_once(self):
        found_id = self.create_item(self.finder, FOUND_BOTTLE)
        self.assertEqual(self.notifications(self.finder, "keeping_reminder"), [])
        with app.app_context():
            item = db.session.get(Item, found_id)
            item.created_at = item.created_at - datetime.timedelta(days=8)
            db.session.commit()
        self.assertEqual(len(self.notifications(self.finder, "keeping_reminder")), 1)
        self.assertEqual(len(self.notifications(self.finder, "keeping_reminder")), 1)

    # -- returned and deleted items --

    def test_return_flow(self):
        found_id, lost_id, claim = self.setup_claim()
        url = f"/api/items/{found_id}/return/"
        self.assertEqual(self.call("POST", url, self.owner).status_code, 403)
        returned = self.call("POST", url, self.finder)
        self.assertEqual(returned.status_code, 200)
        self.assertEqual(returned.get_json()["data"]["status"], "returned")
        self.assertIsNotNone(returned.get_json()["data"]["returned_at"])
        self.assertEqual(self.call("POST", url, self.finder).status_code, 409)

        # Claimant is told and can still navigate to their existing claim.
        self.assertEqual(len(self.notifications(self.owner, "item_returned")), 1)
        self.assertEqual(self.matches(self.owner, lost_id)[0]["claim_id"], claim["id"])
        me = self.call("GET", "/api/users/me/", self.finder).get_json()["data"]
        self.assertEqual(me["returned_count"], 1)

    def test_delete_item_removes_claims_and_conversations(self):
        found_id, conversation_id = self.approved_conversation()
        self.call("POST", f"/api/conversations/{conversation_id}/messages/", self.owner, {"content": "hi"})
        self.assertEqual(self.call("DELETE", f"/api/items/{found_id}/", self.finder).status_code, 200)
        self.assertEqual(self.call("GET", "/api/conversations/", self.owner).get_json()["data"], [])
        self.assertEqual(self.call("GET", "/api/claims/submitted/", self.owner).get_json()["data"], [])


if __name__ == "__main__":
    unittest.main()
