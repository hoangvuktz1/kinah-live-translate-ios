import SwiftUI
import AVFoundation
import QuickLook

struct Studio: View {
    @Environment(\.scenePhase) private var scene
    @StateObject private var recorder = Recorder()
    @StateObject private var models = Models()
    @AppStorage("traditionalChinese") private var zh = false
    @AppStorage("profile") private var profile = Profile.eco
    @AppStorage("useMetal") private var metal = false
    @AppStorage("debug") private var debug = false
    @AppStorage("subject") private var subject = ""
    @AppStorage("teacher") private var teacher = ""
    @AppStorage("terms") private var terms = ""
    @AppStorage("courseGlossaries") private var courses = Data()
    @State private var tab = 0
    @State private var consent = false
    @State private var clear: Pack?
    @State private var remove: Lecture?
    @State private var preview: URL?
    @State private var autoScroll = true
    @State private var query = ""
    private let brand = Color(red:37/255, green:99/255, blue:235/255)

    private func t(_ vi: String,_ tw: String) -> String { zh ? tw : vi }
    private var canStart: Bool {
        let p = models.available
        return !models.checking && models.working == nil && p.contains(.models) &&
            (profile == .eco || p.contains(.zhong)) && (!profile.second || p.contains(.sense)) &&
            (!profile.advanced || p.contains(.hy))
    }
    var body: some View {
        TabView(selection:$tab) {
            live.tabItem { Label(t("Phiên dịch","即時翻譯"),systemImage:"waveform") }.tag(0)
            library.tabItem { Label(t("Bài giảng","課程"),systemImage:"books.vertical") }.tag(1)
            dictionary.tabItem { Label(t("Từ điển","詞彙"),systemImage:"character.book.closed") }.tag(2)
            manager.tabItem { Label(t("Mô hình","模型"),systemImage:"square.and.arrow.down") }.tag(3)
            settings.tabItem { Label(t("Cài đặt","設定"),systemImage:"gearshape") }.tag(4)
        }
        .tint(brand)
        .quickLookPreview($preview)
        .onChange(of:scene) { _,phase in recorder.scene(phase == .active) }
        .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)) { recorder.interrupted($0) }
        .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.routeChangeNotification)) { recorder.interrupted($0) }
        .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.mediaServicesWereResetNotification)) { recorder.interrupted($0) }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in recorder.pressure() }
        .alert(t("Xin phép giảng viên","請先徵得授課者同意"), isPresented:$consent) {
            Button(t("Hủy","取消"),role:.cancel) {}
            Button(t("Đã được phép","已獲同意")) { begin() }
        } message: {
            Text(t("Kinah dùng micro cả khi khóa màn hình, lưu văn bản và Word trên máy. Không lưu tệp âm thanh. Bấm Dừng để tắt micro.",
                   "鎖定螢幕後仍使用麥克風，在本機儲存文字與 Word，不儲存錄音檔。按停止可關閉麥克風。"))
        }
        .alert(t("Kinah cần bạn kiểm tra","請確認"),isPresented:Binding(get:{ !recorder.error.isEmpty },set:{ if !$0 { recorder.error = "" }})) {
            Button("OK") { recorder.error = "" }
        } message: { Text(recorder.error) }
    }
    private func begin() {
        let glossary = Glossary(terms,teacher:teacher,subject:subject)
        recorder.start(RuntimeOptions(base:modelRoot.path,assets:resources.path,profile:profile,metal:metal,glossary:glossary),
                       subject:subject,traditional:zh)
    }
    private var status: String {
        switch recorder.state {
        case .ready: return t("Micro tắt","麥克風已關")
        case .loading: return t("Đang nạp mô hình","載入模型中")
        case .listening: return t("Đang nghe","聆聽中")
        case .draining: return t("Đang lưu","儲存中")
        case .paused: return t("Tạm dừng","已暫停")
        }
    }
    private var live: some View {
        NavigationStack {
            VStack(spacing:0) {
                VStack(alignment:.leading,spacing:9) {
                    HStack {
                        Label(status,systemImage:recorder.state == .listening ? "mic.fill":"mic.slash")
                            .foregroundStyle(recorder.state == .listening ? Color.green : Color.secondary)
                        Spacer()
                        Text(clockText(recorder.samples)).font(.title3.monospacedDigit().bold())
                    }
                    ProgressView(value:Double(min(1,recorder.peak*3))).tint(.cyan)
                    HStack {
                        Text(recorder.busy ? recorder.backend : profile.rawValue)
                        Spacer()
                        Text(t("Trên thiết bị","裝置端") + "  ·  繁中 → VI")
                    }.font(.caption).foregroundStyle(.secondary)
                    if recorder.limited && recorder.busy {
                        Text(t("Đang giảm tải hiệu chỉnh","暫緩進階校正")).font(.footnote).foregroundStyle(.orange)
                    }
                    if debug && recorder.busy {
                        Text("\(recorder.recordingRoute) · \(recorder.samples) PCM · \(recorder.depth) ms").font(.caption.monospacedDigit())
                    }
                }.padding()
                Divider()
                if recorder.rows.isEmpty {
                    ScrollView {
                        VStack(spacing:16) {
                            Image(systemName:"waveform.circle.fill").font(.system(size:76)).foregroundStyle(brand)
                            Text(recorder.busy ? status : t("Nghe tức thì – Hiểu trọn vẹn","即時聆聽，完整理解")).font(.title3.bold())
                            if models.checking { ProgressView(t("Kiểm tra SHA-256","檢查 SHA-256")) }
                            else if !canStart {
                                Button(t("Tải mô hình cho ","下載模型 ")+profile.rawValue) { tab = 3 }
                                    .buttonStyle(.borderedProminent)
                            } else if !recorder.busy {
                                Text(t("Phiên dịch ngoại tuyến. Khi dừng, bản Word sẽ xuất hiện trong Bài giảng.",
                                       "離線翻譯。停止後可在課程中開啟 Word。")).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth:.infinity).multilineTextAlignment(.center).padding(.horizontal,32).padding(.top,42)
                    }
                } else { transcript }
                VStack(spacing:8) {
                    if !recorder.message.isEmpty { Text(recorder.message).font(.footnote).multilineTextAlignment(.center) }
                    if let url = recorder.saved, !recorder.busy { documentActions(url) }
                    controls
                }.padding().background(.thinMaterial)
            }
            .navigationTitle("Kinah Live Translate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) {
                    Button { autoScroll.toggle() } label: {
                        Image(systemName:autoScroll ? "arrow.down.to.line.circle.fill":"lock.circle")
                    }.accessibilityLabel(t("Cuộn tự động","自動捲動"))
                }
            }
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:16) {
                    ForEach(recorder.rows) { row in
                        VStack(alignment:.leading,spacing:7) {
                            HStack {
                                Text(clockText(row.start)).monospacedDigit()
                                Spacer()
                                Text(captionStatus(row)).foregroundStyle(row.review ? Color.orange : Color.secondary)
                            }.font(.caption).foregroundStyle(.secondary)
                            Text(row.chinese).font(.title3).foregroundStyle(Color.primary)
                            if !row.vietnamese.isEmpty {
                                Text(row.vietnamese).font(.body.weight(.medium)).foregroundStyle(Color.blue)
                            }
                            if debug {
                                Text("Zip · \(row.raw)\nSense · \(row.sense)\nMarian · \(row.fast)\nHy · \(row.hy)\n#\(row.id) r\(row.revision) · \(row.reason)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.textSelection(.enabled).id(row.id)
                        Divider()
                    }
                    Color.clear.frame(height:2).id("tail")
                }.padding()
            }
            .simultaneousGesture(DragGesture(minimumDistance:25).onChanged { _ in autoScroll = false })
            .onChange(of:recorder.rows.last) { _,_ in if autoScroll { proxy.scrollTo("tail",anchor:.bottom) } }
            .onChange(of:autoScroll) { _,on in if on { proxy.scrollTo("tail",anchor:.bottom) } }
        }
    }

    private func captionStatus(_ c: Caption) -> String {
        if c.stage == 0 { return t("Sơ bộ","初稿") }
        if c.raw.isEmpty { return t("Không nghe rõ","聽不清楚") }
        if c.stage == 1 { return t("Đang dịch","翻譯中") }
        if c.review { return t("Chưa chắc chắn","待確認") }
        if c.pending { return t("Chưa hiệu chỉnh","尚未校正") }
        return c.stage >= 3 ? t("Đã đối chiếu","已比對") : "MarianMT"
    }

    @ViewBuilder private var controls: some View {
        switch recorder.state {
        case .ready:
            Button { consent = true } label: {
                Label(t("Bắt đầu","開始"), systemImage:"mic.fill").frame(maxWidth:.infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!canStart)
        case .loading, .draining:
            ProgressView(status).frame(maxWidth:.infinity)
        case .listening, .paused:
            ViewThatFits(in:.horizontal) {
                HStack { transport }
                VStack { transport }
            }.controlSize(.large)
        }
    }

    @ViewBuilder private var transport: some View {
        if recorder.state == .listening {
            Button(t("Tạm dừng","暫停")) { recorder.stop(pause:true) }.buttonStyle(.bordered)
        } else {
            Button(t("Tiếp tục","繼續")) { begin() }.buttonStyle(.bordered)
        }
        Button { recorder.stop() } label: {
            Label(t("Dừng và lưu Word","停止並儲存 Word"),systemImage:"stop.fill")
        }.buttonStyle(.borderedProminent).tint(.red)
    }

    private func documentActions(_ url: URL) -> some View {
        HStack {
            Button { preview = url } label: { Label(t("Mở Word","開啟 Word"),systemImage:"doc.text") }
            Spacer()
            ShareLink(item:url) { Label(t("Chia sẻ","分享"),systemImage:"square.and.arrow.up") }
        }.buttonStyle(.borderless)
    }

    private var library: some View {
        NavigationStack {
            List {
                if recorder.books.isEmpty {
                    Text(t("Bài giảng đã lưu và phiên cần phục hồi sẽ hiện tại đây.", "已儲存和需要復原的課程將顯示於此。"))
                }
                ForEach(recorder.books.filter { query.isEmpty || ($0.item.subject+$0.item.file).localizedCaseInsensitiveContains(query) }) { book in
                    VStack(alignment:.leading,spacing:10) {
                        Text(book.item.subject.isEmpty ? t("Bài giảng","課程") : book.item.subject).font(.headline)
                        Text(book.item.began.formatted(date:.numeric,time:.shortened)+" · "+book.item.duration).font(.caption)
                        if let url = book.url {
                            Text(url.lastPathComponent).font(.caption2).foregroundStyle(.secondary)
                            documentActions(url)
                        }
                        if book.url == nil || !book.item.exported {
                            Button(t("Phục hồi và lưu Word","復原並儲存 Word")) { recorder.recover(book.item) }
                                .buttonStyle(.bordered).disabled(recorder.busy)
                        }
                    }.padding(.vertical,6)
                    .swipeActions {
                        if !recorder.busy {
                            Button(role:.destructive) { remove = book.item } label: { Label(t("Xóa","刪除"),systemImage:"trash") }
                        }
                    }
                }
            }
            .navigationTitle(t("Bài giảng","課程"))
            .searchable(text:$query,prompt:t("Tên môn hoặc tệp","課程或檔案名稱"))
            .onAppear { recorder.refresh() }
            .confirmationDialog(t("Xóa cả bản Word và nội dung đã lưu?","刪除課程及 Word 檔？"),isPresented:Binding(get:{remove != nil},set:{if !$0 { remove = nil }}),presenting:remove) { item in
                Button(t("Xóa","刪除"),role:.destructive) { recorder.delete(item) }
            }
        }
    }

    private var courseData: [String:[String]] {
        (try? JSONDecoder().decode([String:[String]].self,from:courses)) ?? [:]
    }
    private func switchCourse(_ value: String) {
        guard value != subject else { return }
        var saved = courseData
        if !terms.isEmpty || !teacher.isEmpty { saved[subject] = [teacher,terms] }
        else { saved.removeValue(forKey:subject) }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        courses = data
        subject = value
        let next = saved[value] ?? []
        teacher = next.first ?? ""
        terms = next.count > 1 ? next[1] : ""
    }

    private var dictionary: some View {
        NavigationStack {
            Form {
                Section(t("Bài giảng tiếp theo","下堂課")) {
                    TextField(t("Tên môn","課程名稱"),text:Binding(get:{subject},set:switchCourse))
                    let saved = courseData.keys.filter { !$0.isEmpty && $0 != subject }.sorted()
                    if !saved.isEmpty {
                        Menu(t("Chọn môn đã lưu","選取已存課程")) {
                            ForEach(saved,id:\.self) { name in Button(name) { switchCourse(name) } }
                        }
                    }
                    TextField(t("Giảng viên","教師"),text:$teacher)
                }
                Section(t("Thuật ngữ bổ sung","新增術語")) {
                    Text(t("Mỗi dòng một cặp. Ví dụ 資料庫=cơ sở dữ liệu. Tối đa 64 cặp.","每行一組，例如 資料庫=cơ sở dữ liệu，最多 64 組。")).font(.footnote)
                    TextEditor(text:$terms).frame(minHeight:116).autocorrectionDisabled()
                }
                Section(t("Từ điển hiện dùng","目前詞彙")) {
                    let words = Glossary(terms,teacher:teacher).terms
                    ForEach(words.keys.sorted(),id:\.self) { key in LabeledContent(key,value:words[key] ?? "") }
                }
            }.disabled(recorder.busy).scrollDismissesKeyboard(.interactively)
                .navigationTitle(t("Từ điển","詞彙"))
        }
    }

    private var manager: some View {
        NavigationStack {
            List {
                Section {
                    if models.checking { ProgressView(t("Kiểm tra mô hình","驗證中")) }
                    if let available = try? URL.documentsDirectory.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity {
                        LabeledContent(t("Dung lượng trống","可用空間"),value:size(Int64(available)))
                    }
                    if !models.error.isEmpty { Text(models.error).foregroundStyle(.red) }
                    Text(t("Tải gói Eco trước. Giữ Kinah mở khi tải. Có thể tạm dừng và tải tiếp.",
                           "請先下載 Eco。下載時保持開啟，可暫停及續傳。"))
                    Button(t("Xác minh lại SHA-256","重新驗證 SHA-256")) { models.verify() }
                        .disabled(models.checking || models.working != nil)
                }
                ForEach(Pack.allCases) { pack in
                    Section {
                        Text(pack.title).font(.headline)
                        Text(size(pack.size)+" · "+pack.license).font(.caption)
                        if pack == .models {
                            Text(t("Bản chuyển ONNX cộng đồng chưa nêu giấy phép riêng.", "社群轉換的 ONNX 尚未標明獨立授權。")).font(.caption2)
                        }
                        if models.working == pack {
                            ProgressView(value:Double(models.bytes),total:Double(max(1,pack.size)))
                            Text(size(models.bytes)+" / "+size(pack.size)).font(.caption.monospacedDigit())
                            Button(t("Tạm dừng tải","暫停下載")) { models.pause() }
                        } else if !models.checking {
                            if models.available.contains(pack) {
                                Label(t("Đã xác minh","已驗證"),systemImage:"checkmark.circle").foregroundStyle(.green)
                            } else {
                                Button(t("Tải hoặc tiếp tục","下載或繼續")) { models.install(pack) }.disabled(models.working != nil)
                            }
                            if FileManager.default.fileExists(atPath:pack.folder.path) {
                                Button(t("Xóa gói","刪除模型"),role:.destructive) { clear = pack }.disabled(models.working != nil)
                            }
                        }
                        DisclosureGroup(t("Nguồn và SHA-256","來源與 SHA-256")) {
                            ForEach(pack.files) { file in
                                VStack(alignment:.leading,spacing:6) {
                                    Text(file.remote.absoluteString)
                                    Text(file.digest).monospaced()
                                }.font(.caption2).textSelection(.enabled)
                            }
                        }
                    }
                }
                Section("Silero VAD · OpenCC Taiwan") {
                    Text(t("Đã tích hợp trong ứng dụng","已內建")).foregroundStyle(.secondary)
                }
            }.disabled(recorder.busy)
                .navigationTitle(t("Mô hình","模型"))
                .confirmationDialog(t("Xóa gói đã tải?","刪除已下載的模型？"), isPresented:Binding(get:{clear != nil},set:{if !$0 { clear = nil }}),presenting:clear) { item in
                    Button(t("Xóa","刪除"),role:.destructive) { models.remove(item) }
                }
        }
    }

    private func size(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount:count,countStyle:.file)
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Picker(t("Ngôn ngữ","語言"),selection:$zh) {
                    Text("Tiếng Việt").tag(false)
                    Text("繁體中文").tag(true)
                }
                Section("AI") {
                    Picker(t("Chế độ","模式"),selection:$profile) {
                        ForEach(Profile.allCases,id:\.self) { p in Text(p.rawValue).tag(p) }
                    }
                    Text(t("Eco dùng gói cơ sở. Fast thêm Multi-ZH. SenseVoice nhận diện lại từ âm thanh. Balanced sửa chọn lọc. Accuracy thử cả bốn mô hình.",
                           "Eco 使用基本模型，Fast 加入 Multi-ZH，SenseVoice 重新辨識音訊，Balanced 選擇性校正，Accuracy 嘗試全部四個模型。")).font(.footnote)
                    if profile.advanced {
                        Toggle("Hy-MT3 · Metal "+t("(thử nghiệm)","（實驗）"),isOn:$metal)
                        Text(t("Hy-MT3 chỉ chạy khi mở ứng dụng và đủ tài nguyên. Khi khóa màn hình, ưu tiên bản dịch nhanh trên CPU.", "Hy-MT3 僅在前景且資源足夠時執行，鎖定時優先使用 CPU 快速翻譯。")).font(.footnote)
                    }
                }.disabled(recorder.busy)
                Toggle("Debug",isOn:$debug)
                NavigationLink(t("Kiểm tra lưu trữ","測試本機儲存")) { InstallationView() }
                Text(t("Cần được giảng viên cho phép. Không lưu âm thanh. Word nằm trong Tệp → Trên iPhone → Kinah Live Translate → Lectures.",
                       "請先徵得同意。無錄音檔。Word 位於「檔案」→「我的 iPhone」→ Kinah Live Translate → Lectures。")).font(.footnote)
            }.navigationTitle(t("Cài đặt","設定"))
        }
    }
}
