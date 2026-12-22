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
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
NOW = datetime.now(timezone.utc).replace(microsecond=0)


def iso(at):
    return at.isoformat().replace("+00:00", "Z")


def person(pid, name, kind="member", avatar=None):
    return {"id": pid, "kind": kind, "display_name": name, "name": name, "note": None, "nickname": None,
            "handle": "helper" if kind == "agent" else None, "avatar": avatar, "self": False}


ME = person("00000000-0000-4000-8000-000000000001", "測試帳號", avatar="v1")
ME_ACCOUNT = {"email": "test@example.com", "username": "test"}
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
PICTURES[ME["id"]] = PICTURES[PEOPLE[1]["id"]]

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
READING = "10000000-0000-4000-8000-000000000006"
LONG = "10000000-0000-4000-8000-000000000010"
SENIOR = person("00000000-0000-4000-8000-000000000006", "測試學長")
CHANNELS = [
    channel(RICH, "public", "聚餐", 1, unread=4),
    {**channel(LONG, "dm", SENIOR["display_name"], 600, peer=SENIOR), "last_seq": 3, "last_read_seq": 3},
    channel("10000000-0000-4000-8000-000000000001", "dm", PEOPLE[0]["display_name"], 3, unread=2, peer=PEOPLE[0]),
    channel("10000000-0000-4000-8000-000000000002", "public", "實驗討論", 8, unread=5),
    channel("10000000-0000-4000-8000-000000000003", "dm", PEOPLE[1]["display_name"], 25, peer=PEOPLE[1]),
    channel("10000000-0000-4000-8000-000000000004", "public", "WinLab", 40, unread=1, winlab=True,
            announcements=1),
    channel("10000000-0000-4000-8000-000000000005", "dm", PEOPLE[3]["display_name"], 90, peer=PEOPLE[3]),
    channel(READING, "private", "論文讀書會", 180, unread=3, mentions=1),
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


# Today: one open lunch order, today's meetings and the door, in Taipei's today. The member has not ordered yet and
# must rate their last bento first, as the portal asks; the door only counts its openings (GET /test/state).
TAIPEI = timezone(timedelta(hours=8))
TODAY_DATE = datetime.now(TAIPEI).strftime("%Y-%m-%d")
ORDER = "70000000-0000-4000-8000-000000000001"
MENU = [("71000000-0000-4000-8000-000000000001", "飯類", "雞腿飯", 110, 4.5),
        ("71000000-0000-4000-8000-000000000002", "飯類", "排骨飯", 100, 4.2),
        ("71000000-0000-4000-8000-000000000003", "飯類", "鯖魚飯", 105, None),
        ("71000000-0000-4000-8000-000000000004", "麵類", "牛肉麵", 130, 4.0),
        ("71000000-0000-4000-8000-000000000005", "麵類", "麻醬麵", 60, 3.8)]
GROUPS = [{"id": "72000000-0000-4000-8000-000000000001", "name": "飯量", "required": True, "multiple": False,
           "values": [{"id": "72100000-0000-4000-8000-000000000001", "label": "正常", "priceDelta": 0},
                      {"id": "72100000-0000-4000-8000-000000000002", "label": "少飯", "priceDelta": 0}]},
          {"id": "72000000-0000-4000-8000-000000000002", "name": "加點", "required": False, "multiple": True,
           "values": [{"id": "72100000-0000-4000-8000-000000000003", "label": "加蛋", "priceDelta": 10},
                      {"id": "72100000-0000-4000-8000-000000000004", "label": "加菜", "priceDelta": 15}]}]
# Everyone in the lab, as list_members gives them: the people of the chat and a few more, some without a picture.
MEMBERS = [ME, *PEOPLE[:3], SENIOR] + [person(f"00000000-0000-4000-8000-0000000001{i:02d}", name)
                                       for i, name in enumerate(["張雅婷", "李志豪", "黃淑芬", "吳建宏"])]
STATE = {"door": 0, "lines": [], "to_rate": True}
OTHERS = [(PEOPLE[0], "雞腿飯", 110), (PEOPLE[1], "排骨飯", 100), (PEOPLE[2], "牛肉麵", 130)]


def bento_order(_):
    lines = [{"id": f"73000000-0000-4000-8000-00000000000{i}", "userId": who["id"], "member": who["display_name"],
              "menuItemId": None, "name": dish, "options": [], "price": cost, "createdAt": iso(NOW)}
             for i, (who, dish, cost) in enumerate(OTHERS)] + STATE["lines"]
    totals = {}
    for line in lines:
        totals[line["userId"], line["member"]] = totals.get((line["userId"], line["member"]), 0) + line["price"]
    return {"order": {"id": ORDER, "date": TODAY_DATE, "batch": None, "status": "open", "closedAt": None,
                      "createdAt": iso(NOW), "restaurantId": "r1"},
            "restaurant": {"id": "r1", "name": "好味便當", "phone": "03-0000000", "mapUrl": None, "menuImage": None},
            "menu": [{"id": i, "category": c, "name": n, "price": p, "rating": r, "ratings": 3} for i, c, n, p, r in MENU],
            "optionGroups": GROUPS, "lines": lines, "myRatings": {},
            "toRate": [{"menuItemId": MENU[1][0], "name": "排骨飯", "orderId": "old", "date": "2026-01-01"}]
            if STATE["to_rate"] else [],
            "people": [{"userId": uid, "name": name, "total": total, "lines": []}
                       for (uid, name), total in sorted(totals.items(), key=lambda t: -t[1])],
            "totals": {"people": len(lines), "dishes": len(lines), "total": sum(l["price"] for l in lines)},
            "dishes": []}


def add_item(body):
    if STATE["to_rate"]:
        raise Refusal("請先評分上次的便當")
    labels = {v["id"]: v for g in GROUPS for v in g["values"]}
    for item in body["items"]:
        dish = next(m for m in MENU if m[0] == item["menuItemId"])
        picked = [labels[i] for i in item.get("optionValueIds", [])]
        STATE["lines"].append({"id": f"74000000-0000-4000-8000-{len(STATE['lines']):012d}", "userId": ME["id"],
                               "member": ME["display_name"], "menuItemId": dish[0], "name": dish[2],
                               "options": [{"group": "", "label": v["label"]} for v in picked],
                               "price": dish[3] + sum(v["priceDelta"] for v in picked), "createdAt": iso(NOW)})
    return {"ok": True}


def rate(_):
    STATE["to_rate"] = False
    return {"ok": True}


def email(p):
    return ME_ACCOUNT["email"] if p is ME else f"user{p['id'][-3:]}@example.com"


def meeting(mid, title, start, end, room, by="other", lab=False, people=(), guests=(), group=None, agenda=None):
    # As the portal keeps them: a name and an email, in any case; the picture comes from list_members.
    attendees = [{"name": p["display_name"], "email": email(p).upper()} for p in people]
    attendees += [{"name": name, "email": f"guest{i}@example.org"} for i, name in enumerate(guests)]
    if lab:
        attendees = [{"name": "WinLab", "email": "everyone@example.com"}]
    return {"id": mid, "title": title, "date": TODAY_DATE, "startTime": start, "endTime": end, "room": room,
            "online": room is None, "externalUrl": None, "status": "booked", "meetingPrefix": group, "agenda": agenda,
            "groupName": group, "attendees": attendees, "seriesId": None, "seriesDate": None,
            "labMeetingId": "lab" if lab else None, "requestedBy": by, "requestedByName": "", "cancelledAt": None,
            "meeting": {"status": "success", "joinUrl": f"https://meet.example.com/r/{mid}", "error": None}
            if room is None else None}


def someone(p):
    return {"id": p["id"], "name": p["display_name"]}


def open_door(_):
    STATE["door"] += 1
    return {"opened": True}


TODAY = {
    "list_bento_orders": lambda _: {"orders": [{"id": ORDER, "date": TODAY_DATE, "status": "open", "batch": None,
                                               "restaurantId": "r1", "restaurant": "好味便當", "people": 3,
                                               "dishes": 3, "total": 340}]},
    "get_bento_order": bento_order,
    "add_bento_order_item": add_item,
    "rate_bento_dish": rate,
    "list_meetings": lambda _: {"bookings": [
        meeting("m1", "實驗室週會", "10:00:00", "12:00:00", None, lab=True, group="winlab"),
        meeting("m2", "專題討論", "13:00:00", "14:00:00", "EC 523", people=[PEOPLE[0]], group="edge"),
        meeting("m3", "邊緣運算平台第二季整合測試進度與下一階段分工討論", "14:00:00", "15:00:00", "EC 600", group="edge",
                people=[PEOPLE[0], PEOPLE[1], ME, PEOPLE[2]]),
        meeting("m4", "Meeting", "15:00:00", "16:00:00", None, people=MEMBERS[1:], guests=["Alex Guest"],
                group="5g", agenda="1. 上週進度\n2. 量測結果\n3. 下週分工"),
        meeting("m5", "論文口試演練", "16:30:00", "17:30:00", "EC 523", by=ME["id"])]},
    "list_members": lambda _: [{"id": p["id"], "name": p["display_name"], "username": f"user{p['id'][-3:]}",
                                "email": email(p), "avatar": p["avatar"], "active": True} for p in MEMBERS],
    "list_project_groups": lambda _: {"groups": [
        {"name": name, "label": label, "gitlabLinked": False, "members": [], "unmailable": []}
        for name, label in (("edge", "邊緣運算"), ("5g", "5G 專題"))]},
    "get_next_lab_meeting": lambda _: {"meeting": {
        "date": TODAY_DATE, "location": "B09 會議室", "startsAt": "10:00", "kind": "regular", "title": None,
        "presenter": someone(PEOPLE[1]), "questioners": [someone(PEOPLE[0]), someone(SENIOR)]}},
    "get_door_status": lambda _: {"configured": True, "online": True},
    "open_door": open_door,
}


# Cloud: two project folders and the member's own files, made-up names only. Every file downloads as one small PDF.
def node(nid, name, kind="file", size=0, days=0, folder=None, owner="測試帳號"):
    return {"id": nid, "name": name, "kind": kind, "size": size, "modified": iso(NOW - timedelta(days=days)),
            "shared": False, "folder": folder, "owner": owner, "match": "name", "excerpt": None}


PROJECTS = [("80000000-0000-4000-8000-000000000001", "5G 專題"), ("80000000-0000-4000-8000-000000000002", "邊緣運算")]
FOLDERS = {
    None: [node("81000000-0000-4000-8000-000000000001", "論文", "folder", days=1),
           node("81000000-0000-4000-8000-000000000002", "投影片", "folder", days=3),
           node("81000000-0000-4000-8000-000000000003", "週報.pdf", size=184320, days=0),
           node("81000000-0000-4000-8000-000000000004", "實驗數據.xlsx", size=52800, days=2),
           node("81000000-0000-4000-8000-000000000005", "合照.jpg", size=2400000, days=9)],
    "81000000-0000-4000-8000-000000000001": [node("82000000-0000-4000-8000-000000000001", "初稿.pdf", size=901120, days=1)],
    "81000000-0000-4000-8000-000000000002": [node("82000000-0000-4000-8000-000000000002", "期中報告.pptx",
                                                  size=4200000, days=3)],
    PROJECTS[0][0]: [node("83000000-0000-4000-8000-000000000001", "量測結果", "folder", days=4),
                     node("83000000-0000-4000-8000-000000000002", "計畫書.pdf", size=310000, days=6)],
    PROJECTS[1][0]: [node("83000000-0000-4000-8000-000000000003", "會議紀錄.pdf", size=120000, days=2)],
}


def find(body):
    query = body.get("query", "").lower()
    where = {None: "我的檔案", **{fid: n for fid, n in PROJECTS},
             **{e["id"]: e["name"] for e in FOLDERS[None] if e["kind"] == "folder"}}
    return {"entries": [dict(e, folder=where.get(fid, "")) for fid, es in FOLDERS.items() for e in es
                        if query and query in e["name"].lower()]}


CLOUD = {
    "list_projects": lambda _: {"projects": [{"folder_id": fid, "name": n, "archived": False, "archived_at": None,
                                              "owner": None, "stored": 0, "limit": 1, "can_archive": False}
                                             for fid, n in PROJECTS]},
    "list_files": lambda body: {"folder_id": body.get("folder_id"), "role": "owner", "trail": [], "project": None,
                                "entries": FOLDERS.get(body.get("folder_id"), [])},
    "find_files": find,
    "get_file_download": lambda body: {"url": f"/test/file/{body['id']}", "expires_in": 300,
                                       "name": next(e["name"] for es in FOLDERS.values() for e in es
                                                    if e["id"] == body["id"]), "size": 1, "sha256": ""},
}


def pdf(title):
    """A one-page PDF with one line of text, so Quick Look has something to show."""
    text = f"BT /F1 36 Tf 72 700 Td ({title}) Tj ET".encode()
    objects = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
               b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
               b"/Resources << /Font << /F1 5 0 R >> >> >>",
               b"<< /Length " + str(len(text)).encode() + b" >>\nstream\n" + text + b"\nendstream",
               b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
    out, offsets = b"%PDF-1.4\n", []
    for i, body in enumerate(objects, 1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode()
    out += b"".join(f"{o:010d} 00000 n \n".encode() for o in offsets)
    out += f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    return out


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
    if cid == READING:
        out[57].update(body="", call={"id": "90000000-0000-4000-8000-000000000001", "channel_id": cid,
                                      "state": "active", "ended_at": None, "minutes": None,
                                      "in_call": [voter(p) for p in PEOPLE[:3]]})
    if c["winlab"]:
        out[57].update(thread_title="實驗室大掃除", body="週六早上 9 點大掃除，請大家準時到。",
                       announcement={"id": "60000000-0000-4000-8000-000000000001", "unread": True, "readers": None})
    return out


# What the share sheet sent, for ShareTests to read at GET /test/sent.
UPLOADS = {}
SENT = []
# What notification actions marked read, for NotificationTests at GET /test/read.
READS = []
# A debug share sheet started with `-shareHold 1` waits to read what was shared while this is set (issue 30).
HOLD = {"hold": False}
# How the mock answers a vote: at once, only once let go (hold), or never (refuse).
VOTING = {"hold": False, "refuse": False}


def run(name, body):
    if name == "upload_chat_attachment":
        aid = "30000000-0000-4000-8000-%012d" % (len(UPLOADS) + 1)
        UPLOADS[aid] = {"name": body["name"], "bytes": len(base64.b64decode(body["base64"]))}
        return {"attachment_id": aid}
    if name == "send_chat_message":
        SENT.append({"channel_id": body["channel_id"], "body": body.get("body", ""),
                     "files": [UPLOADS[a] for a in body.get("attachment_ids", [])]})
        return {"ok": True}
    if name == "whoami":
        return {"id": ME["id"], "name": ME["display_name"], **ME_ACCOUNT}
    if name == "mark_channel_read":
        READS.append({"channel_id": body["channel_id"], "seq": body.get("seq")})
        c = next(c for c in CHANNELS if c["id"] == body["channel_id"])
        c["last_read_seq"] = max(c["last_read_seq"], body.get("seq", 0))
        c["unread"] = max(0, c["last_seq"] - c["last_read_seq"])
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
        while VOTING["hold"]:
            time.sleep(0.1)
        if VOTING["refuse"]:
            raise Refusal("投票已結束")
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
    if name in TODAY:
        return TODAY[name](body)
    if name in CLOUD:
        return CLOUD[name](body)
    return {"ok": True}


def push(body):
    # As the portal sends a chat push to the app (portal#816): the reply and read actions, and the message's ids.
    seq = len(messages_of(body["channel"])) + 1
    channel = next(c for c in CHANNELS if c["id"] == body["channel"])
    author = PEOPLE[0]
    payload = {"aps": {"alert": {"title": "WinLab", "body": body["body"]}, "sound": "default",
                       "category": "chat-message", "thread-id": f"chat:{body['channel']}", "mutable-content": 1},
               "url": f"/chat/{body['channel']}",
               "chat": {"channel_id": body["channel"], "seq": seq, "thread_root_id": None,
                        "channel_kind": channel["kind"], "channel_name": None if channel["kind"] == "dm" else channel["name"],
                        "author": {k: author[k] for k in ("id", "kind", "display_name", "avatar")}}}
    sent = subprocess.run(["xcrun", "simctl", "push", os.environ["SIM"], "tw.winlab.app", "-"],
                          input=json.dumps(payload).encode(), capture_output=True)
    return {"ok": sent.returncode == 0, "error": sent.stderr.decode()}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        started = time.monotonic()
        try:
            self.post()
        finally:
            took = time.monotonic() - started
            if took > 3:
                print(f"mock portal took {took:.0f} s for {self.path}", flush=True)

    def post(self):
        name = self.path.rsplit("/", 1)[-1]
        length = int(self.headers.get("content-length") or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        try:
            if self.path == "/test/share-hold":
                HOLD["hold"] = bool(body.get("hold"))
                answer = HOLD
            elif self.path == "/test/voting":
                VOTING.update({k: bool(body.get(k)) for k in VOTING})
                answer = VOTES
            elif self.path == "/test/reset":
                STATE.update(door=0, lines=[], to_rate=True)
                answer = STATE
            else:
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
        if self.path == "/test/state":
            return self.reply(json.dumps(STATE).encode(), "application/json")
        if self.path == "/test/share-hold":
            return self.reply(json.dumps(HOLD).encode(), "application/json")
        if self.path.startswith("/test/file/"):
            return self.reply(pdf("WinLab test file"), "application/pdf")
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
        if self.path in ("/test/sent", "/test/read"):
            data = json.dumps(SENT if self.path == "/test/sent" else READS, ensure_ascii=False).encode()
            self.send_response(200)
            self.send_header("content-type", "application/json")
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

    def reply(self, data, kind):
        self.send_response(200)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


class Server(ThreadingHTTPServer):
    # The app opens a connection per request, a dozen at once when it starts; the default line of 5 turns some away.
    request_queue_size = 128


def heartbeat():
    """Says when this process stood still: the CI Mac gave it no time, so what the tests saw was not the app."""
    last = time.monotonic()
    while True:
        time.sleep(1)
        now = time.monotonic()
        if now - last > 3:
            print(f"mock portal stood still for {now - last:.0f} s, load {os.getloadavg()[0]:.0f}", flush=True)
        last = now


if __name__ == "__main__":
    import threading

    server = Server(("127.0.0.1", PORT), Handler)
    threading.Thread(target=heartbeat, daemon=True).start()
    server.daemon_threads = True
    server.idle = threading.Event()
    print(f"mock portal on http://127.0.0.1:{PORT}", flush=True)
    server.serve_forever()
