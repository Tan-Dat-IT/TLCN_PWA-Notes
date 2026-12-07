# Triển khai và vận hành PWA Notes

GitHub Actions kiểm tra Backend và Frontend trên Windows với Node.js 24. Workflow dùng hai lockfile để cài dependencies, chạy các bộ test trong repo rồi build TypeScript và Vite PWA. Các lượt chạy trên nhánh được cấu hình tạo artifact chứa Express, migration và frontend production. Kiểm tra SQL ở môi trường đích gồm migration, kiểm tra schema khi khởi động và đồng bộ dữ liệu demo.

Máy Windows tải artifact qua HTTPS từ GitHub. Script chỉ chọn lượt CI thành công từ nhánh đã duyệt và xác nhận SHA-256 trước khi giải nén. Máy đích cài dependencies production, chạy migration trên SQL Server rồi chuyển phiên bản và khởi động lại ứng dụng. Sau khi URL qua kiểm tra, GitHub nhận trạng thái triển khai của đúng commit.

## Chuẩn bị máy Windows

- Cài Node.js 24, Git, SQL Server và Ollama với các model dùng để demo. Khởi tạo database cho môi trường nếu chưa có bằng schema hiện hành. Với database có dữ liệu, sao lưu trước khi nâng cấp.
- Tạo một thư mục vận hành ngoài checkout. Lưu cấu hình máy chủ tại `config/backend.env` và giới hạn quyền đọc cho tài khoản vận hành. Cấu hình URL, cổng, SQL Server, JWT và Ollama theo README dự án. Git Credential Manager của tài khoản vận hành cần có quyền tải artifact và ghi trạng thái deployment trong repo.
- Giữ cấu hình reverse proxy trong README nếu máy đang có HTTPS proxy. Khi chạy trực tiếp trên LAN, đặt `HOST` là địa chỉ LAN của máy, đặt `APP_BASE_URL` theo URL HTTPS và trỏ `TLS_CERT_FILE`, `TLS_KEY_FILE` đến chứng chỉ và khóa PEM trên máy. Chrome hoặc Edge cần tin cậy chứng chỉ của URL. Giữ quyền truy cập trong mạng nội bộ.
- Chỉ cho tác vụ đồng bộ theo dõi nhánh có người được phân quyền cập nhật. Chép các script từ phiên bản đã duyệt vào thư mục `ops` của máy đích.

## Đăng ký tác vụ

Đoạn PowerShell sau dùng một tài khoản Windows có phiên đăng nhập trên máy demo. Task ứng dụng giữ Express chạy và khởi động lại khi tài khoản đăng nhập. Task triển khai kiểm tra nhánh đã duyệt mỗi 5 phút. Điền đường dẫn PEM công khai nếu URL dùng chứng chỉ tự ký.

~~~powershell
$root = Join-Path $env:LOCALAPPDATA 'PwaNotesTLCN'
$url = Read-Host 'URL HTTPS của môi trường'
$branch = Read-Host 'Nhánh đã duyệt'
$ca = Read-Host 'Đường dẫn PEM công khai, có thể để trống'
$account = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$shell = (Get-Command powershell.exe).Source
$argsBase = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File'
$appTask = 'PWA Notes TLCN LAN'
$principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
$appArgs = "$argsBase ""$root\ops\start-release.ps1"" -Root ""$root"""
$appAction = New-ScheduledTaskAction -Execute $shell -Argument $appArgs -WorkingDirectory $root
$appTrigger = New-ScheduledTaskTrigger -AtLogOn -User $account
$appSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $appTask -Action $appAction -Trigger $appTrigger -Principal $principal -Settings $appSettings

$syncArgs = "$argsBase ""$root\ops\sync-release.ps1"" -Root ""$root"" -TaskName ""$appTask"" -Url ""$url"" -Branch ""$branch"""
if ($ca) { $syncArgs += " -CaFile ""$ca""" }
$syncAction = New-ScheduledTaskAction -Execute $shell -Argument $syncArgs -WorkingDirectory $root
$syncTrigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(5) -RepetitionInterval (New-TimeSpan -Minutes 5)
$syncSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName 'PWA Notes TLCN CD' -Action $syncAction -Trigger $syncTrigger -Principal $principal -Settings $syncSettings
Start-ScheduledTask -TaskName 'PWA Notes TLCN CD'
~~~

## Kiểm tra và khôi phục

- Xem kết quả CI trong GitHub Actions và trạng thái phát hành trong GitHub Deployments. Biên nhận trên máy đích lưu thời gian, SHA, lượt chạy, kết quả migration và từng phép kiểm tra HTTP.
- Kiểm tra đường dẫn `/release.json` để đối chiếu commit đang chạy. Kiểm tra đăng nhập, tạo ghi chú offline, tải lại, kết nối lại và đọc dữ liệu đã đồng bộ. Dùng tài khoản thử để kiểm tra tạo nháp, hỏi đáp có nguồn và gợi ý kế hoạch.
- Nếu candidate không phục vụ đúng URL, script phục hồi phiên bản ứng dụng trước và kiểm tra lại. Migration đã chạy có thể thay đổi schema. Dùng bản sao lưu SQL nếu cần khôi phục dữ liệu.
- Duy trì máy chạy, phiên Windows đăng nhập và địa chỉ LAN ổn định trong thời gian demo. Khi địa chỉ thay đổi, cập nhật URL và chứng chỉ trước khi chia sẻ lại đường dẫn. Khi chuyển nhánh triển khai, cập nhật đối số của task CD sang nhánh đã được nhóm duyệt.
