# Kiểm thử phân quyền user admin root

| Tình huống | Kết quả mong đợi |
| --- | --- |
| User thường gọi `/api/admin/*` | HTTP 403 |
| Admin chưa được gán user | Không thấy và không truy cập được user đó |
| Root gán user cho admin | Admin thấy đúng user được gán |
| Admin xem ghi chú user được gán | Chỉ đọc, không sửa/xóa thay user |
| Admin truy cập user ngoài phạm vi bằng ID | HTTP 403 hoặc 404 theo chính sách API |
| Admin tạo user/phân quyền admin | Bị từ chối; chỉ root được phép |
| Root thăng/hạ quyền | Vai trò cập nhật; hồ sơ đang dùng được làm mới |
| Hạ admin về user | Các liên kết ManagedByAdminId liên quan được dọn trong transaction |
| Khóa tài khoản | Tài khoản bị từ chối đăng nhập/sử dụng token theo chính sách |
| Hành động quản trị | Audit log ghi người thực hiện, mục tiêu, hành động và thời gian |

Không dùng tài khoản thật làm mục tiêu kiểm thử phá hủy. Tạo user có tiền tố `qa_`, ghi lại ID và xóa đúng dữ liệu thử sau kiểm tra.
