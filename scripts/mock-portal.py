#!/usr/bin/env python3
"""A stand-in for portal.winlab.tw's chat actions, for UI tests and screenshots on a simulator.

Made-up people and messages only, so no member's words or picture ever lands in a screenshot. It answers the
actions the app calls with the shapes of portal contract/actions.json, and keeps /api/events open with nothing on it.

    python3 scripts/mock-portal.py [port]     # default 8765

POST /test/push {"channel", "body"} sends a real push to the simulator SIM (xcrun simctl push), shaped as
the portal's, so a UI test can tap a notification.
"""

import json
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
NOW = datetime.now(timezone.utc).replace(microsecond=0)


def iso(at):
    return at.isoformat().replace("+00:00", "Z")


def person(pid, name, kind="member", avatar=None):
    return {"id": pid, "kind": kind, "display_name": name, "name": name, "note": None, "nickname": None,
            "handle": "helper" if kind == "agent" else None, "avatar": avatar, "self": False}


ME = person("00000000-0000-4000-8000-000000000001", "測試帳號")
PEOPLE = [
    person("00000000-0000-4000-8000-000000000002", "王小明", avatar="v1"),
    person("00000000-0000-4000-8000-000000000003", "陳美玲", avatar="v1"),
    person("00000000-0000-4000-8000-000000000004", "林大華"),
    person("00000000-0000-4000-8000-000000000005", "助理", kind="agent", avatar="v1"),
]
# Gradients as WebP, the format the portal stores avatars in (made with ImageMagick).
PICTURES = {
    PEOPLE[0]["id"]: "UklGRrAAAABXRUJQVlA4IKQAAADwBwCdASpgAGAAPm02mEmkIqIhIOgAgA2JaQLlL+gDfgtAjADF+QIlwidqgB4omIoNQZNkujxCTT7+CtrJLBb1jWbzIMWiGEQA/uhMH+P/+Wf+f3xd6nP/sW9nimX92VprlzGJvpttgx+l6B3WnGxL5zMUljetB+cRw3nLiUg/7AEiRLU+D3o2QzzsT95HAi91eT7rm/toH7byUqILJb0XChQAAA==",
    PEOPLE[1]["id"]: "UklGRpoAAABXRUJQVlA4II4AAADQBQCdASpgAGAAPm02mEmkIqIhIOgAgA2JaQE6Ar2VAAAg+Eu9GmukG2rVlajedKyA/lLD7uZoAP7vsda0Xv/gN18W0y//ggtqPTDimxtsWvFDgyKaq/eNMawQgQa1w+kOkPvcofJmuIo7+OWLwQ7InLOZkjqR9Idevj0ojscnaBUV7SfF3IeuZsdPjAAA",
    PEOPLE[3]["id"]: "UklGRowAAABXRUJQVlA4IIAAAABwBgCdASpgAGAAPm02mEmkIqIhIOgAgA2JaQLlL/K28A9VcDQmukG2qhLF2RCFwWckyoMD3Qia0zmWzwAA/usTGBmPuT9L3/+A/iX9gRSQqM37MiUazhnwBxOMZS/AViT4GozmJecrThR7mzuVJqG7MashvNBzUwMYsesGAAAAAA==",
}

LINES = [
    "早安，今天的會議改到下午兩點。", "收到！", "投影片我放在雲端了，大家有空看一下。",
    "實驗的數據跑完了嗎？", "還差最後一組，晚上應該會好。", "好，那我明天整理成表格。",
    "午餐要訂便當嗎？", "我要一個雞腿飯。", "排骨飯 +1", "我今天自己帶了。",
    "機房的冷氣好像怪怪的。", "我等等過去看看。", "已經報修了，下午會有人來。",
    "這篇論文的方法跟我們的很像，可以參考：\n1. 先做前處理\n2. 再訓練模型\n3. 最後比對結果",
    "謝謝分享！", "週五的報告順序有更新嗎？", "有，我晚點貼上來。", "辛苦了 🙏",
]


# Unique words the UI tests look for: the newest message, and one in the middle.
MARKS = {60: "這是最新的一則訊息", 30: "這是中間的一則訊息"}


def channel(cid, kind, name, minutes_ago, unread=0, mentions=0, peer=None, winlab=False, announcements=0,
            notify="all"):
    return {"id": cid, "kind": kind, "name": name, "peer": peer, "topic": None, "unread": unread,
            "mentions": mentions, "last_seq": 60, "last_read_seq": 60 - unread, "notify": notify,
            "archived": False, "last_at": iso(NOW - timedelta(minutes=minutes_ago)), "winlab": winlab,
            "announcements": announcements}


CHANNELS = [
    channel("10000000-0000-4000-8000-000000000001", "dm", PEOPLE[0]["display_name"], 3, unread=2, peer=PEOPLE[0]),
    channel("10000000-0000-4000-8000-000000000002", "public", "實驗討論", 8, unread=5),
    channel("10000000-0000-4000-8000-000000000003", "dm", PEOPLE[1]["display_name"], 25, peer=PEOPLE[1]),
    channel("10000000-0000-4000-8000-000000000004", "public", "WinLab", 40, unread=1, winlab=True,
            announcements=1),
    channel("10000000-0000-4000-8000-000000000005", "dm", PEOPLE[3]["display_name"], 90, peer=PEOPLE[3]),
    channel("10000000-0000-4000-8000-000000000006", "private", "論文讀書會", 180, unread=3, mentions=1),
    channel("10000000-0000-4000-8000-000000000007", "dm", PEOPLE[2]["display_name"], 600, peer=PEOPLE[2]),
    channel("10000000-0000-4000-8000-000000000008", "public", "便當", 1440, unread=12, notify="none"),
]


def messages_of(cid):
    c = next(c for c in CHANNELS if c["id"] == cid)
    voices = [c["peer"], ME] if c["peer"] else PEOPLE + [ME]
    out = []
    for seq in range(1, 61):
        # Runs of 1 to 3 messages by one person, a few minutes apart.
        who = voices[(seq // 3 + seq // 7) % len(voices)]
        at = NOW - timedelta(minutes=(61 - seq) * 4)
        out.append({"id": f"3{cid[-3:]}{cid[4:-4]}{seq:04d}", "seq": seq, "thread_root_id": None, "author": who,
                    "system": None, "origin": "human", "client": None, "body": MARKS.get(seq, LINES[seq % len(LINES)]),
                    "refs": [], "deleted": False, "at": iso(at), "edited_at": None, "reply_to": None,
                    "attachments": [], "call": None,
                    "reactions": [{"emoji": "👍", "count": 2, "mine": False}] if seq % 9 == 0 else []})
    return out


def run(name, body):
    if name == "whoami":
        return {"id": ME["id"], "name": ME["display_name"]}
    if name == "list_channels":
        return {"channels": CHANNELS, "browse": [], "self_dm": None, "stanny_dm": None,
                "me": {"kind": "user", "id": ME["id"]}}
    if name == "list_messages":
        every = messages_of(body["channel_id"])
        before = body.get("before_seq")
        shown = [m for m in every if before is None or m["seq"] < before][-int(body.get("limit", 50)):]
        return {"channel_id": body["channel_id"], "last_seq": 60, "last_read_seq": 60, "messages": shown}
    if name in ("get_member_avatar", "get_agent_avatar"):
        picture = PICTURES.get(body.get("user_id") or body.get("agent_id"))
        if not picture:
            return None
        return {"contentType": "image/webp", "version": "v1", "base64": picture}
    if name == "add_app_device":
        return {"id": "20000000-0000-4000-8000-000000000001"}
    if name == "list_calls":
        return {"calls": []}
    return {"ok": True}


def push(body):
    payload = {"aps": {"alert": {"title": "WinLab", "body": body["body"]}, "sound": "default"},
               "url": f"/chat/{body['channel']}"}
    sent = subprocess.run(["xcrun", "simctl", "push", os.environ["SIM"], "tw.winlab.app", "-"],
                          input=json.dumps(payload).encode(), capture_output=True)
    return {"ok": sent.returncode == 0, "error": sent.stderr.decode()}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        name = self.path.rsplit("/", 1)[-1]
        length = int(self.headers.get("content-length") or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        answer = push(body) if self.path == "/test/push" else run(name, body)
        data = json.dumps(answer, ensure_ascii=False).encode()
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path != "/api/events":
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        try:
            while True:
                self.wfile.write(b": keep-alive\n\n")
                self.wfile.flush()
                self.server.idle.wait(15)
        except OSError:
            pass

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    import threading

    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.daemon_threads = True
    server.idle = threading.Event()
    print(f"mock portal on http://127.0.0.1:{PORT}", flush=True)
    server.serve_forever()
