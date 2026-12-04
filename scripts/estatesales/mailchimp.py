#!/usr/bin/env python3
"""
Mailchimp helper for the weekly estate sales email.

  mailchimp.py test <campaign_id> <email>[,<email>...]   send a test copy
  mailchimp.py send <campaign_id>                        send the campaign to the audience
  mailchimp.py resend-non-openers <campaign_id> <subject> create + send a resend to non-openers
  mailchimp.py status <campaign_id>                      print the campaign status

Needs MAILCHIMP_API_KEY in the environment. Prints a JSON result on the last line.
"""
import base64
import json
import os
import sys
import urllib.error
import urllib.request

KEY = os.environ.get("MAILCHIMP_API_KEY", "")
if not KEY:
    sys.exit("MAILCHIMP_API_KEY not set")
SERVER = KEY.split("-")[-1]
BASE = f"https://{SERVER}.api.mailchimp.com/3.0"
AUTH = "Basic " + base64.b64encode(f"anystring:{KEY}".encode()).decode()


def call(method, path, body=None):
    req = urllib.request.Request(
        BASE + path,
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": AUTH, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read().decode()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"detail": raw}


def fail(msg, data=None):
    print(f"❌ {msg}: {json.dumps(data) if data else ''}")
    print(json.dumps({"ok": False, "error": msg}))
    sys.exit(1)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    cmd, cid = sys.argv[1], sys.argv[2]

    if cmd == "status":
        code, d = call("GET", f"/campaigns/{cid}")
        if code != 200:
            fail("status lookup failed", d)
        print(json.dumps({"ok": True, "status": d.get("status"), "send_time": d.get("send_time"),
                          "subject": d.get("settings", {}).get("subject_line")}))

    elif cmd == "test":
        emails = sys.argv[3].split(",")
        code, d = call("POST", f"/campaigns/{cid}/actions/test", {"test_emails": emails, "send_type": "html"})
        if code not in (200, 204):
            fail("test email failed", d)
        print(f"✅ Test email sent to {', '.join(emails)}")
        print(json.dumps({"ok": True, "test_sent_to": emails}))

    elif cmd == "send":
        code, d = call("GET", f"/campaigns/{cid}")
        if code != 200:
            fail("status lookup failed", d)
        if d.get("status") == "sent":
            print("ℹ️  Campaign was already sent — not sending again")
            print(json.dumps({"ok": True, "already_sent": True}))
            return
        code, d = call("POST", f"/campaigns/{cid}/actions/send")
        if code not in (200, 204):
            fail("send failed", d)
        print(f"✅ Campaign {cid} sent")
        print(json.dumps({"ok": True, "sent": True}))

    elif cmd == "resend-non-openers":
        subject = sys.argv[3]
        code, d = call("GET", f"/campaigns/{cid}")
        if code != 200:
            fail("status lookup failed", d)
        if d.get("status") != "sent":
            fail(f"original campaign is '{d.get('status')}', not sent — nothing to resend")
        code, d = call("POST", f"/campaigns/{cid}/actions/create-resend", {"shortcut_type": "to_non_openers"})
        if code != 200:
            fail("create-resend failed", d)
        rid = d["id"]
        code, d = call("PATCH", f"/campaigns/{rid}", {"settings": {"subject_line": subject}})
        if code != 200:
            fail("setting resend subject failed", d)
        code, d = call("POST", f"/campaigns/{rid}/actions/send")
        if code not in (200, 204):
            fail("resend send failed", d)
        print(f"✅ Resend {rid} sent to non-openers with subject: {subject}")
        print(json.dumps({"ok": True, "resend_id": rid, "subject": subject}))

    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
