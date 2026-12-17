# Cài Kinah lên iPhone 16 Pro Max bằng Windows 10

Dùng riêng trên thiết bị của chủ tài khoản. Bản 1.0.0 (3) có chức năng phiên dịch. Khi cập nhật hãy cài đè với đúng tài khoản và thiết lập ID của bản (1). Ký bằng tài khoản miễn phí có thời hạn ngắn. Không cần App Store.

## Nếu gặp IXErrorDomain Code=13, Missing bundle ID

Bấm Cancel và chọn lại tệp **Build 3**. Trong Advanced Options, để Sideloadly tự quản lý Bundle ID nếu trước đây dùng mặc định. Khi cài đè hãy giữ cùng Apple ID và cấu hình ID đã dùng ở bản cài thành công. Không cần xóa ứng dụng cũ. Khi thử bản mới, chọn đúng tệp vừa tải thay vì Retry hoặc tự làm mới bản lỗi. Nếu lỗi vẫn còn, lưu phần log quanh Code=13, che email, mã thiết bị và thông tin đăng nhập.

## Chuẩn bị và cài lần đầu

1. Lấy IPA chưa ký đã kiểm SHA-256 theo [hướng dẫn build](IOS_BUILD_GUIDE.md). Xác nhận iPhone chạy iOS 18 trở lên. Sao lưu dữ liệu quan trọng. Dùng Windows đã cập nhật bảo mật. Windows 10 đã hết hỗ trợ phổ thông, cần cân nhắc rủi ro trước khi dùng tài khoản Apple trên máy cũ.
2. Tải [Sideloadly](https://sideloadly.io/) đúng kiến trúc Windows. Đây là phần mềm bên thứ ba cần dùng tài khoản Apple để ký. Đọc điều khoản quyền riêng tư và kiểm tra phiên bản còn hỗ trợ hệ điều hành của bạn. Nếu không muốn cung cấp thông tin cho công cụ, dừng tại đây.
3. Theo hướng dẫn trên trang chính thức, dùng bản web của iTunes và iCloud cho Windows để có trình điều khiển Apple. Nếu đang dùng bản Microsoft Store, kiểm tra dữ liệu và sao lưu trước khi làm theo hướng dẫn thay thế. Kết nối iPhone với cáp USB có truyền dữ liệu, mở khóa, chọn **Tin cậy máy tính này** và xác nhận trên iPhone. Kiểm tra iTunes nhận đúng máy.
4. Mở Sideloadly, chọn đúng iPhone, kéo thả IPA, nhập Apple Account của chính bạn vào công cụ và chọn **Start**. Chỉ xác nhận đăng nhập hoặc mã xác minh trong luồng chính thức của công cụ và Apple. Không chia sẻ qua chat, mã nguồn hoặc GitHub. Không bật ghi nhớ thông tin nếu không muốn. Không bật tính năng chèn thư viện hoặc sửa ứng dụng.
5. Giữ nguyên tài khoản và cách đặt Bundle ID khi ký lại. ID nguồn là `com.kinah.livetranslate`. Công cụ có thể thêm hậu tố để cấp hồ sơ. Mở Kinah và ghi lại ID thực tế sau ký để so sánh trong lần cập nhật sau.
6. Nếu iOS yêu cầu, vào **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị**, xác nhận đúng hồ sơ nhà phát triển của bạn và tin cậy. Nếu được yêu cầu bật **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển**, đọc cảnh báo bảo mật, khởi động lại và xác nhận. Thực hiện xác minh hồ sơ lần đầu khi có Internet. Xem [hướng dẫn Apple](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).

## Thử phiên dịch trên iPhone 16 Pro Max

1. Vào **Cài đặt → Kiểm tra lưu trữ**, xác nhận phiên bản 1.0.0 (3) và mã sau ký. Kiểm tra giao diện tiếng Việt và phồn thể.
2. Qua Wi-Fi vào **Mô hình**, tải gói Eco 267,4 MB. Sau khi xác minh, bật chế độ máy bay và tắt Wi-Fi. Không cần cài cả bốn mô hình ngay.
3. Sau khi xin phép người nói, bấm **Bắt đầu** và cấp quyền micro. Thử một câu trước khi khóa màn hình, một câu trong lúc khóa và một câu sau khi mở lại. Bật Debug trong Cài đặt để kiểm tra bộ đếm mẫu và kết quả từng tầng.
4. Thử tạm dừng và tiếp tục. Bấm **Dừng và lưu Word**. Xác nhận micro tắt và mở tệp bằng Word hoặc Pages từ **Bài giảng**. Kiểm tra các câu trong thời gian khóa, thứ tự, dấu tiếng Việt và chữ phồn thể. Thử Dừng khi tạm dừng và thử không có lời nói.
5. Khi Eco chạy được, tải thêm Multi-ZH, SenseVoice và Hy-MT3. Tổng trọng số tải khoảng 1,93 GB chưa kể vùng tạm. Dùng Accuracy ở CPU trước. Chỉ bật thử Metal khi có thể theo dõi nhiệt, độ trễ và độ ổn định. Khi khóa, Hy tạm hoãn. Dịch nhanh dùng CPU.
6. Thử ngắt cuộc gọi hoặc tháo micro ngoài. Kiểm tra ứng dụng tạm dừng và ghi cảnh báo. Thử khôi phục phiên bị đóng bằng bài thử không quan trọng đã có ít nhất một đoạn chốt. Không có audio để khôi phục phần chưa ghi.
7. Nếu gặp lỗi, ghi lại phiên bản iOS, chế độ, gói đã tải, thời điểm thao tác và lỗi. Che thông tin cá nhân, Apple ID và nội dung riêng tư.

## Ký lại và lỗi thường gặp

Hồ sơ miễn phí của [Apple Personal Team](https://developer.apple.com/support/compare-memberships/) hết hạn sau 7 ngày. Nên ký lại trước khi hết hạn, ví dụ ngày thứ 5 hoặc 6. Có thể cài đè qua USB với cùng tài khoản, cùng ID sau ký, giữ bản cũ trên iPhone. Khi đã có bài giảng, sao lưu Word ra nơi khác trước khi cài. Xóa ứng dụng có thể xóa toàn bộ dữ liệu.

Nếu phiên bản Sideloadly hỗ trợ tự làm mới, bật đồng bộ iPhone qua Wi-Fi trong iTunes lúc đang cắm USB, áp dụng thay đổi, bật tự làm mới trong Sideloadly và cho phép thành phần nền chạy trên PC nếu chấp nhận. Cần PC thức, hai thiết bị cùng mạng tin cậy, tài khoản và kết nối đến Apple còn dùng được. Kiểm tra lần làm mới thực tế. Nếu không muốn công cụ lưu phiên, ưu tiên ký thủ công.

- Máy tính không thấy iPhone, kiểm tra cáp, driver, trạng thái mở khóa, Trust và iTunes.
- Ứng dụng không mở hoặc báo không xác minh, kiểm tra kết nối, hạn hồ sơ, quyền tin cậy và Developer Mode. Đừng gỡ ứng dụng chỉ để thử lại.
- Khi chạm hạn mức ứng dụng hoặc App ID của Apple, chờ hạn mức được giải phóng. Không mua chứng chỉ lạ hoặc vô hiệu hóa bảo mật thiết bị.
