import SwiftUI
import UIKit

@main
struct KinahApp: App {
    var body: some Scene {
        WindowGroup { InstallationView() }
    }
}

private struct InstallationView: View {
    @AppStorage("traditionalChinese") private var traditional = false
    @State private var receipt: Date?
    @State private var running = true
    @State private var failed = false
    @State private var testedNow = false
    private let storage = StorageCheck(directory: URL.applicationSupportDirectory)

    private func label(_ vi: String, _ zh: String) -> String {
        traditional ? zh : vi
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Picker(label("Ngôn ngữ", "語言"), selection: $traditional) {
                        Text("Tiếng Việt").tag(false)
                        Text("繁體中文").tag(true)
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 10) {
                        Label("Kinah Live Translate", systemImage: "waveform")
                            .font(.title2.bold())
                        Text(label("Nghe tức thì – Hiểu trọn vẹn", "即時聆聽，完整理解"))
                            .font(.subheadline)
                        Divider().overlay(.white.opacity(0.5))
                        Text(label("Kiểm tra cài đặt", "安裝檢查"))
                            .font(.largeTitle.bold())
                        Text(label("Bản thử này chỉ kiểm tra cài đặt và lưu dữ liệu trên máy. Chưa có micro, phiên dịch hoặc xuất Word.",
                                   "此版本僅測試安裝與本機儲存，尚未提供麥克風、翻譯或 Word 匯出功能。"))
                            .font(.callout)
                    }
                    .foregroundStyle(.white)
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(
                        colors: [Color(red: 0.14, green: 0.38, blue: 0.91), .indigo],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ), in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                    VStack(alignment: .leading, spacing: 14) {
                        row(label("Phiên bản", "版本"), version)
                        Divider()
                        row(label("Hệ điều hành", "作業系統"), "iOS " + UIDevice.current.systemVersion)
                        Divider()
                        row(label("Mã ứng dụng sau ký", "簽署後的套件識別碼"), Bundle.main.bundleIdentifier ?? "—")
                    }
                    .padding(18)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                    VStack(alignment: .leading, spacing: 12) {
                        Text(label("Lưu trữ trên iPhone", "iPhone 本機儲存")).font(.headline)
                        if failed {
                            Label(label("Không đọc hoặc ghi được. Hãy mở khóa, kiểm tra dung lượng và thử lại.",
                                        "無法讀寫。請解鎖、確認儲存空間後再試。"), systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                        } else if let receipt {
                            Label(testedNow ? label("Đã ghi và đọc lại thành công", "寫入及讀取成功")
                                            : label("Đã đọc lại lần kiểm tra trước", "已讀取上次檢查紀錄"),
                                  systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(receipt.formatted(date: .numeric, time: .standard))
                                .monospacedDigit()
                        } else if !running {
                            Text(label("Thử lưu thời điểm kiểm tra và hai dòng chữ Việt, Trung phồn thể. Có thể thử ở chế độ máy bay.",
                                       "儲存檢查時間及越南語、繁體中文測試文字。可使用飛航模式測試。"))
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            running = true
                            Task { await check(write: true) }
                        } label: {
                            Label(label("Kiểm tra đọc và ghi", "測試讀寫"), systemImage: "internaldrive")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(running)
                    }
                }
                .frame(maxWidth: 600)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .toolbar(.hidden, for: .navigationBar)
        }
        .task { await check(write: false) }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let release = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(release) (\(build))"
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.body.weight(.medium)).textSelection(.enabled)
        }
    }

    @MainActor
    private func check(write: Bool) async {
        defer { running = false }
        do {
            if write {
                receipt = try await storage.run()
            } else {
                receipt = try await storage.previousCheck()
            }
            testedNow = write
            failed = false
        } catch {
            failed = true
        }
    }
}
