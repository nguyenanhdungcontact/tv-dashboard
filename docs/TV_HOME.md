# TV Home: màn hình chính riêng cho TV Xiaomi (Google TV)

Thay màn hình Google TV đầy quảng cáo bằng một màn hình của riêng mình:

- **Ứng dụng hay dùng** (tự đoán lần đầu: YouTube, Netflix, FPT Play, VieON…; ghim/bỏ ghim/đổi chỗ bằng remote)
- **Ảnh yêu thích** làm nền, tự đổi mỗi 45 giây; không bấm remote 3 phút thì thành khung ảnh
- **Lịch** dương + âm, ngày lễ Việt Nam và ngày riêng của nhà (`docs/events.json`)
- **Từ vựng hôm nay** (3 từ/ngày lấy từ `words.json`, OK để đọc to và sang từ kế)
- **Bạn có biết**: 6 kiến thức mới mỗi ngày (`knowledge.json`, Gemini viết lúc 6:00)
- **Tin hay hôm nay** từ bản tin sẵn có (`brief.json`, cập nhật 6:00 và 17:00)
- Thời tiết TP.HCM, giờ, lời chào; ô **Sao băng từ vựng** mở dashboard cũ

Không root, không đụng hệ thống: Google TV gốc vẫn còn nguyên, trả lại bằng một lệnh.

## Cách nó chạy

1. App TV Home (thư mục `app/`) là một launcher: hiện trang `docs/home.html`, liệt kê và mở app thật trên TV.
2. Đặt nó làm màn hình chính bằng ADB (`cmd package set-home-activity`).
3. Google TV hay "giành lại" nút Home, nên app có thêm một dịch vụ Trợ năng nhỏ: thấy màn hình
   Google TV hiện lên (hoặc nút Home / nút Ứng dụng trên remote Xiaomi) là mở TV Home ngay.
   Đây cũng là cách Projectivy Launcher và các bài hướng dẫn mới nhất (cuối 2026) dùng trên TV Xiaomi.

## Cài lần đầu (khoảng 10 phút)

**Trên TV**
1. Cài đặt → Hệ thống → Giới thiệu → bấm OK 7 lần vào **Bản dựng hệ điều hành Android TV** cho tới khi báo "Bạn đã là nhà phát triển".
2. Cài đặt → Hệ thống → **Tùy chọn cho nhà phát triển** → bật **Gỡ lỗi USB** và **Gỡ lỗi không dây** (Wireless debugging).
3. Mở **Gỡ lỗi không dây**: màn hình này hiện **IP:cổng** để kết nối, ví dụ `192.168.50.162:41169`.

**Trên Mac** (Terminal, trong thư mục `tv-dashboard`). Không cần Homebrew: lần đầu script tự tải
`adb` (Android platform-tools của Google) vào `~/.tv-home/platform-tools`.

Ghép đôi một lần (Android 11 trở lên):
1. Trên TV, trong Gỡ lỗi không dây, chọn **Ghép nối thiết bị bằng mã ghép nối**. TV hiện mã 6 số và một IP:cổng **ghép đôi** (khác cổng kết nối).
2. Khi bảng mã còn mở, chạy:
```bash
./scripts/tv_setup.sh pair 192.168.50.162:37123 123456   # IP:cổng ghép đôi và mã trên TV
```

Rồi kết nối và cài:
```bash
./scripts/tv_setup.sh connect 192.168.50.162:41169   # IP:cổng hiện ở màn hình Gỡ lỗi không dây
./scripts/tv_setup.sh install                        # tải APK mới nhất từ GitHub rồi cài
./scripts/tv_setup.sh home                           # đặt làm màn hình chính + bật bắt nút Home
```

- TV đời cũ không có "Gỡ lỗi không dây": bỏ bước pair, chỉ cần `connect 192.168.50.162` (cổng 5555).
- Cổng kết nối đổi mỗi lần TV khởi động lại hoặc tắt/bật Gỡ lỗi không dây. Khi đó chạy lại `connect` với cổng mới; không cần ghép đôi lại.
- `adb devices` hiện cùng một TV hai lần (một dòng IP:cổng, một dòng `adb-…_adb-tls-connect._tcp`) là bình thường. Script tự chọn đúng một dòng; muốn chỉ định thì `export ANDROID_SERIAL=192.168.50.162:41169`.
- APK luôn tải được ở trang Releases của repo (`tv-home.apk`); có file sẵn thì `./scripts/tv_setup.sh install đường/dẫn/tv-home.apk`.

**Ảnh yêu thích** làm nền, tự đổi mỗi 45 giây; không bấm remote 3 phút thì thành khung ảnh
- **Lịch** dương + âm, ngày lễ Việt Nam và ngày riêng của nhà (`docs/events.json`)
- **Từ vựng hôm nay** (3 từ/ngày lấy từ `words.json`, OK để đọc to và sang từ kế)
- **Bạn có biết**: 6 kiến thức mới mỗi ngày (`knowledge.json`, Gemini viết lúc 6:00)
- **Tin hay hôm nay** từ bản tin sẵn có (`brief.json`, cập nhật 6:00 và 17:00)
- Thời tiết TP.HCM, giờ, lời chào; ô **Sao băng từ vựng** mở dashboard cũ

Không root, không đụng hệ thống: Google TV gốc vẫn còn nguyên, trả lại bằng một lệnh.

## Cách nó chạy

1. App TV Home (thư mục `app/`) là một launcher: hiện trang `docs/home.html`, liệt kê và mở app thật trên TV.
2. Đặt nó làm màn hình chính bằng ADB (`cmd package set-home-activity`).
3. Google TV hay "giành lại" nút Home, nên app có thêm một dịch vụ Trợ năng nhỏ: thấy màn hình
   Google TV hiện lên (hoặc nút Home / nút Ứng dụng trên remote Xiaomi) là mở TV Home ngay.
   Đây cũng là cách Projectivy Launcher và các bài hướng dẫn mới nhất (cuối 2026) dùng trên TV Xiaomi.

## Cài lần đầu (khoảng 10 phút)

**Trên TV**
1. Cài đặt → Hệ thống → Giới thiệu → bấm OK 7 lần vào **Bản dựng hệ điều hành Android TV** cho tới khi báo "Bạn đã là nhà phát triển".
2. Cài đặt → Hệ thống → **Tùy chọn cho nhà phát triển** → bật **Gỡ lỗi USB** (và **Gỡ lỗi qua mạng** nếu có).
3. Xem IP của TV: Cài đặt → Mạng và Internet → bấm vào mạng Wi-Fi đang dùng.

**Trên Mac** (trong thư mục `tv-dashboard`)
```bash
brew install android-platform-tools gh      # một lần
./scripts/tv_setup.sh connect 192.168.1.50   # thay bằng IP của TV; trên TV chọn "Luôn cho phép"
./scripts/tv_setup.sh install                # tải APK mới nhất từ GitHub Actions rồi cài
./scripts/tv_setup.sh home                   # đặt làm màn hình chính + bật bắt nút Home
```

**Ảnh yêu thích**: bỏ ảnh vào `~/Pictures/TV Home` (hoặc thư mục bất kỳ) rồi
```bash
./scripts/tv_setup.sh photos                      # hoặc: ./scripts/tv_setup.sh photos ~/Pictures/Gia\ đình
```
Ảnh được thu nhỏ rồi chép thẳng vào TV (thư mục riêng của app), **không** đưa lên GitHub.

**Bớt quảng cáo thêm (tuỳ chọn)**
```bash
./scripts/tv_setup.sh debloat    # hỏi từng app quảng cáo/theo dõi trước khi tắt
```
Trên TV có thể bật thêm: Cài đặt → Tài khoản → Google TV → **Chế độ chỉ dùng ứng dụng**.

## Dùng bằng remote

| Nút | Tác dụng |
|---|---|
| Mũi tên | Di chuyển giữa các ô |
| OK | Mở app / sang từ kế / mở bản tin, kiến thức / lịch tháng sau |
| Giữ OK hoặc nút Menu (☰) trên một app | Ghim, bỏ ghim, chuyển trái/phải, thông tin app (gỡ, tắt) |
| Ô "Tất cả ứng dụng" | Mọi app trên TV; giữ OK để ghim lên màn hình chính |
| Back | Đóng bảng đang mở |
| Home | Luôn về TV Home |
| Ô "Màn hình Google TV gốc" (trong Tất cả ứng dụng) | Mở Google TV gốc 5 phút (ví dụ để vào Google Play) |

## Sửa nội dung

- Ngày riêng: sửa `docs/events.json`, ví dụ `{"date": "L03-15", "title": "Giỗ ông nội"}` (L = âm lịch), `{"date": "08-20", "title": "Sinh nhật Mai"}`.
- Giao diện: sửa `docs/home.html`, đẩy lên GitHub là TV tự lấy bản mới (không cần cài lại APK).
- Xem thử trên Mac: `python3 -m http.server 8765 --directory docs` rồi mở http://localhost:8765/home.html (dùng phím mũi tên, Enter, phím Menu).

## Nút Home chưa ăn?

- `./scripts/tv_setup.sh status` xem màn hình chính và Trợ năng đang bật.
- Vào Cài đặt → Hệ thống → Trợ năng → **TV Home – nút Home** và bật tay.
- Một số bản cập nhật Google TV chặn cách này; khi đó TV Home vẫn mở được từ hàng ứng dụng, và màn hình gốc nên bật "Chế độ chỉ dùng ứng dụng".

## Trả lại như cũ

```bash
./scripts/tv_setup.sh restore     # màn hình Google TV + bật lại app đã tắt
adb uninstall dev.tvdash.app      # nếu muốn gỡ hẳn
```
