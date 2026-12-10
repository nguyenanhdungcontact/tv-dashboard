#!/usr/bin/env python3
"""
"Bạn có biết" cho màn hình chính TV (docs/home.html): 6 kiến thức mới mỗi ngày.

  python scripts/knowledge_daily.py [--force]

MỘT lần gọi Gemini Flash-Lite (rẻ, có lượt miễn phí). Mỗi ngày chạy một lần; lần chạy thứ hai trong
ngày (bản tin 17:00) bỏ qua nếu hôm nay đã có. Không có khóa hoặc AI lỗi thì giữ nguyên file cũ.
Các tiêu đề đã dùng được nhớ trong scripts/knowledge_state.json để không lặp lại.

Biến môi trường: GEMINI_API_KEY, KNOWLEDGE_MODEL (mặc định gemini-flash-lite-latest).
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "knowledge.json")
STATE = os.path.join(ROOT, "scripts", "knowledge_state.json")
KEY = os.environ.get("GEMINI_API_KEY", "").strip()
MODEL = (os.environ.get("KNOWLEDGE_MODEL") or "gemini-flash-lite-latest").strip()
VN = timezone(timedelta(hours=7))

TOPICS = [
    "Khoa học", "Vũ trụ", "Cơ thể người", "Lịch sử Việt Nam", "Lịch sử thế giới", "Địa lý", "Động vật",
    "Công nghệ", "Tâm lý học", "Tài chính cá nhân", "Ngôn ngữ", "Ẩm thực", "Sức khỏe", "Marketing",
]

PROMPT = """Viết {n} mẩu "Bạn có biết" bằng tiếng Việt cho màn hình TV của một gia đình ở TP.HCM.
Mỗi mẩu thuộc một chủ đề khác nhau, chọn từ: {topics}.
Yêu cầu:
- Kiến thức có thật, đã được kiểm chứng rộng rãi, thú vị và ít người biết. Không đưa số liệu nếu không chắc chắn.
- "title": một câu ngắn gây tò mò, tối đa 80 ký tự.
- "body": 2–3 câu giải thích dễ hiểu, tối đa 300 ký tự.
- "topic": tên chủ đề.
Tránh các chủ đề đã viết gần đây: {avoid}
Chỉ trả về JSON."""

SCHEMA = {
    "type": "OBJECT",
    "properties": {"items": {"type": "ARRAY", "items": {
        "type": "OBJECT",
        "properties": {"topic": {"type": "STRING"}, "title": {"type": "STRING"}, "body": {"type": "STRING"}},
        "required": ["topic", "title", "body"],
    }}},
    "required": ["items"],
}


def ask(n, avoid):
    body = {
        "contents": [{"parts": [{"text": PROMPT.format(n=n, topics=", ".join(TOPICS), avoid="; ".join(avoid[-60:]) or "(không có)")}]}],
        "generationConfig": {"responseMimeType": "application/json", "responseSchema": SCHEMA, "temperature": 0.9},
    }
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
    for attempt in range(3):
        req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                     headers={"Content-Type": "application/json", "x-goog-api-key": KEY})
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                data = json.loads(r.read())
            break
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504) and attempt < 2:
                time.sleep(30 * (attempt + 1))
                continue
            raise RuntimeError(f"Gemini HTTP {e.code}: {e.read()[:300]!r}")
    return json.loads(data["candidates"][0]["content"]["parts"][0]["text"])["items"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--force", action="store_true")
    ap.add_argument("-n", type=int, default=6)
    args = ap.parse_args()
    now = datetime.now(VN)
    today = now.strftime("%Y-%m-%d")
    try:
        old = json.load(open(OUT, encoding="utf-8"))
    except Exception:
        old = {}
    if old.get("date") == today and not args.force:
        print("Hôm nay đã có kiến thức mới, bỏ qua.")
        return
    if not KEY:
        print("Thiếu GEMINI_API_KEY, giữ nguyên kiến thức cũ.")
        return
    try:
        state = json.load(open(STATE, encoding="utf-8"))
    except Exception:
        state = {"titles": []}
    try:
        items = ask(args.n, state["titles"])
    except Exception as e:
        print(f"AI lỗi ({e}), giữ nguyên kiến thức cũ.")
        return
    items = [{k: str(i.get(k, "")).strip()[:400] for k in ("topic", "title", "body")} for i in items if i.get("title")]
    if len(items) < 3:
        sys.exit("Quá ít mẩu kiến thức, giữ nguyên file cũ.")
    json.dump({"date": today, "model": MODEL, "items": items}, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    state["titles"] = (state["titles"] + [i["title"] for i in items])[-200:]
    json.dump(state, open(STATE, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(f"Đã ghi {len(items)} mẩu kiến thức vào {OUT}.")


if __name__ == "__main__":
    main()
