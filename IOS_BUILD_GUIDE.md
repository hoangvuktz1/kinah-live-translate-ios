# Build Kinah iOS 1.0.0 từ Windows

Bản 1.0.0 (2) tích hợp micro, SQLite, Word và AI ngoại tuyến trên iOS 18 trở lên. Không cần máy Mac cá nhân, Apple Developer trả phí hay khóa ký trên GitHub.

## Chạy thủ công

1. Mở repository Public `hoangvuktz1/kinah-live-translate-ios`. Xác nhận có thư mục `ios/` và `.github/workflows/build-ios.yml` trên nhánh mặc định. Nếu nhập nguồn từ ZIP, giải nén trước và giữ đủ thư mục ẩn. Không đưa tệp của bản Android, khóa, hồ sơ ký hoặc bài giảng vào repo Public.
2. Chọn **Actions → Kinah iOS unsigned → Run workflow → main**, chọn **macos-15-intel** rồi bấm **Run workflow**. Chỉ chạy một lần rồi mở đúng lượt đó. Không chạy nếu tài khoản đang yêu cầu thanh toán hoặc nếu cần chuyển sang runner trả phí.
3. Khi job **device** xanh, tải tệp `KinahLiveTranslate-iOS-v1.0.0-unsigned.ipa` và gói `kinah-ios-build-log` từ Artifacts trong vòng 3 ngày. IPA tải trực tiếp bằng upload-artifact v7. Nếu giao diện cung cấp ZIP bao ngoài, giải nén đúng một lần để lấy tệp .ipa. Không giải nén IPA trước khi ký.
4. So khớp SHA-256 ở phần Summary hoặc tệp .sha256 bằng PowerShell trong thư mục vừa tải.

~~~powershell
Get-FileHash -Algorithm SHA256 -Path .\KinahLiveTranslate-iOS-v1.0.0-unsigned.ipa
~~~

Nếu sai, không cài. Tải lại cùng lượt. Khi khớp, xem [cài trên iPhone](WINDOWS_IPA_INSTALL_GUIDE.md).

## Chi tiết build

Workflow chỉ có workflow_dispatch, job giới hạn repository Public, runner Standard, 45 phút và quyền chỉ đọc nội dung. Mặc định dùng [macos-15-intel](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md) và Xcode 16.4 để biên dịch chéo cho iPhone ARM64 khi GitHub thiếu máy Mac ARM64. Hai lựa chọn còn lại dùng Xcode 16.4 trên [macos-15](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md) hoặc Xcode 26.3 trên [macos-26](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) khi cần đổi hàng chờ. Hai action của GitHub dùng MIT, khóa theo commit của checkout v7.0.1 và upload-artifact v7.0.2. Thư viện Sherpa-ONNX v1.12.14 ios-no-tts đi cùng ORT 1.17.1. Script tải mã llama.cpp tại commit 1579b02545274244eb159d204218d8dfab37baf0, kiểm SHA-256, dùng CMake và Xcode tạo thư viện tĩnh ARM64 có CPU và Metal. Cache v6.1.0 của GitHub theo script và runner chỉ lưu thư viện cùng header. Không tải trọng số lớn trong CI. Đối chiếu [nhãn Standard](https://docs.github.com/en/actions/reference/runners/github-hosted-runners), [chi phí Actions](https://docs.github.com/en/billing/concepts/product-billing/github-actions) và [image macOS](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md) trước khi đổi runner. Lưu ngắn hạn để hạn chế dung lượng artifact.

Dự án Xcode và scheme dùng chung được quản lý bằng Git. Chỉnh phiên bản và định danh ở ios/App.xcconfig bằng trình soạn thảo trên Windows. Khi thêm tệp vào target, cập nhật project.pbxproj. Script `bash ios/scripts/build.sh` chạy được trên máy macOS có Xcode, dùng swiftc để kiểm tra bộ đệm PCM, lưu trữ, SQLite, DOCX và đối chiếu ASR, resolve dependency và xcodebuild Release cho generic/platform=iOS với SDK iphoneos và ARCHS=arm64. Tắt ký ở lệnh build. Đóng gói Payload/KinahLiveTranslate.app, kiểm CRC, plist, quyền chạy, nền tảng Mach-O và tính SHA-256. Trên Windows ưu tiên Actions.

## Khi gặp lỗi

- Không có Run workflow thường do YAML chưa ở nhánh mặc định, thiếu quyền ghi, hoặc repository chưa bật Actions.
- Nếu GitHub từ chối ghi workflow, chủ repo cần cho phép ứng dụng GitHub truy cập đúng repo hoặc tự thêm đúng tệp workflow đã rà soát. Không dán token cá nhân vào mã.
- Nếu Xcode không còn trong image, đối chiếu danh sách ở trên và đổi DEVELOPER_DIR sang bản tương thích. Không chuyển sang runner lớn.
- Nếu kết quả đỏ, đọc lỗi đầu tiên trong build.log. Chú ý phân biệt lỗi test macOS, lỗi compile iOS, lỗi đóng gói và lỗi tải artifact. Chỉ cài IPA có CRC và SHA khớp.
