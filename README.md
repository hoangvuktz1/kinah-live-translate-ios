# Kinah Live Translate · iOS

**Nghe tức thì – Hiểu trọn vẹn.**

Bản thử 1.0.0 (3) cho iPhone chạy iOS 18 trở lên. SwiftUI, giao diện tiếng Việt và phồn thể. Tải mô hình một lần, nghe Quan thoại, hiển thị chữ phồn thể Đài Loan và tiếng Việt ngay trên thiết bị.

1. [Build IPA bằng GitHub Actions](IOS_BUILD_GUIDE.md) hoặc lấy IPA từ lượt build đã xác minh. [Ký bằng Windows](WINDOWS_IPA_INSTALL_GUIDE.md) với cùng Apple ID và ID sau ký như bản thử đầu.
2. Vào **Mô hình** và tải **Zipformer 14M + MarianMT INT8** trước. Giữ ứng dụng mở cho tới khi hiện **Đã xác minh**. Nếu mạng đứt, bấm tải tiếp. Thử Eco trước. Để thử Accuracy, tải thêm ba gói và đổi chế độ ở Cài đặt.
3. Trong **Từ điển**, nhập môn trước, sau đó nhập tên giảng viên và mỗi thuật ngữ trên một dòng theo dạng `資料庫=cơ sở dữ liệu`. Áp dụng ở phiên kế tiếp. Chỉ bắt đầu khi được phép dùng micro.
4. Bật chế độ máy bay, bấm **Bắt đầu** và chờ trạng thái đang nghe. Khóa máy khi đã thu. Thử nói trước, trong và sau khi khóa. Bấm **Dừng và lưu Word** để dừng thu, lưu bản hiện có và cập nhật lại sau các lượt xử lý cuối. Khi không có lời, ứng dụng không xuất Word rỗng.
5. Mở **Bài giảng** hoặc **Tệp → Trên iPhone → Kinah Live Translate → Lectures**. Sau khi bị kết thúc đột ngột, mở lại và chọn phục hồi từ các đoạn đã ghi. Vuốt để xóa bài và bản Word trong máy. Hãy sao lưu trước khi gỡ ứng dụng.

| Chế độ | Thành phần |
|---|---|
| Eco, mặc định thử | Zipformer zh 14M + MarianMT, gói cơ sở 267.408.000 byte |
| Fast | Thêm Multi-ZH INT8, 72.734.036 byte |
| SenseVoice | Thêm SenseVoice Small INT8, 239.549.735 byte. Đối chiếu với bản nhanh trước khi thay thế |
| Balanced | Thêm Hy-MT3 1.8B Q4_K_M, 1.348.432.160 byte. Chọn lọc đoạn cần hiệu chỉnh |
| Accuracy | Bốn mô hình khi đủ tài nguyên. Có thể bật thử Metal cho Hy ở tiền cảnh |

Silero VAD, bảng từ OpenCC và tokenizer Marian đi kèm. Trọng số lớn tải theo manifest trong ios/KinahLiveTranslate/KinahData. Bản chuyển ONNX Marian của cộng đồng chưa nêu giấy phép riêng. Xem thông báo giấy phép trong KinahData/licenses trước khi phân phối.

Bản thử có thể nghe hoặc dịch sai. Cờ cảnh báo chỉ dựa vào quy tắc. Khi máy nóng, thiếu bộ nhớ, bật nguồn điện thấp hoặc hàng đợi quá tải, hệ thống ưu tiên thu và dịch nhanh. iOS có thể gián đoạn micro hoặc dừng tiến trình. Chưa có số đo pin, nhiệt, độ chính xác hay độ bền nhiều giờ trên iPhone. Xem [quyền riêng tư](IOS_PRIVACY_POLICY.md).
