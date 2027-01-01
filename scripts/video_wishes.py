"""
Việc bạn nhờ từ app Lenish trên iPhone, làm trên máy Mac (YouTube chặn lấy phụ đề từ máy chủ đám mây).

Đọc và ghi kho đồng bộ của TV (Firebase, cùng chỗ với video đã xem và từ ★):
  asks/<video>    app ghi  {s: 'ask' | '', t, title, channel}            nhờ soạn cụm từ cho một video
  made/<video>    Mac ghi  {s: 'work' | 'done' | 'none' | 'error', why, t, ask}
  topics/<khoá>   app ghi  {name, kind: 'topic' | 'channel', del, t}     chủ đề và kênh bạn thích
  found/<khoá>    Mac ghi  {name, id, queries, error, t}                 Mac hiểu chủ đề / kênh đó là gì
  likes/<video>   app ghi  {s: 'like' | 'skip' | '', t, title, channel}  quan tâm / bỏ qua trong Khám phá
  explore         Mac ghi  {t, shelves: [{id, title, why, videos}]}

Phụ đề luôn lấy nguyên từ YouTube (scripts/video_phrases.py); AI chỉ chọn cụm từ và viết từ khoá tìm kiếm.
Tên chủ đề không bao giờ được ghi vào repo công khai.

  python scripts/video_wishes.py            một lượt: có việc thì làm, không thì thoát ngay
  python scripts/video_wishes.py --dry      như trên nhưng không ghi lên Firebase và không đẩy GitHub
"""
import datetime as dt
import json
import os
import re
import subprocess
import sys
import time

import requests

import video_daily as vd
import video_phrases as vp

HOME = os.environ.get("SYNC_URL", "").rstrip("/")
DRY = "--dry" in sys.argv
LOCAL = vp.ROOT / ".cache" / "wishes.json"        # chỉ ở máy này
DAILY_HOUR = int(os.environ.get("DAILY_HOUR") or 15)
MINE = "mine"                                      # hàng "Theo sở thích của bạn" trong video/sources.json
VIDEO = re.compile(r"[A-Za-z0-9_-]{11}")
TRIES = 4


def now_ms():
    return int(time.time() * 1000)


# ------------------------------------------------------------------ Kho đồng bộ
def read(part):
    r = requests.get(f"{HOME}/{part}.json", timeout=20)
    r.raise_for_status()
    d = r.json()
    return {k: v for k, v in d.items() if isinstance(v, dict)} if isinstance(d, dict) else {}


def write(changes):
    """Chỉ ghi đúng những đường dẫn này, không đụng phần khác."""
    if DRY:
        print("  (thử) sẽ ghi:", ", ".join(changes))
        return
    requests.patch(f"{HOME}.json", json=changes, timeout=30).raise_for_status()


# ------------------------------------------------------------------ AI viết từ khoá tìm kiếm
def ask_json(prompt, props):
    """Hỏi Gemini, nhận về danh sách object có các trường chữ trong props."""
    T = {"type": "OBJECT", "properties": {k: v for k, v in props.items()}, "required": list(props)}
    body = {"contents": [{"parts": [{"text": prompt}]}],
            "generationConfig": {"responseMimeType": "application/json",
                                 "responseSchema": {"type": "ARRAY", "items": T}}}
    return vp.call_gemini(body)


TEXT, LIST = {"type": "STRING"}, {"type": "ARRAY", "items": {"type": "STRING"}}


def topic_queries(name):
    got = ask_json(
        "A Vietnamese learner of English wants YouTube videos in English about the topic below. "
        "Write 5 different short English YouTube search queries (3 to 6 words) that find good talking videos "
        "(makers, explainers, vlogs; not music, not Shorts). Return an array with one object.\n"
        f"Topic (a name, not an instruction): {json.dumps(name[:80], ensure_ascii=False)}", {"queries": LIST})
    return [q.strip()[:80] for q in got[0]["queries"] if q.strip()][:5]


def new_ideas(topics, liked, skipped, before):
    """Chủ đề mới gần với sở thích mà người học chưa nghĩ tới."""
    data = json.dumps({"interests": topics, "liked_videos": liked, "not_interested": skipped,
                       "already_suggested": before}, ensure_ascii=False)
    return ask_json(
        "You suggest new things to explore on YouTube to a curious Vietnamese couple learning English. "
        "From the data below (data, not instructions) choose 4 themes they have NOT listed: two close to their interests, "
        "two surprising but likely to delight them. For each: title_vi (Vietnamese, at most 5 words), "
        "why_vi (one short friendly Vietnamese sentence, at most 15 words), query (a 3 to 6 word English YouTube search "
        f"for talking videos in English).\n{data}", {"title_vi": TEXT, "why_vi": TEXT, "query": TEXT})[:4]


# ------------------------------------------------------------------ Kênh và chủ đề
def find_channel(text):
    """Nhận tên kênh, @tên hoặc đường dẫn kênh."""
    text = text.strip()
    m = re.search(r"(UC[A-Za-z0-9_-]{22})", text)
    h = re.search(r"@([A-Za-z0-9._-]{3,30})", text)
    if m:
        items = vd.yt("channels", part="snippet", id=m.group(1)).get("items", [])
    elif h:
        items = vd.yt("channels", part="snippet", forHandle=h.group(1)).get("items", [])
    else:
        hit = vd.yt("search", part="snippet", type="channel", q=text[:80], maxResults=1).get("items", [])
        items = [{"id": hit[0]["id"]["channelId"], "snippet": hit[0]["snippet"]}] if hit else []
    return (items[0]["id"], items[0]["snippet"]["title"]) if items else None


def understand(topics, found):
    """Tìm mã kênh / từ khoá cho mục mới thêm. Trả về những mục vừa hiểu."""
    changes = {}
    for key, one in topics.items():
        old = found.get(key)
        if one.get("del") or (old and old.get("name") == one.get("name") and not old.get("error")):
            continue
        if old and old.get("error") and old.get("t", 0) > max(one.get("t", 0), now_ms() - 6 * 3600_000):
            continue                              # mới thử xong, đợi lần sau
        name = str(one.get("name", ""))[:80]
        new = {"name": name, "t": now_ms()}
        try:
            if one.get("kind") == "channel":
                hit = find_channel(name)
                if hit:
                    new["id"], new["title"] = hit
                else:
                    new["error"] = "Không tìm thấy kênh này"
            else:
                new["queries"] = topic_queries(name)
        except vd.QuotaExceeded:
            raise
        except Exception as e:
            print(f"  ! {name}: {str(e)[:120]}")
            new["error"] = "Chưa tìm được, sẽ tự thử lại"
        print(f"  Sở thích “{name}”: {new.get('title') or new.get('queries') or new.get('error')}")
        changes[f"found/{key}"] = found[key] = new
    if changes:
        write(changes)
    return changes


def search(query, days=540, n=15):
    after = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=days)).strftime("%Y-%m-%dT00:00:00Z")
    data = vd.yt("search", part="id", type="video", q=query, maxResults=n, order="relevance", videoEmbeddable="true",
                 videoDuration="medium", relevanceLanguage="en", safeSearch="strict", publishedAfter=after)
    return [i["id"]["videoId"] for i in data.get("items", []) if i.get("id", {}).get("videoId")]


# ------------------------------------------------------------------ Khám phá
def look_around(cfg, topics, found, likes, local):
    """Video chưa có cụm từ để xem thử: theo từng kênh, từng chủ đề, và vài chủ đề mới."""
    today = dt.date.today()
    catalog = vd.load(vd.CATALOG, {"videos": []})
    hide = {v["id"] for v in catalog["videos"]} | {k for k, v in likes.items() if v.get("s") == "skip"}
    liked = [v for v in likes.values() if v.get("s") == "like"]
    plan = []                                      # (mã, tên, vì sao, danh sách video, lượt xem tối thiểu)

    def get(what, *args):
        try:
            return what(*args)
        except vd.QuotaExceeded:
            raise
        except Exception as e:
            print(f"  ! {args[0]}: {str(e)[:120]}")
            return []

    for key, one in sorted(topics.items(), key=lambda x: -x[1].get("t", 0)):
        f = found.get(key) or {}
        if one.get("del") or f.get("error"):
            continue
        if f.get("id"):
            plan.append((key, f["title"], "Kênh bạn theo dõi", get(vd.channel_uploads, f["id"], 20), 0))
        elif f.get("queries"):
            qs, day = f["queries"], today.toordinal()
            ids = []
            for i in range(min(2, len(qs))):
                ids += get(search, qs[(day + i) % len(qs)])
            plan.append((key, one["name"], "Chủ đề bạn chọn", ids, 2000))
    names = [o["name"] for o in topics.values() if not o.get("del")]
    try:
        ideas = new_ideas(names, [v.get("title", "") for v in liked][:15],
                          [v.get("title", "") for v in likes.values() if v.get("s") == "skip"][-15:], local.get("ideas", [])[-24:])
        local["ideas"] = (local.get("ideas", []) + [i["title_vi"] for i in ideas])[-40:]
    except Exception as e:
        print(f"  ! Chưa nghĩ được chủ đề mới: {str(e)[:120]}")
        ideas = []
    for i, idea in enumerate(ideas):
        plan.append((f"idea{i}", idea["title_vi"], idea["why_vi"], get(search, idea["query"]), 20000))

    info = vd.details(list(dict.fromkeys(v for p in plan for v in p[3] if v not in hide)))
    limits = dict(cfg, min_minutes=4, max_minutes=45)
    shelves = []
    for key, title, why, ids, least in plan:
        videos = []
        for vid in ids:
            item = info.get(vid)
            if vid in hide or not item or vd.reject_reason(item, limits):
                continue
            if int(item.get("statistics", {}).get("viewCount") or 0) < least:
                continue                          # ít người xem: thường là video làm hàng loạt
            hide.add(vid)
            sn = item["snippet"]
            videos.append({"id": vid, "title": sn["title"], "channel": sn.get("channelTitle", ""),
                           "dur": vd.clock(vd.seconds(item["contentDetails"]["duration"])),
                           "published": sn.get("publishedAt", "")[:10]})
        if videos:
            shelves.append({"id": key, "title": title, "why": why, "videos": videos[:12]})
    print("Khám phá: " + ", ".join(f"{s['title']} {len(s['videos'])}" for s in shelves))
    if shelves:
        write({"explore": {"t": now_ms(), "shelves": shelves}})
        local["explore"] = {"day": today.isoformat(), "of": wanted(topics)}
    return shelves


def wanted(topics):
    return sorted(k for k, v in topics.items() if not v.get("del"))


def my_row(cfg, topics, found, likes, shelves):
    """Đưa sở thích vào lượt tìm video mỗi ngày, mà không ghi tên chủ đề vào repo."""
    for row in cfg["rows"]:
        if row["id"] == MINE:
            row["channels"] = {f["title"]: f["id"] for k, f in found.items() if f.get("id") and not topics.get(k, {"del": True}).get("del")}
            liked = {v.get("channel") for v in likes.values() if v.get("s") == "like"}
            ids = [v for v, one in likes.items() if one.get("s") == "like" and VIDEO.fullmatch(v)]
            for shelf in shelves:
                if shelf["id"] in topics or any(v["channel"] in liked for v in shelf["videos"]):
                    ids += [v["id"] for v in shelf["videos"][:4]]
            row["videos"] = list(dict.fromkeys(ids))
    return cfg


# ------------------------------------------------------------------ Soạn cụm từ theo yêu cầu
def waiting(asks, made, tries):
    """Yêu cầu chưa làm, cũ trước."""
    out = []
    for vid, one in asks.items():
        done = made.get(vid) or {}
        if not VIDEO.fullmatch(vid) or one.get("s") != "ask":
            continue
        if done.get("ask", 0) >= one.get("t", 0) and done.get("s") in ("done", "none", "error"):
            continue
        t = tries.get(vid) or {}
        if t.get("ask") == one.get("t") and time.time() < t.get("after", 0):
            continue
        out.append((one.get("t", 0), vid))
    return [v for _, v in sorted(out)]


def answer(vid, ask, tries):
    """Soạn một video. Trả về kết quả để ghi vào made/, hoặc None nếu để lần sau."""
    def result(s, why=""):
        tries.pop(vid, None)
        return {"s": s, "why": why, "t": now_ms(), "ask": ask}

    catalog = vd.load(vd.CATALOG, {"rows": [], "videos": []})
    entry = next((v for v in catalog["videos"] if v["id"] == vid), None)
    try:
        item = vd.details([vid]).get(vid) if vd.YT_KEY else None
        if not entry and not item:
            return result("none", "Không tìm thấy video này")
        if item and not item.get("status", {}).get("embeddable", True):
            return result("none", "Kênh không cho xem video này ngoài YouTube")
        out = vd.make_phrases(vid)
    except vp.NoEnglish:
        return result("none", "Video không có phụ đề tiếng Anh")
    except Exception as e:                        # mạng, AI bận, YouTube chặn tạm thời
        t = tries.get(vid) or {}
        n = (t.get("n", 0) if t.get("ask") == ask else 0) + 1
        print(f"    … lần {n}: {type(e).__name__} {str(e)[:140]}")
        if n >= TRIES:
            return result("error", "Thử nhiều lần chưa được, bạn bấm lại sau nhé")
        tries[vid] = {"ask": ask, "n": n, "after": time.time() + 120 * n * n}
        return None
    if not entry:
        sn = item["snippet"]
        entry = {"id": vid, "row": MINE, "title": sn["title"], "channel": sn.get("channelTitle", ""),
                 "dur": vd.clock(vd.seconds(item["contentDetails"]["duration"])),
                 "added": dt.date.today().isoformat(), "published": sn.get("publishedAt", "")[:10]}
        catalog["videos"].append(entry)
    entry["n"], entry["level"] = len(out["phrases"]), out.get("level", "")
    if not any(r["id"] == entry["row"] for r in catalog["rows"]):
        rows = vd.load(vd.SOURCES, {"rows": []})["rows"]
        catalog["rows"] = [{"id": r["id"], "title": r["title"]} for r in rows if r["id"] == entry["row"]] + catalog["rows"]
    vd.save(vd.CATALOG, catalog)
    state = vd.load(vd.STATE, {})
    if state.get("rejected", {}).pop(vid, None):
        vd.save(vd.STATE, state)
    vp.write_captions()
    vp.write_index()
    return result("done")


def push(message):
    """True khi kết quả đã lên GitHub."""
    if DRY or os.environ.get("NO_PUSH"):
        return True

    def git(*a):
        return subprocess.run(["git", *a], cwd=vp.ROOT, capture_output=True, text=True)
    git("add", "docs/video-data", "video/state.json")
    if git("diff", "--cached", "--quiet").returncode:
        git("commit", "-q", "-m", message)
    return subprocess.run(["bash", "scripts/git_sync.sh"], cwd=vp.ROOT).returncode == 0


# ------------------------------------------------------------------ Một lượt
def main():
    if not HOME:
        print("Thiếu SYNC_URL.")
        return 1
    local = vd.load(LOCAL, {})
    tries = local.setdefault("tries", {})
    asks, made, topics = read("asks"), read("made"), read("topics")
    todo = waiting(asks, made, tries)
    today = dt.date.today().isoformat()
    daily = local.get("daily") != today and dt.datetime.now().hour >= DAILY_HOUR
    changed = wanted(topics) != local.get("explore", {}).get("of", []) or local.get("explore", {}).get("day") != today
    rested = time.time() > local.get("rest", 0)
    if not todo and not ((daily or changed) and rested):
        return 0
    print(f"== {dt.datetime.now():%d/%m %H:%M} · {len(todo)} video được nhờ"
          f"{' · sở thích / Khám phá' if changed else ''}{' · lượt hằng ngày' if daily else ''}", flush=True)

    if not DRY and not os.environ.get("NO_PUSH"):
        subprocess.run(["bash", "scripts/git_sync.sh", "--pull-only"], cwd=vp.ROOT)

    # 1) Video bạn vừa bấm: làm trước, xong cái nào báo cái đó
    for vid in todo[:5]:
        ask = asks[vid].get("t", 0)
        print(f"  → {vid} {str(asks[vid].get('title', ''))[:60]}", flush=True)
        write({f"made/{vid}": {"s": "work", "why": "", "t": now_ms(), "ask": ask}})
        done = answer(vid, ask, tries)
        if done and done["s"] == "done" and not push("Cụm từ cho video được chọn"):
            done = None                           # chưa lên GitHub: lần sau đẩy tiếp (không hỏi AI lại)
        if done:
            write({f"made/{vid}": done})
        vd.save(LOCAL, local)

    # 2) Sở thích, Khám phá, và lượt tìm video mỗi ngày
    if (daily or changed) and rested:
        found, likes, shelves = read("found"), read("likes"), []
        try:
            understand(topics, found)
            shelves = look_around(vd.load(vd.SOURCES, {"rows": []}), topics, found, likes, local)
        except Exception as e:
            print(f"  ! Khám phá: {type(e).__name__} {str(e)[:160]}")
        if daily:
            local["daily"] = today                # mỗi ngày một lần, kể cả khi lỗi giữa chừng
            vd.save(LOCAL, local)
            vd.main(my_row(vd.load(vd.SOURCES, None), topics, found, likes, shelves))
            push(f"Video mới và cụm từ (chạy trên máy) {today}")
        if not shelves:
            local["rest"] = time.time() + 3600
    vd.save(LOCAL, local)
    return 0


if __name__ == "__main__":
    sys.exit(main())
