#!/usr/bin/env python3
"""A stand-in for portal.winlab.tw's chat actions, for UI tests and screenshots on a simulator.

Made-up people and messages only, so no member's words or picture ever lands in a screenshot. It answers the
actions the app calls with the shapes of portal contract/actions.json, and keeps /api/events open with nothing on it.

    python3 scripts/mock-portal.py [port]     # default 8765

POST /test/push {"channel", "body"} sends a real push to the simulator SIM (xcrun simctl push), shaped as
the portal's, so a UI test can tap a notification.
"""

import base64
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


RICH = "10000000-0000-4000-8000-000000000009"
LONG = "10000000-0000-4000-8000-000000000010"
SENIOR = person("00000000-0000-4000-8000-000000000006", "測試學長")
CHANNELS = [
    channel(RICH, "public", "聚餐", 1, unread=4),
    channel(LONG, "dm", SENIOR["display_name"], 600, peer=SENIOR),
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


def message(cid, seq, who, body, minutes_ago, **more):
    out = {"id": f"3{cid[-3:]}{cid[4:-4]}{seq:04d}", "seq": seq, "thread_root_id": None, "thread_title": None,
           "author": who, "system": None, "origin": "human", "client": None, "body": body, "refs": [],
           "deleted": False, "at": iso(NOW - timedelta(minutes=minutes_ago)), "edited_at": None, "reply_to": None,
           "attachments": [], "call": None, "reactions": [], "poll": None, "replies": None, "announcement": None,
           "task": None}
    out.update(more)
    return out


# The poll the UI test votes in: option ids, and the member's choice so far.
VOTES = {"open": ["40000000-0000-4000-8000-000000000001"]}
OPTIONS = [("40000000-0000-4000-8000-000000000001", "火鍋", 2), ("40000000-0000-4000-8000-000000000002", "燒肉", 1),
           ("40000000-0000-4000-8000-000000000003", "拉麵", 0)]


def voter(p):
    return {"id": p["id"], "display_name": p["display_name"], "name": p["display_name"], "avatar": p["avatar"]}


# The chat file route (/chat/files/<id>/full): the menu is a one-page PDF; the other file is gone (404).
MENU_FILE = "50000000-0000-4000-8000-000000000001"
MISSING_FILE = "50000000-0000-4000-8000-000000000002"


def pdf(text):
    """A one-page PDF that says `text`, with a correct cross-reference table."""
    stream = f"BT /F1 36 Tf 72 700 Td ({text}) Tj ET".encode()
    objects = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
               b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
               b"/Resources << /Font << /F1 5 0 R >> >> >>",
               b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream",
               b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
    out, offsets = bytearray(b"%PDF-1.4\n"), []
    for n, body in enumerate(objects, 1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % n + body + b"\nendobj\n"
    start = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    out += b"".join(b"%010d 00000 n \n" % o for o in offsets)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, start)
    return bytes(out)


def rich():
    """One message of every kind the website draws, by made-up people (issue 13, point 7)."""
    wang, chen, lin, helper = PEOPLE
    mine = VOTES["open"]
    poll = {"multiple": False, "closes_at": iso(NOW + timedelta(days=1)), "closed": False,
            "voters": 2 + len(mine),
            "options": [{"id": oid, "text": text, "count": base + (1 if oid in mine else 0), "mine": oid in mine,
                         "people": [voter(wang)]} for oid, text, base in OPTIONS]}
    closed = {"multiple": True, "closes_at": iso(NOW - timedelta(hours=3)), "closed": True, "voters": 4,
              "options": [{"id": "41000000-0000-4000-8000-000000000001", "text": "週四晚上", "count": 3,
                           "mine": True, "people": []},
                          {"id": "41000000-0000-4000-8000-000000000002", "text": "週五晚上", "count": 2,
                           "mine": False, "people": []}]}
    first = message(RICH, 3, wang, "週五聚餐吃什麼？", 120, poll=poll)
    return [
        message(RICH, 1, wang, "週五要聚餐嗎？", 124),
        message(RICH, 2, wang, "我先開個投票", 123),
        first,
        message(RICH, 4, chen, "火鍋好！", 118, reply_to={"id": first["id"], "seq": 3, "author": "王小明",
                "author_note": None, "text": "週五聚餐吃什麼？", "deleted": False},
                reactions=[{"emoji": "👍", "count": 2, "mine": True}, {"emoji": "❤️", "count": 1, "mine": False}]),
        message(RICH, 5, ME, "地點在這裡 https://maps.app.goo.gl/mock1", 40),
        message(RICH, 6, ME, "我也會帶飲料", 39),
        message(RICH, 7, lin, "今天的便當單", 30, refs=[{"kind": "bento", "id": "o1"}]),
        message(RICH, 8, lin, "週會與聚餐須知", 29, refs=[{"kind": "meeting", "id": "m1"}, {"kind": "wiki", "id": "w1"}]),
        message(RICH, 9, chen, "大家匯款後回報", 20, thread_title="整理聚餐費用",
                task={"status": "doing", "due_on": (NOW + timedelta(days=2)).strftime("%Y-%m-%d"),
                      "assignees": [voter(ME), voter(wang)]}, replies={"count": 3, "last_at": iso(NOW)}),
        message(RICH, 10, helper, "**提醒**：週五 18:00 在 `B09` 集合\n- 帶學生證\n- 帶水杯", 12,
                edited_at=iso(NOW - timedelta(minutes=10))),
        message(RICH, 11, wang, "", 8, attachments=[{"id": "50000000-0000-4000-8000-000000000001",
                "name": "聚餐菜單.pdf", "kind": "file", "content_type": "application/pdf", "width": None,
                "height": None}, {"id": MISSING_FILE, "name": "舊名單.docx", "kind": "file",
                "content_type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                "width": None, "height": None}]),
        message(RICH, 12, chen, "下次聚餐時間", 6, poll=closed),
        message(RICH, 13, ME, "上次的合照", 4, refs=[{"kind": "photo", "id": "p1"}]),
        message(RICH, 14, wang, "這是聚餐頻道最新的一則訊息", 2),
    ]


CARDS = {
    "bento": {"title": "好味便當", "detail": "雞腿飯 3、排骨飯 2", "look": "bento", "order": "o1", "open": True,
              "thumb": "/bento/restaurants/r1/menu-image?v=1"},
    "photo": {"title": "合照", "detail": "陳美玲，2 張", "look": "photo", "id": "p1", "tiles": ["p1", "p2"],
              "liked": False, "likes": 3},
    "meeting": {"title": "週會", "detail": "B09 會議室", "look": "meeting", "starts": iso(NOW + timedelta(days=1)),
                "ends": iso(NOW + timedelta(days=1, hours=1)), "cancelled": False, "now": iso(NOW)},
    "wiki": {"title": "聚餐須知", "detail": "集合地點、費用與報名方式"},
}


class Refusal(Exception):
    pass


# Long messages for how a bubble sets its words (issue 13): zyx-tw/app's ParagraphSample word for word, so the 2
# apps compare on the same text, then 3 paragraphs and a numbered list in mixed Chinese, English and numbers.
PARAGRAPHS = """新版已經裝到 iPhone 了，PR 也合併了。

泡泡裡的段落之間多了一點空白，每段的開頭一眼就看得到。
同一段裡的換行還是原本的行距。

Mac 和 iPhone 用同一個數值，改一個地方兩邊都會跟著變。

對照圖放在 dev.zyx.tw，上面是改之前，下面是改之後。

你有空再看一眼就好。"""
PERSON = "幫我看一下泡泡的間距\n\n段落之間太擠了\n分不出來哪裡換段"
MIXED = """測試帳號，GPU 機器的設定已經整理好了，也在 test-01 上驗過。想請你在 NAS 上分 2 次改，都只動 data-share 那個資料夾，放 VM 磁碟的 vm-disk-02 不用動。

第 1 次 (現在可以做，只加不減)：

1. NFS 權限加上 10.0.0.64，權限跟現有的 .84 一樣；.84 先留著。
2. 資料夾配額設 1536 GB。
3. 改好後跑一次 df -h，確認看得到 1.5 TB。

為什麼這樣改：.84 是所有機器共用的出口，所以 NAS 分不出是誰。之後會讓這台機器單獨用 .64 出去，其他機器就算繞過防火牆也掛不上。"""


def long_messages():
    return [
        message(LONG, 1, SENIOR, PARAGRAPHS, 30),
        message(LONG, 2, ME, PERSON, 29),
        message(LONG, 3, SENIOR, MIXED, 28),
    ]


def messages_of(cid):
    if cid == RICH:
        return rich()
    if cid == LONG:
        return long_messages()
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
    if c["winlab"]:
        out[57].update(thread_title="實驗室大掃除", body="週六早上 9 點大掃除，請大家準時到。",
                       announcement={"id": "60000000-0000-4000-8000-000000000001", "unread": True, "readers": None})
    return out


def run(name, body):
    if name == "whoami":
        return {"id": ME["id"], "name": ME["display_name"]}
    if name == "mark_channel_read":
        c = next(c for c in CHANNELS if c["id"] == body["channel_id"])
        c["last_read_seq"] = max(c["last_read_seq"], body.get("seq", 0))
        newest = messages_of(c["id"])[-1]["seq"]
        c["unread"] = 0 if c["last_read_seq"] >= newest else max(0, c["last_seq"] - c["last_read_seq"])
        return {"ok": True}
    if name == "list_channels":
        return {"channels": CHANNELS, "browse": [], "self_dm": None, "stanny_dm": None,
                "me": {"kind": "user", "id": ME["id"]}}
    if name == "list_messages":
        every = messages_of(body["channel_id"])
        before = body.get("before_seq")
        shown = [m for m in every if before is None or m["seq"] < before][-int(body.get("limit", 50)):]
        last = every[-1]["seq"]
        return {"channel_id": body["channel_id"], "last_seq": last, "last_read_seq": last, "messages": shown}
    if name == "vote_poll":
        VOTES["open"] = body.get("option_ids", [])
        return {"ok": True}
    if name == "get_card":
        if body["kind"] not in CARDS:
            raise Refusal("你看不到這張卡片")
        return {"kind": body["kind"], "id": body["id"], "href": f"/{body['kind']}/{body['id']}",
                "card": CARDS[body["kind"]], "object": None}
    if name == "get_map_place":
        return {"place": {"query": "24.7869,120.9975", "name": "工程三館", "cid": None}}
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
        try:
            answer = push(body) if self.path == "/test/push" else run(name, body)
            data, status = json.dumps(answer, ensure_ascii=False).encode(), 200
        except Refusal as said:
            data, status = json.dumps({"error": str(said)}, ensure_ascii=False).encode(), 400
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        # Card pictures: the portal serves them to the app's token; without one it sends the browser to sign in.
        if self.path.startswith(("/gallery/media/", "/bento/restaurants/")):
            if not self.headers.get("authorization", "").startswith("Bearer "):
                self.send_response(307)
                self.send_header("location", "/login")
                self.end_headers()
                return
            data = base64.b64decode(PICTURES[PEOPLE[1 if self.path.startswith("/gallery") else 0]["id"]])
            self.send_response(200)
            self.send_header("content-type", "image/webp")
            self.send_header("content-length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        # Chat files: the app's token only, as the portal's mediaActor; the bytes as a download.
        if self.path.startswith("/chat/files/"):
            if not self.headers.get("authorization", "").startswith("Bearer "):
                self.send_error(401)
                return
            if self.path != f"/chat/files/{MENU_FILE}/full":
                self.send_error(404)
                return
            data = pdf("Hot pot 500, BBQ 650")
            self.send_response(200)
            self.send_header("content-type", "application/octet-stream")
            self.send_header("content-length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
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
