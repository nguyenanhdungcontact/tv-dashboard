#!/usr/bin/env python3
"""
Gộp hai bản của cùng một file JSON dữ liệu video khi Mac và GitHub Actions cùng sửa trong một ngày.

  python scripts/merge_json.py BẢN_TRÊN_GITHUB BẢN_TRÊN_MÁY > file.json

Quy tắc (giữ được hết dữ liệu của cả hai bên):
- object: gộp mọi khoá, khoá trùng thì gộp tiếp vào trong;
- danh sách các object có "id" (videos, rows): gộp theo id, giữ thứ tự bản trên GitHub rồi thêm phần mới của máy;
- danh sách khác: hợp, giữ thứ tự;
- số: lấy số lớn hơn (vd. số video đã thêm trong ngày);
- chuỗi: lấy giá trị lớn hơn (ngày dạng 2026-12-05 so sánh đúng thứ tự); khác kiểu thì lấy bản trên máy.
Thoát với mã 1 nếu một trong hai file không phải JSON hợp lệ (để script gọi biết mà dừng).
"""
import json
import sys


def merge(a, b):
    if isinstance(a, dict) and isinstance(b, dict):
        out = dict(a)
        for k, v in b.items():
            out[k] = merge(a[k], v) if k in a else v
        return out
    if isinstance(a, list) and isinstance(b, list):
        if all(isinstance(x, dict) and "id" in x for x in a + b):
            pos, out = {}, []
            for x in a:
                pos[x["id"]] = len(out)
                out.append(x)
            for x in b:
                if x["id"] in pos:
                    out[pos[x["id"]]] = merge(out[pos[x["id"]]], x)
                else:
                    pos[x["id"]] = len(out)
                    out.append(x)
            return out
        out = list(a)
        for x in b:
            if x not in out:
                out.append(x)
        return out
    if isinstance(a, bool) or isinstance(b, bool):
        return b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return max(a, b)
    if isinstance(a, str) and isinstance(b, str):
        return max(a, b)
    return b


def main():
    try:
        a = json.load(open(sys.argv[1], encoding="utf-8"))
        b = json.load(open(sys.argv[2], encoding="utf-8"))
    except Exception as e:  # file hỏng: không đoán, để người xem
        print(f"merge_json: không đọc được JSON ({e})", file=sys.stderr)
        sys.exit(1)
    json.dump(merge(a, b), sys.stdout, ensure_ascii=False, indent=1)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
