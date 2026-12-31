# debug.luau
# Advanced Debug Console v2.0.0 — Multi-File GitHub Edition

Dự án đã được tách thành nhiều file nhỏ độc lập để tránh triệt để giới hạn **200 local / 200 upvalue** của Roblox Luau và dễ dàng báo lỗi chính xác từng module.

## Cấu trúc thư mục

- `loader.luau`: File chạy chính (chỉ cần sửa `BASE_URL` sang link Raw GitHub của bạn).
- `core.luau`: Services, `Config`, `Theme`, `EnvCaps`, `ResourceManager`, Safe Utilities, JSON/Hash, UI Shell.
- `modules/`:
  - `logger.luau` — Logger System (lọc loại/thời gian/★, gộp trùng, tạm dừng, auto-cleanup).
  - `inspector.luau` — Instance Inspector (Attributes, Properties, restricted vs missing, theo dõi thay đổi, Destroy).
  - `perf.luau` — Performance Monitor (FPS/Ping/RAM/FrameTime thực tế hoặc `N/A`, biểu đồ 60 thanh, cảnh báo).
  - `remotes.luau` — Remote Monitor + Fire Spy (chỉ đọc thụ động, không tự gọi Remote).
  - `modules_inspector.luau` — Module Inspector (không tự động `require` Module lạ).
  - `tree.luau` — Tree Explorer + Dò UI / Dò vật 3D.
  - `export.luau` — Export Manager (6 preset, `INDEX.json`, `AI_Context/`, backup, ghi tạm `.tmp`, hash diff).

## Cách sử dụng

1. Upload toàn bộ `core.luau` và thư mục `modules/` lên repository GitHub của bạn.
2. Mở `loader.luau`, thay `BASE_URL` thành link Raw GitHub (có `/` ở cuối), ví dụ:
   ```lua
   local BASE_URL = "https://raw.githubusercontent.com/TenUser/TenRepo/main/"
   ```
3. Chạy `loader.luau` trên Roblox Client. Nếu có module lỗi, console F9 sẽ in rõ **tên file** và **dòng lỗi** mà không làm sập toàn bộ các tab còn lại.
