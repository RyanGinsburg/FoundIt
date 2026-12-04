"""Run a live HTTP walkthrough using a temporary database and upload folder.

From the repository root: backend/venv/bin/python backend/demo_backend.py
No existing accounts, reports, or running servers are changed.
"""

import base64
import datetime
import json
import os
from pathlib import Path
import tempfile
import threading
import urllib.error
import urllib.request

from werkzeug.serving import WSGIRequestHandler, make_server


class QuietHandler(WSGIRequestHandler):
    def log(self, *args, **kwargs):
        pass


def main():
    with tempfile.TemporaryDirectory(prefix="foundit-demo-") as folder:
        os.environ["DB_FILENAME"] = str(Path(folder) / "demo.db")
        os.environ["UPLOAD_FOLDER"] = str(Path(folder) / "uploads")
        # Configure the isolated database before importing the application.
        from app import app
        from db import Item, User, db, utc_now

        server = make_server("127.0.0.1", 0, app, request_handler=QuietHandler)
        base_url = f"http://127.0.0.1:{server.server_port}"
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()

        def call(method, path, token=None, body=None, expected=200, raw=None, content_type=None):
            headers = {}
            if token:
                headers["Authorization"] = f"Bearer {token}"
            if body is not None:
                raw = json.dumps(body).encode()
                content_type = "application/json"
            if content_type:
                headers["Content-Type"] = content_type
            request = urllib.request.Request(base_url + path, data=raw, headers=headers, method=method)
            try:
                response = urllib.request.urlopen(request, timeout=5)
            except urllib.error.HTTPError as error:
                response = error
            with response:
                data = response.read()
                if response.status != expected:
                    raise AssertionError(f"{method} {path}: expected {expected}, got {response.status}: {data!r}")
                print(f"  {method:6} {path} -> {response.status}")
                if "application/json" in response.headers.get("Content-Type", ""):
                    payload = json.loads(data)
                    return payload.get("data") if payload["success"] else payload
                return data

        try:
            print("FoundIt live backend demo (temporary data; your existing server is untouched)")
            print("\n1. Create two accounts; reject invalid Cornell emails")
            accounts = []
            for name in ["Finder", "Owner"]:
                accounts.append(call("POST", "/api/register/", body={
                    "name": name, "email": f"{name.lower()}@cornell.edu", "password": "demo-password123",
                }, expected=201))
            finder, owner = [account["session_token"] for account in accounts]
            for email in ["a b@cornell.edu", "a@other.com@cornell.edu"]:
                error = call("POST", "/api/register/", body={
                    "name": "Invalid", "email": email, "password": "demo-password123",
                }, expected=400)
                print(f"    Rejected {email!r}: {error['error']}")

            print("\n2. Report a found bottle and a lost bottle; get a private match preview")
            fields = {
                "title": "Blue water bottle", "description": "Blue Hydro Flask with stickers",
                "category": "water_bottle", "location": "Olin Library",
                "item_date": datetime.date.today().isoformat(),
            }
            found = call("POST", "/api/items/", finder, dict(fields, type="found", custody_type="keeping"), 201)
            lost = call("POST", "/api/items/", owner, dict(
                fields, type="lost", private_details="Bear sticker on the bottom, dent near the lid",
            ), 201)
            found_path = f"/api/items/{found['id']}/"
            match_path = f"/api/items/{lost['id']}/matches/"
            matches = call("GET", match_path, owner)
            assert len(matches) == 1
            preview = matches[0]["found_item"]
            assert "description" not in preview and "photos" not in preview
            print(f"    Match: {preview['title']}, score {matches[0]['score']}; description and photos hidden")

            print("\n3. Reject future-date edits without changing the report")
            error = call("PATCH", found_path, finder, {
                "item_date": (datetime.date.today() + datetime.timedelta(days=365)).isoformat(),
            }, 400)
            print(f"    {error['error']}")
            assert call("GET", found_path, finder)["item_date"] == fields["item_date"]

            print("\n4. Hide an unclaimed match when an edit makes the reports unrelated")
            old_match = matches[0]["id"]
            call("PATCH", found_path, finder, {
                "title": "Gold ring", "description": "Engraved band", "category": "jewelry", "location": "Barton",
            })
            assert call("GET", match_path, owner) == []
            call("POST", f"/api/matches/{old_match}/claims/", owner, expected=409)
            print("    Stale match is hidden, preserved in the database, and cannot receive a new claim")
            call("PATCH", found_path, finder, fields)
            match = call("GET", match_path, owner)[0]
            assert match["id"] == old_match
            assert sum(n["type"] == "new_match" for n in call("GET", "/api/notifications/", owner)) == 1
            print("    Restoring the report brings back the same match without another notification")

            print("\n5. Simulate a 91-day-old report; hide the match and block a claim")
            with app.app_context():
                item = db.session.get(Item, found["id"])
                submitted_at = item.created_at
                item.created_at = utc_now() - datetime.timedelta(days=91)
                db.session.commit()
            assert call("GET", match_path, owner) == []
            call("POST", f"/api/matches/{match['id']}/claims/", owner, expected=409)
            with app.app_context():
                db.session.get(Item, found["id"]).created_at = submitted_at
                db.session.commit()

            print("\n6. Upload a photo; block access until the owner submits a claim")
            png = base64.b64decode(
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a1XkAAAAASUVORK5CYII="
            )
            boundary = "foundit-demo-photo"
            upload = (
                f'--{boundary}\r\nContent-Disposition: form-data; name="photo"; filename="bottle.png"\r\n'
                'Content-Type: image/png\r\n\r\n'
            ).encode() + png + f"\r\n--{boundary}--\r\n".encode()
            photo = call("POST", found_path + "photos/", finder, expected=201, raw=upload,
                         content_type=f"multipart/form-data; boundary={boundary}")
            call("GET", photo["url"], owner, expected=403)
            call("GET", photo["url"], expected=401)
            claim = call("POST", f"/api/matches/{match['id']}/claims/", owner, expected=201)
            assert claim["ownership_details"] == lost["private_details"]
            assert claim["item"]["description"] == fields["description"]
            assert call("GET", photo["url"], owner) == png
            print(f"    Claim is {claim['status']}; original private details locked; photo unlocked")
            call("PATCH", found_path, finder, {
                "title": "Gold ring", "description": "Engraved band", "category": "jewelry", "location": "Barton",
            })
            assert call("GET", match_path, owner)[0]["claim_id"] == claim["id"]
            call("PATCH", found_path, finder, fields)
            print("    A finder edit that lowers the score keeps the claimed match visible")

            print("\n7. Finder approves the claim; both people can message")
            claim = call("PATCH", f"/api/claims/{claim['id']}/", finder, {"status": "approved"})
            messages_path = f"/api/conversations/{claim['conversation_id']}/messages/"
            call("POST", messages_path, owner, {"content": "Can I pick it up at Olin at 3?"}, 201)
            call("POST", messages_path, finder, {"content": "Sure, see you there!"}, 201)
            messages = call("GET", messages_path, owner)
            assert len(messages) == 2
            for message in messages:
                print(f"    {message['sender']['name']}: {message['content']}")

            print("\n8. Mark reports recovered/returned; keep the existing claim reachable")
            call("POST", f"/api/items/{lost['id']}/return/", owner)
            assert call("GET", match_path, owner)[0]["claim_id"] == claim["id"]
            assert call("POST", found_path + "return/", finder)["status"] == "returned"
            assert call("GET", match_path, owner)[0]["claim_id"] == claim["id"]
            assert any(n["type"] == "item_returned" for n in call("GET", "/api/notifications/", owner))

            print("\n9. Simulate a missing session expiration; reject it cleanly, then log in again")
            with app.app_context():
                db.session.get(User, accounts[1]["user"]["id"]).session_expiration = None
                db.session.commit()
            call("GET", "/api/users/me/", owner, expected=401)
            session = call("POST", "/api/login/", body={"email": "owner@cornell.edu", "password": "demo-password123"})
            assert call("GET", "/api/users/me/", session["session_token"])["name"] == "Owner"
            print("\nPASS: all demo checks passed. Temporary accounts, reports, and photos are removed.")
        finally:
            server.shutdown()
            worker.join()
            server.server_close()
            with app.app_context():
                db.session.remove()
                db.engine.dispose()


if __name__ == "__main__":
    main()
