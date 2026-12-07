import AppKit
import ServiceManagement
import SwiftUI
import UsageCore

struct PreferencesView: View {
    @ObservedObject var store: UsageStore
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                TallyBrand(size: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Codex Tally").font(.system(size: 20, weight: .semibold))
                    Text(store.text("你的 Codex 用量，隨手可見。", "Your Codex usage, a glance away."))
                        .font(.system(size: 12)).foregroundStyle(TallyStyle.secondaryText)
                }
                Spacer()
                Text("v0.2.0").font(.system(size: 11, design: .monospaced)).foregroundStyle(TallyStyle.secondaryText)
            }.padding(24)
            Form {
                Section {
                    Picker(store.text("語言", "Language"), selection: $store.language) {
                        ForEach(AppLanguage.allCases, id: \.self) { language in Text(language.name).tag(language) }
                    }
                    Toggle(store.text("登入時啟動", "Launch at login"), isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: { enabled in setLaunchAtLogin(enabled) }))
                    if loginStatus == .requiresApproval {
                        Button(store.text("在系統設定允許登入項目", "Allow login item in System Settings")) { SMAppService.openSystemSettingsLoginItems() }
                    }
                    if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
                } header: { Text(store.text("一般", "General")) }

                Section {
                    StatusCustomizationView(store: store).padding(.vertical, 4)
                } header: { Text(store.text("自訂選單列", "Customize menu bar")) }

                Section {
                    ForEach(store.sourcePaths, id: \.self) { path in
                        HStack(spacing: 8) {
                            TallyGlyph(name: "folder").foregroundStyle(TallyStyle.secondaryText)
                            Text(path).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle).help(path)
                            Spacer(minLength: 0)
                        }
                    }
                    HStack {
                        Button(store.text("選擇資料夾…", "Choose folder…")) { chooseFolder() }
                        Button(store.text("重設", "Reset")) { store.applySources(LogIndex.defaultSources) }
                        Spacer()
                        Text("\(store.fileCount) " + store.text("個紀錄檔", "log files")).font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                    }
                    Text(store.text("自動讀取 sessions 與 archived_sessions。檔案更新時才喚醒。", "Reads sessions and archived_sessions. Wakes when logs change."))
                        .font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                } header: { Text(store.text("Codex 資料來源", "Codex source")) }

                Section {
                    Text(store.text("金額是公開 API 費率的等值估算，並非 ChatGPT 訂閱帳單或剩餘額度。未提供費率的模型會另外標示。", "Costs are API-equivalent estimates, not ChatGPT subscription charges or remaining quota. Models without known rates are marked separately."))
                        .font(.system(size: 12)).foregroundStyle(TallyStyle.secondaryText).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text(store.text("費率快照", "Pricing snapshot") + " · " + store.pricing.updatedAt).font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                        Spacer()
                        if let url = URL(string: store.pricing.source), url.scheme == "https" {
                            Link(store.text("費率來源 ↗", "Pricing source ↗"), destination: url).font(.system(size: 11))
                        }
                    }
                    Button(store.text("重新建立本機索引", "Rebuild local index")) { store.refresh(rebuild: true) }
                        .disabled(store.isRefreshing)
                } header: { Text(store.text("估算與索引", "Estimates & index")) }
            }.formStyle(.grouped)
            HStack(spacing: 6) {
                TallyGlyph(name: "privacy", size: 12)
                Text(store.text("不讀取登入憑證、不上傳對話、沒有遙測。", "No credentials, conversation uploads, or telemetry."))
            }.font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText).frame(maxWidth: .infinity).padding(16)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(TallyStyle.accent)
        .environment(\.locale, store.language.locale)
        .frame(idealWidth: 500, idealHeight: 700)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.prompt = store.text("使用此資料夾", "Use folder")
        panel.message = store.text("選擇 .codex 資料夾，或包含 Codex JSONL 的目錄。", "Choose a .codex folder or a directory containing Codex JSONL logs.")
        if panel.runModal() == .OK { store.applySources(panel.urls.map(\.path)) }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginStatus = SMAppService.mainApp.status
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            loginStatus = SMAppService.mainApp.status
        }
    }
}
