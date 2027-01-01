"""Giọng đọc Mỹ (Kokoro, "Michael") cho app Lenish: mỗi từ, mỗi câu ví dụ một file nhỏ trong docs/voice/.

  python scripts/voice.py --list           đếm những câu chưa có giọng (không cần thư viện)
  python scripts/voice.py --make [MODEL]   tạo các file còn thiếu (cần sherpa-onnx 1.x, numpy, ffmpeg)

Tên file là mã băm của câu, app tự tính ra nên không cần mục lục:
  docs/voice/<2 ký tự đầu>/<mã FNV-1a 64 bit của câu>.aac
Nguồn chỉ ĐỌC: docs/words.json, cụm từ trong video, kho từ ★ chung. Không sửa gì ở các nơi đó.
"""
import glob, json, os, subprocess, sys, tempfile, urllib.request, wave

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "docs", "voice")
SAVED = "https://tv-video-daily-default-rtdb.asia-southeast1.firebasedatabase.app/sync/nhaminh-mrs7zgnr-4uh33v3t/words.json"
SPEAKER, SPEED = 6, 0.92          # am_michael
MAX_PER_RUN, MAX_LENGTH = int(os.environ.get("VOICE_MAX", 400)), 220
# Chữ viết tắt mà máy đọc sai
SPELLED = {"IELTS": "eye-elts", "24/7": "twenty-four seven", "SOS": "S.O.S."}


def name(text):
    x = 0xCBF29CE484222325
    for byte in text.encode():
        x = ((x ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return f"{x:016x}"


def path(text):
    n = name(text)
    return os.path.join(OUT, n[:2], n + ".aac")


def load(file):
    with open(file, encoding="utf-8") as f:
        return json.load(f)


def texts():
    """Mọi từ và câu app có thể đọc, từ mới lưu lên trước."""
    rows = []
    try:
        with urllib.request.urlopen(SAVED, timeout=20) as r:
            saved = [o for o in (json.load(r) or {}).values() if isinstance(o, dict)]
    except Exception as e:
        print("Chưa đọc được kho từ ★, lần sau thử lại:", type(e).__name__)
        saved = []
    hidden = {str(o.get("w", "")).lower() for o in saved if o.get("del")}
    for o in saved + load(os.path.join(ROOT, "docs", "words.json")):
        if str(o.get("w", "")).lower() not in hidden:
            rows += [o.get("w"), o.get("ex")]
    for file in sorted(glob.glob(os.path.join(ROOT, "docs", "video-data", "phrases", "*.json"))):
        if os.path.basename(file) == "index.json":
            continue
        for p in load(file).get("phrases", []):
            # Cụm quá dài không hiện trên thẻ của app
            if len(p.get("phrase", "")) <= 26 and len(p.get("example_en", "")) <= 80:
                rows += [p["phrase"], p["example_en"]]
    # Câu ví dụ thứ hai và các cụm từ cũ chỉ còn trong app
    rows += load(os.path.join(ROOT, "scripts", "voice_extra.json"))
    out = {}
    for t in rows:
        t = t.strip() if isinstance(t, str) else ""
        if t and len(t) <= MAX_LENGTH and any(c.isalnum() for c in t):
            out[t] = True
    return list(out)


def make(missing, model):
    import numpy as np
    import sherpa_onnx

    kokoro = sherpa_onnx.OfflineTtsKokoroModelConfig(
        model=f"{model}/model.onnx", voices=f"{model}/voices.bin", tokens=f"{model}/tokens.txt", data_dir=f"{model}/espeak-ng-data")
    tts = sherpa_onnx.OfflineTts(sherpa_onnx.OfflineTtsConfig(
        model=sherpa_onnx.OfflineTtsModelConfig(kokoro=kokoro, num_threads=os.cpu_count() or 2)))
    made = 0
    with tempfile.TemporaryDirectory() as tmp:
        for text in missing:
            say = text if text[-1] in ".!?" else text + "."
            for a, b in SPELLED.items():
                say = say.replace(a, b)
            audio = tts.generate(say, sid=SPEAKER, speed=SPEED)
            x, rate = np.array(audio.samples, dtype=np.float32), audio.sample_rate
            if not len(x) or abs(x).max() < 0.01:
                print("Không đọc được:", text)
                continue
            # Cắt khoảng lặng, làm êm hai đầu, mọi câu to bằng nhau
            on = np.where(abs(x) > 0.012 * abs(x).max())[0]
            x = x[max(0, on[0] - int(0.06 * rate)):on[-1] + int(0.14 * rate)]
            k = min(int(0.012 * rate), len(x) // 2)
            x[:k] *= np.linspace(0, 1, k)
            x[-k:] *= np.linspace(1, 0, k)
            loud = np.sqrt(np.mean(x[abs(x) > 0.03 * abs(x).max()] ** 2))
            x = x * min(0.13 / loud, 0.95 / abs(x).max())
            wav, aac = os.path.join(tmp, "a.wav"), os.path.join(tmp, "a.aac")
            with wave.open(wav, "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(2)
                w.setframerate(rate)
                w.writeframes((x * 32767).astype(np.int16).tobytes())
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "aac", "-b:a", "32k", "-f", "adts", aac], check=True)
            os.makedirs(os.path.dirname(path(text)), exist_ok=True)
            with open(aac, "rb") as a, open(path(text), "wb") as b:
                b.write(a.read())
            made += 1
    print(f"Đã tạo {made} file giọng.")


if __name__ == "__main__":
    # VOICE_PART=2/12: chỉ làm phần thứ 2 trong 12 phần, để chia cho nhiều máy
    part, parts = map(int, os.environ.get("VOICE_PART", "0/1").split("/"))
    todo = [t for t in texts() if int(name(t), 16) % parts == part and not os.path.exists(path(t))]
    print(f"{len(todo)} câu chưa có giọng.")
    if "--make" in sys.argv:
        make(todo[:MAX_PER_RUN], sys.argv[-1])
    elif os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as f:
            f.write(f"missing={len(todo)}\n")
