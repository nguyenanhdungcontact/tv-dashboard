#!/usr/bin/env python3
"""
Bản tin giá rẻ, chạy 2 lần/ngày trên GitHub Actions (06:00 và 17:00 giờ VN).

  python scripts/news_daily.py [--out docs/brief.json] [--no-ai]

1. Đọc RSS (scripts/news_feeds.json), giữ tin trong NEWS_MAX_AGE_HOURS giờ gần nhất, bỏ tin trùng.
2. MỘT lần gọi Gemini Flash-Lite (rẻ nhất, có lượt miễn phí, quota riêng với model làm video):
   chọn tối đa NEWS_MAX tin, xếp nhóm, viết tiêu đề + tóm tắt 1–2 câu tiếng Việt (dịch tin tiếng Anh).
   Không có insight, không "vì sao quan trọng".
3. Nếu không có khóa hoặc AI lỗi: dùng luôn mô tả có sẵn trong RSS (báo Việt đã có sapo ngắn), 0 đồng.
4. Ít hơn 6 tin thì giữ nguyên bản tin cũ.

Biến môi trường: GEMINI_API_KEY, NEWS_MODEL (mặc định gemini-flash-lite-latest), NEWS_MAX (40),
NEWS_MAX_AGE_HOURS (20).
"""
import argparse
import difflib
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from daily_update import read_feed, norm_link, norm_title, clean_text  # noqa: E402  (dùng lại phần đọc RSS)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FEEDS = os.path.join(ROOT, "scripts", "news_feeds.json")
BRIEF = os.path.join(ROOT, "docs", "brief.json")
KEY = os.environ.get("GEMINI_API_KEY", "").strip()
MODEL = (os.environ.get("NEWS_MODEL") or "gemini-flash-lite-latest").strip()
MAX = int(os.environ.get("NEWS_MAX", "40"))
MAX_AGE_H = int(os.environ.get("NEWS_MAX_AGE_HOURS", "20"))
VN = timezone(timedelta(hours=7))
WEEKDAYS = ["thứ Hai", "thứ Ba", "thứ Tư", "thứ Năm", "thứ Sáu", "thứ Bảy", "Chủ nhật"]
SECTIONS = {
    "hot": ("Nổi bật", "--c-hot"),
    "money": ("Kinh tế", "--c-work"),
    "tech": ("Công nghệ", "--c-work"),
    "work": ("Quảng cáo & AI", "--c-work"),
    "life": ("Cuộc sống", "--c-life"),
    "heart": ("Ý nghĩa", "--c-heart"),
}
SKIP = re.compile(r"(án mạng|giết|thi thể|tử vong|tai nạn|hiếp|bạo hành|đâm chết|cướp|ma túy|lừa đảo|xổ số|kết quả xổ)", re.I)


def collect():
    feeds = json.load(open(FEEDS, encoding="utf-8"))
    cutoff = datetime.now(timezone.utc) - timedelta(hours=MAX_AGE_H)
    out, links, titles = [], set(), []
    for group, entries in feeds.items():
        for f in entries:
            try:
                items = read_feed(f["name"], f["url"])
            except Exception as e:  # một nguồn lỗi thì bỏ qua nguồn đó
                print(f"  lỗi nguồn {f['url']}: {e}")
                continue
            kept = 0
            for it in items:
                if it["when"] and it["when"] < cutoff:
                    continue
                if SKIP.search(it["title"]):
                    continue
                lk, nt = norm_link(it["link"]) if it["link"] else "", norm_title(it["title"])
                if (lk and lk in links) or any(difflib.SequenceMatcher(None, nt, t).ratio() >= 0.8 for t in titles):
                    continue
                if lk:
                    links.add(lk)
                titles.append(nt)
                it["group"] = group
                out.append(it)
                kept += 1
            print(f"  {f['name']} ({group}): {kept} tin")
    for i, it in enumerate(out):
        it["id"] = i
    return out


PROMPT = """Bạn biên tập bản tin ngắn cho một người Việt làm quảng cáo số ở TP.HCM.
Từ danh sách tin dưới đây, chọn tối đa {max} tin đáng đọc nhất, trải đều các nhóm:
hot (thời sự lớn VN & thế giới), money (kinh tế, giá cả, lãi suất, nhà đất), tech (công nghệ, AI, điện thoại),
work (Google Ads, quảng cáo, đo lường, AI trong marketing), life (sức khỏe, gia đình, du lịch, đời sống TP.HCM),
heart (câu chuyện tích cực, truyền cảm hứng).
Bỏ tin giật gân, tin trùng nội dung, tin hình sự, tai nạn.
Với mỗi tin:
- "title": MỘT câu tiếng Việt nói thẳng ý chính (ai/cái gì + chuyện gì xảy ra), tối đa 95 ký tự, để lướt là hiểu ngay.
  Không giật tít, không đặt câu hỏi, không dùng dấu hai chấm kiểu tiêu đề báo, không mở đầu bằng "Tin:".
  Ví dụ tốt: "CEO Telegram cảnh báo iPhone chạy iOS cũ có nguy cơ bị xâm nhập".
  Ví dụ tốt: "Ngân hàng Nhà nước giữ nguyên lãi suất điều hành đến hết năm".
- "summary": 1–2 câu tiếng Việt (tối đa 220 ký tự) bổ sung chi tiết cho ai muốn đọc thêm, không lặp lại "title".
Chỉ nêu sự việc, không bình luận, không thêm số liệu không có trong tin. Tin tiếng Anh thì dịch sang tiếng Việt.
Chỉ trả về JSON.

Danh sách (id | nhóm gợi ý | nguồn | tiêu đề — mô tả):
{lines}"""

SCHEMA = {
    "type": "OBJECT",
    "properties": {"items": {"type": "ARRAY", "items": {
        "type": "OBJECT",
        "properties": {
            "id": {"type": "INTEGER"},
            "group": {"type": "STRING", "enum": list(SECTIONS)},
            "title": {"type": "STRING"},
            "summary": {"type": "STRING"},
        },
        "required": ["id", "group", "title", "summary"],
    }}},
    "required": ["items"],
}


def ask_ai(arts):
    lines = "\n".join(f"{a['id']} | {a['group']} | {a['source']} | {a['title']} — {clean_text(a['desc'], 240)}" for a in arts)
    body = {
        "contents": [{"parts": [{"text": PROMPT.format(max=MAX, lines=lines)}]}],
        "generationConfig": {"responseMimeType": "application/json", "responseSchema": SCHEMA, "temperature": 0.3},
    }
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
    for attempt in range(3):
        req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                     headers={"Content-Type": "application/json", "x-goog-api-key": KEY})
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                data = json.loads(r.read())
            break
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504) and attempt < 2:
                time.sleep(30 * (attempt + 1))
                continue
            raise RuntimeError(f"Gemini HTTP {e.code}: {e.read()[:300]!r}")
    usage = data.get("usageMetadata", {})
    print(f"  {MODEL}: {usage.get('promptTokenCount', '?')} token vào, {usage.get('candidatesTokenCount', '?')} token ra")
    text = data["candidates"][0]["content"]["parts"][0]["text"]
    return json.loads(text)["items"]


def first_sentences(s, limit=220):
    s = clean_text(s, 600)
    parts = re.split(r"(?<=[.!?…])\s+", s)
    out = ""
    for p in parts:
        if len(out) + len(p) > limit and out:
            break
        out = (out + " " + p).strip()
    return out[:limit]


def without_ai(arts):
    """Không tốn token: dùng tiêu đề + sapo của báo. Ưu tiên tin tiếng Việt."""
    picked, per = [], {}
    random.shuffle(arts)
    arts.sort(key=lambda a: a["group"] == "work")      # tin tiếng Anh xuống cuối
    for a in arts:
        if per.get(a["group"], 0) >= max(4, MAX // len(SECTIONS) + 2):
            continue
        per[a["group"]] = per.get(a["group"], 0) + 1
        picked.append({"id": a["id"], "group": a["group"], "title": a["title"], "summary": first_sentences(a["desc"])})
        if len(picked) >= MAX:
            break
    return picked


def build(arts, picked, model):
    by_id = {a["id"]: a for a in arts}
    now = datetime.now(VN)
    secs = {k: [] for k in SECTIONS}
    seen = set()
    for p in picked:
        a = by_id.get(p.get("id"))
        if not a or a["id"] in seen or p.get("group") not in secs:
            continue
        seen.add(a["id"])
        when = a["when"].astimezone(VN) if a["when"] else now
        secs[p["group"]].append({
            "title": clean_text(p.get("title") or a["title"], 140),
            "summary": clean_text(p.get("summary") or "", 320),
            "points": [], "why": "",
            "source": a["source"], "date": when.strftime("%d/%m"), "time": when.strftime("%H:%M"),
            "link": a["link"],
        })
    sections = [{"id": k, "name": SECTIONS[k][0], "color": SECTIONS[k][1], "items": v} for k, v in secs.items() if v]
    return {
        "date": now.strftime("%Y-%m-%d"),
        "updated": f"Cập nhật {now:%H:%M} {WEEKDAYS[now.weekday()]}, {now:%d/%m/%Y}",
        "generated_at": now.isoformat(timespec="minutes"),
        "model": model,
        "sections": sections,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=BRIEF)
    ap.add_argument("--no-ai", action="store_true")
    args = ap.parse_args()
    print("Đọc RSS…")
    arts = collect()
    print(f"Có {len(arts)} tin sau khi bỏ trùng.")
    if not arts:
        sys.exit("Không lấy được tin nào, giữ bản tin cũ.")
    arts_for_ai = arts[:140]
    picked, model = None, "rss"
    if KEY and not args.no_ai:
        try:
            picked, model = ask_ai(arts_for_ai), MODEL
        except Exception as e:
            print(f"  AI lỗi ({e}), dùng sapo RSS thay thế.")
    if not picked:
        picked = without_ai(arts)
    brief = build(arts, picked, model)
    n = sum(len(s["items"]) for s in brief["sections"])
    if n < 6:
        sys.exit(f"Chỉ có {n} tin, giữ bản tin cũ.")
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(brief, f, ensure_ascii=False, indent=1)
    print(f"Đã ghi {n} tin vào {args.out} ({model}).")


if __name__ == "__main__":
    main()
