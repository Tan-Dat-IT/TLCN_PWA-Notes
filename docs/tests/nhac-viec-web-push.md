# Kiểm thử nhắc việc bằng Web Push

## Điều kiện

- Chạy production/preview bằng HTTPS trên client hoặc `localhost` trên chính máy.
- Có VAPID hợp lệ và trình duyệt cho phép thông báo.
- Máy server và client có Internet để liên lạc dịch vụ push.

## Các bước

1. Đăng nhập, mở mục Nhắc việc và bật subscription.
2. Bấm Gửi thử; xác nhận thông báo hệ điều hành xuất hiện.
3. Tạo công việc có hạn gần và đồng bộ.
4. Đóng tab/ứng dụng nhưng giữ trình duyệt được phép chạy nền.
5. Chờ scheduler quét và xác nhận nhận thông báo đúng tài khoản.
6. Đổi hạn, đồng bộ và xác nhận có thể nhắc lại theo mốc mới.
7. Đăng xuất; xác nhận subscription của profile được gỡ.
8. Thử trên Chrome và Edge; ghi rõ phiên bản, OS và cài đặt chạy nền.

Không khẳng định PASS nếu chỉ thấy subscription trong SQL; bằng chứng cần có thông báo thực tế trên hệ điều hành.
