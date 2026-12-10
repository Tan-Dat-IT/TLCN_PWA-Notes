# Kiến trúc triển khai và kiểm thử

[← Mục lục](00-MUC-LUC.md)

Người dùng desktop/laptop và điện thoại mở cùng URL HTTPS của server. Giao diện mobile đã kiểm tra bằng viewport/cảm ứng giả lập; chưa nghiệm thu điện thoại vật lý, bàn phím ảo, cài PWA hay nhận push trên điện thoại. Các URL `localhost:5173/4173` bên dưới dành cho lập trình viên.

Vite dev/preview bind `0.0.0.0` để có thể kiểm thử từ máy khác trong LAN, nhưng client truy cập bằng IP/hostname thật của server (`http://<IP-LAN>:4173`), không dùng `0.0.0.0` làm URL. Cách này không thay thế URL HTTPS bàn giao chính thức.

## 1. Môi trường development

Môi trường tái lập bản bàn giao: **Node.js 24.21.0, npm 11.19.0**, dùng `npm ci` trong từng workspace với lockfile đi kèm. Không dùng yêu cầu Node 20+ của tài liệu cũ: Vitest/jsdom hiện đã khóa cần Node mới hơn. ZIP source chỉ chứa `.env.example`; mỗi máy giữ `.env` riêng và không gửi database, dependency, build hoặc cache trong gói source.

```mermaid
%%{init: {"theme":"base","themeVariables":{"darkMode":false,"background":"#ffffff","primaryColor":"#eaf2ff","primaryTextColor":"#172033","primaryBorderColor":"#5b6b88","secondaryColor":"#edf8f0","secondaryTextColor":"#172033","secondaryBorderColor":"#5b6b88","tertiaryColor":"#fff7e6","tertiaryTextColor":"#172033","tertiaryBorderColor":"#7c6a46","lineColor":"#475569","textColor":"#172033","mainBkg":"#eaf2ff","nodeBorder":"#5b6b88","clusterBkg":"#f8fafc","clusterBorder":"#94a3b8","edgeLabelBackground":"#ffffff","actorBkg":"#eaf2ff","actorBorder":"#5b6b88","actorTextColor":"#172033","signalColor":"#475569","signalTextColor":"#172033","labelBoxBkgColor":"#ffffff","labelTextColor":"#172033","fontFamily":"Arial, sans-serif"},"themeCSS":"svg { background-color: #ffffff !important; }"}}%%
flowchart LR
    Browser[Browser :5173] --> Vite[Vite dev server]
    Vite -->|Proxy /api| Express[Express :4000]
    Express --> SQL[(SQL Server)]
    Express --> Ollama[Ollama :11434]
    Express --> SMTP[SMTP tùy chọn]
    Express --> Push[Push provider tùy chọn]
```

```powershell
# Terminal backend
cd backend
npm.cmd ci
npm.cmd run migrate
npm.cmd start

# Terminal frontend
cd frontend
npm.cmd ci
npm.cmd run dev
```

Vite development phù hợp CRUD, auth, sync và AI. Web Push cần Service Worker nên phải kiểm tra bằng bản build/preview hoặc production.

## 2. Môi trường production đơn giản

```mermaid
%%{init: {"theme":"base","themeVariables":{"darkMode":false,"background":"#ffffff","primaryColor":"#eaf2ff","primaryTextColor":"#172033","primaryBorderColor":"#5b6b88","secondaryColor":"#edf8f0","secondaryTextColor":"#172033","secondaryBorderColor":"#5b6b88","tertiaryColor":"#fff7e6","tertiaryTextColor":"#172033","tertiaryBorderColor":"#7c6a46","lineColor":"#475569","textColor":"#172033","mainBkg":"#eaf2ff","nodeBorder":"#5b6b88","clusterBkg":"#f8fafc","clusterBorder":"#94a3b8","edgeLabelBackground":"#ffffff","actorBkg":"#eaf2ff","actorBorder":"#5b6b88","actorTextColor":"#172033","signalColor":"#475569","signalTextColor":"#172033","labelBoxBkgColor":"#ffffff","labelTextColor":"#172033","fontFamily":"Arial, sans-serif"},"themeCSS":"svg { background-color: #ffffff !important; }"}}%%
flowchart LR
    Client[Trình duyệt desktop hoặc điện thoại] -->|Một URL HTTPS| Proxy[Reverse proxy]
    Proxy --> Node[Node / Express]
    Node --> Static[frontend/dist]
    Node --> API[API routes]
    API --> SQL[(SQL Server)]
    API --> Services[Ollama / SMTP / Push]
```

Quy trình build trên PowerShell:

```powershell
cd frontend
npm.cmd run build

cd ..\backend
$env:NODE_ENV='production'
npm.cmd start
```

Ở production, Express phục vụ `frontend/dist`. Asset có hash được cache immutable một năm; HTML dùng `no-cache` để nhận phiên bản mới.

Người dùng chỉ biết URL HTTPS ở reverse proxy; họ không truy cập trực tiếp cổng Node, Vite hoặc SQL Server.

## 3. Luồng khởi tạo database

```mermaid
%%{init: {"theme":"base","themeVariables":{"darkMode":false,"background":"#ffffff","primaryColor":"#eaf2ff","primaryTextColor":"#172033","primaryBorderColor":"#5b6b88","secondaryColor":"#edf8f0","secondaryTextColor":"#172033","secondaryBorderColor":"#5b6b88","tertiaryColor":"#fff7e6","tertiaryTextColor":"#172033","tertiaryBorderColor":"#7c6a46","lineColor":"#475569","textColor":"#172033","mainBkg":"#eaf2ff","nodeBorder":"#5b6b88","clusterBkg":"#f8fafc","clusterBorder":"#94a3b8","edgeLabelBackground":"#ffffff","actorBkg":"#eaf2ff","actorBorder":"#5b6b88","actorTextColor":"#172033","signalColor":"#475569","signalTextColor":"#172033","labelBoxBkgColor":"#ffffff","labelTextColor":"#172033","fontFamily":"Arial, sans-serif"},"themeCSS":"svg { background-color: #ffffff !important; }"}}%%
flowchart TD
    Choice{Database mới hay đang tồn tại?}
    Choice -->|Mới hoàn toàn| Schema[Chạy backend/schema.sql]
    Choice -->|Đang có dữ liệu| Migrate[npm run migrate]
    Schema --> Migrate
    Migrate --> Check[Backend checkDatabase]
    Check -->|Đủ bảng và cột| Start[Khởi động API]
    Check -->|Thiếu schema| Stop[Dừng và báo migration]
```

Không chạy lại `schema.sql` trên database đang có dữ liệu. Các thay đổi nâng cấp phải đi qua migration.

Bản hiện tại cần `014_task_status.sql`, **Dexie schema 5** và **sync protocol 4** cùng nhau. Sao lưu database trước nâng cấp; chạy `npm run migrate` trên môi trường đích, build frontend rồi khởi động lại backend. Cập nhật các tab còn dùng cache cũ; không xóa IndexedDB để ép cập nhật vì có thể còn thay đổi chưa đồng bộ. Service Worker mới có thể kích hoạt ngay; `pwaUpdates.ts` chờ form/bản nháp/dialog đóng trước khi tải lại giao diện.

## 4. Kiến trúc kiểm thử

```mermaid
%%{init: {"theme":"base","themeVariables":{"darkMode":false,"background":"#ffffff","primaryColor":"#eaf2ff","primaryTextColor":"#172033","primaryBorderColor":"#5b6b88","secondaryColor":"#edf8f0","secondaryTextColor":"#172033","secondaryBorderColor":"#5b6b88","tertiaryColor":"#fff7e6","tertiaryTextColor":"#172033","tertiaryBorderColor":"#7c6a46","lineColor":"#475569","textColor":"#172033","mainBkg":"#eaf2ff","nodeBorder":"#5b6b88","clusterBkg":"#f8fafc","clusterBorder":"#94a3b8","edgeLabelBackground":"#ffffff","actorBkg":"#eaf2ff","actorBorder":"#5b6b88","actorTextColor":"#172033","signalColor":"#475569","signalTextColor":"#172033","labelBoxBkgColor":"#ffffff","labelTextColor":"#172033","fontFamily":"Arial, sans-serif"},"themeCSS":"svg { background-color: #ffffff !important; }"}}%%
flowchart TB
    Unit[Unit tests<br/>validation, parser, auth, helper]
    Component[React component và hook tests<br/>jsdom + fake-indexeddb]
    API[API route tests<br/>Express + store/service giả lập]
    Build[TypeScript strict + Vite build]
    Live[Kiểm tra tích hợp thật<br/>SQL / Ollama / SMTP / Web Push]

    Unit --> Confidence[Độ tin cậy]
    Component --> Confidence
    API --> Confidence
    Build --> Confidence
    Live --> Confidence
```

| Lớp | Hiện trạng | Phạm vi |
| --- | --- | --- |
| Backend tự động | 243 test | Route, auth, ba luồng AI, mô phỏng, validation, push, rate limit |
| Frontend tự động | 300 test / 32 file source | Hook, IndexedDB, sync, hash navigation, Dashboard, Kanban, form AI chưa lưu, thống kê, component và Service Worker |
| Build | Thành công | TypeScript strict, bundle và PWA generation |
| Dependency audit | Chạy lại khi bàn giao | Không dùng số 0 của lần kiểm tra cũ làm bằng chứng cho dependency hiện tại |
| UI qua trình duyệt | Đã có lượt kiểm tra Playwright tạm thời | Desktop và viewport/cảm ứng mobile giả lập; API fixture trong RAM, có gọi Ollama thật, không ghi SQL người dùng |
| Tích hợp dịch vụ thật | Cần kiểm tra bổ sung trên môi trường demo | SMTP và nhận Web Push thật chưa nghiệm thu trong đợt UI; không suy ra từ test giả lập |

Con số 321 frontend ở các lượt chạy cũ có 20 test từ hai file bản sao trong `frontend/.cache/tuan05-filter/frontend` và một test `ComposerDrawer` cũ. Source bàn giao bỏ component cũ và giới hạn `test.include` ở `src/**/*.{test,spec}.{ts,tsx}`, nên tổng đúng là 300 frontend + 243 backend = 543 test, không gồm cache.

Lệnh kiểm tra:

```powershell
cd backend
npm.cmd test

cd ..\frontend
npm.cmd test -- --run
npm.cmd run build
```

## 5. Failure domains

```mermaid
%%{init: {"theme":"base","themeVariables":{"darkMode":false,"background":"#ffffff","primaryColor":"#eaf2ff","primaryTextColor":"#172033","primaryBorderColor":"#5b6b88","secondaryColor":"#edf8f0","secondaryTextColor":"#172033","secondaryBorderColor":"#5b6b88","tertiaryColor":"#fff7e6","tertiaryTextColor":"#172033","tertiaryBorderColor":"#7c6a46","lineColor":"#475569","textColor":"#172033","mainBkg":"#eaf2ff","nodeBorder":"#5b6b88","clusterBkg":"#f8fafc","clusterBorder":"#94a3b8","edgeLabelBackground":"#ffffff","actorBkg":"#eaf2ff","actorBorder":"#5b6b88","actorTextColor":"#172033","signalColor":"#475569","signalTextColor":"#172033","labelBoxBkgColor":"#ffffff","labelTextColor":"#172033","fontFamily":"Arial, sans-serif"},"themeCSS":"svg { background-color: #ffffff !important; }"}}%%
flowchart LR
    Failure{Thành phần lỗi} --> SQLFail[SQL lỗi: API 503 hoặc startup bị chặn]
    Failure --> NetFail[Mất mạng: giữ dữ liệu local pending]
    Failure --> AIFail[Ollama lỗi: draft và planner dùng fallback; tri thức báo lỗi rõ ràng]
    Failure --> MailFail[SMTP lỗi: log server, response không lộ email]
    Failure --> PushFail[Push lỗi tạm: release claim để retry]
    Failure --> CacheFail[Service Worker cũ: chờ form đóng rồi cập nhật]
```

## 6. Checklist trước khi demo

- Chạy toàn bộ migration đến `014_task_status.sql` trên database demo riêng; giữ nguyên dữ liệu máy đang dùng.
- Chạy lại 543 test (243 backend + 300 frontend) và production build; lưu log/phiên bản môi trường cho đúng bản bàn giao.
- Chuẩn bị tài khoản root/admin/user và hai profile trình duyệt.
- Kiểm tra offline/reconnect và xung đột trước buổi bảo vệ.
- Tải `llama3.2` và `embeddinggemma`; chạy thử cả tạo nháp, hỏi có nguồn và ba kịch bản planner trước phần demo AI.
- Gửi thử email và Web Push thật nếu hai tính năng này nằm trong phần demo.
- Không trình chiếu `.env`, JWT, mật khẩu hoặc khóa VAPID.
- Có video/screenshot dự phòng cho dịch vụ ngoài phụ thuộc mạng.

## 7. Giới hạn triển khai hiện tại

- Chưa có container/Docker hoặc pipeline CI/CD trong repository.
- Chưa có cơ chế backup/export dữ liệu tích hợp trong ứng dụng.
- Scheduler nhắc việc chạy trong tiến trình backend; triển khai nhiều instance cần thiết kế điều phối rõ ràng dù claim SQL đã chống gửi trùng.
- Đã dùng script Playwright tạm để kiểm tra UI thật, nhưng chưa có bộ browser E2E được duy trì trong source bàn giao. Lượt chạy dùng store fixture trong RAM nên không thay thế nghiệm thu CRUD/đồng bộ trên SQL demo, SMTP hay nhận push thật.
- Giao diện hỗ trợ web responsive trên điện thoại; chưa kiểm tra điện thoại vật lý và bàn phím ảo. Phạm vi phù hợp demo nội bộ nhiều tài khoản, chưa phải kiến trúc multi-tenant Internet quy mô lớn.
