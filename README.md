# VCamHide (RootHide iOS Virtual Camera)

Tweak iOS hỗ trợ **RootHide** (`THEOS_PACKAGE_SCHEME=roothide`) cho phép áp dụng **Hình ảnh** hoặc **Video (tự động lặp)** vào camera trực tiếp.

## Tính năng
- **Áp dụng Hình ảnh & Video**: Hỗ trợ chọn ảnh/video trực tiếp từ Thư viện ảnh (`PHPickerViewController`) qua **App VCamHide** trên màn hình chính hoặc **nút nổi VCam** ngay trong app đang mở camera.
- **Hook đầy đủ luồng Camera**:
  - `AVCaptureVideoDataOutput` (hỗ trợ cả `32BGRA` và `420f`/`420v` NV12)
  - `AVCaptureVideoPreviewLayer` (hiển thị khung preview khớp ảnh/video đang áp dụng)
  - `AVCapturePhoto` (chụp ảnh tĩnh)
- **Tùy chỉnh**: Xoay góc (`0°`, `90°`, `180°`, `270°`), lật gương (`Mirror`), tỉ lệ `Fill / Fit`, chạm đúp **3 ngón tay** để ẩn/hiện nút nổi.

## Cách đưa lên GitHub và lấy link cài Sileo
1. Tạo một repository mới trên GitHub (ví dụ: `vcamhide-roothide`, để chế độ **Public**).
2. Vào **Settings → Pages → Build and deployment → Source**, chọn **GitHub Actions**.
3. Push toàn bộ thư mục này lên nhánh `main`:
   ```bash
   git init -b main
   git add .
   git commit -m "Initial VCamHide RootHide"
   git remote add origin https://github.com/tuandeptraihaha/vcamhide-roothide.git
   git push -u origin main
   ```
4. Sau khi tab **Actions** chạy xong (~2 phút), mở Sileo → **Sources → Add**:
   ```
   https://tuandeptraihaha.github.io/vcamhide-roothide/
   ```
5. Trong **RootHide App (VarClean / AppList)**, bật inject tweak cho app cần dùng camera.
