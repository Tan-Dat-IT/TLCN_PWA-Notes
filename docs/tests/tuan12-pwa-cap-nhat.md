# Tuần 12 — cập nhật PWA và giữ dữ liệu offline

## Lỗi và cách xử lý

`skipWaiting: true` cho phép Service Worker mới kích hoạt khi các tab còn mở.
Workbox dọn các tài nguyên không còn trong manifest lúc kích hoạt; vì vậy chỉ
hoãn `location.reload()` chưa đủ giữ các chunk của bản cũ khi người dùng đang nhập.
Xem [vòng đời precache của Workbox](https://developer.chrome.com/docs/workbox/modules/workbox-precaching).

Chuyển sang `registerType: 'prompt'`, `skipWaiting: false` và giữ đăng ký native.
App tải sẵn bản mới ở trạng thái `waiting`, tiếp tục dùng cache cũ cho đến khi
đóng toàn bộ tab/cửa sổ Notes, kể cả cửa sổ PWA đã cài. Lần mở tiếp theo dùng
bản mới đã tải. Không xóa IndexedDB hoặc hàng đợi đồng bộ.

Người dùng cần lưu nội dung trước khi đóng app. Tải lại một tab trong khi vẫn
còn tab Notes khác không buộc Service Worker đang chờ kích hoạt.

## Kết quả kiểm tra ngày 05/12/2026

Môi trường: Playwright Chromium, bản production, profile thử riêng, máy chủ local
`127.0.0.1:4174`. API thử trả 503 ở bước đẩy dữ liệu để giữ hàng đợi chưa đồng bộ;
không dùng tài khoản hoặc dữ liệu thật. Mô phỏng hai bản A/B bằng cách đổi revision
`index.html` và bỏ một chunk cũ khỏi manifest cùng thư mục phục vụ.

| Trường hợp | Kết quả quan sát |
| --- | --- |
| Nhận bản B khi form thêm công việc đang có nội dung | Worker mới ở `installed/waiting`; form vẫn giữ nguyên nội dung, trang vẫn dùng A |
| Chunk của A đã bị gỡ khỏi máy chủ | Tab đang mở vẫn đọc được chunk từ cache của A |
| Mở thêm tab Notes và lưu công việc | B tiếp tục chờ, cache cũ vẫn còn dù form đã đóng |
| Đóng hết trang Notes rồi mở lại | Trang dùng B; `waiting` không còn; chunk cũ được dọn khỏi cache |
| Chuyển offline rồi tải lại B | App vẫn mở; công việc vừa lưu vẫn hiển thị và có `synced = 0` trong IndexedDB |
| Xem offline ở 1440×1000 và 375×812 | Nội dung và trạng thái offline hiển thị; trang mobile không tràn ngang, Kanban cuộn trong bảng |

Kiểm tra tự động:

```powershell
cd frontend
npm test -- src/lib/pwaUpdates.test.ts src/test/push-sw.test.ts
npm run build
```

Kết quả: 19 test đạt; TypeScript, Vite và quá trình sinh Service Worker thành công.

## Kiểm tra lại khi triển khai

1. Mở bản A trên HTTPS hoặc localhost, chờ Service Worker điều khiển trang.
2. Mở form và nhập nội dung nhưng chưa lưu; triển khai bản B.
3. Dùng DevTools > Application > Service Workers > Update để tải B, giữ
   `Update on reload` và `Bypass for network` ở trạng thái tắt; không bấm `skipWaiting`.
4. Xác nhận B đang chờ, nội dung form còn nguyên và các tab đang dùng A.
5. Lưu nội dung, đóng toàn bộ tab/cửa sổ Notes rồi mở lại; xác nhận đã nhận B.
6. Chuyển Network sang Offline và tải lại; xác nhận app mở được và dữ liệu
   chưa đồng bộ vẫn còn. Việc đồng bộ lên SQL Server kiểm tra riêng theo
   [CRUD offline](crud-offline.md).
