import SwiftUI
import UIKit

public struct AntigravityHubSheet: View {
    @ObservedObject var antigravity: AntigravityService
    @ObservedObject var aiService: AIAgentService
    @ObservedObject var workspace: WorkspaceManager
    @ObservedObject var preferences: EditorPreferences
    var onRunAgentPrompt: ((String) -> Void)?
    var onOpenFileURL: ((URL) -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: Int = 0
    @State private var geminiAPIKeyInput: String = ""
    @State private var geminiAccountLabel: String = ""
    @State private var customEndpointInput: String = ""
    @State private var customKeyInput: String = ""
    @State private var customFormatSelection: AIAPIFormat = .openAICompatible
    @State private var showOAuthGuide: Bool = false
    @State private var isSyncingProvider: Bool = false
    @State private var copiedWalkthrough: Bool = false

    public init(
        antigravity: AntigravityService = .shared,
        aiService: AIAgentService,
        workspace: WorkspaceManager,
        preferences: EditorPreferences,
        initialTab: Int = 0,
        onRunAgentPrompt: ((String) -> Void)? = nil,
        onOpenFileURL: ((URL) -> Void)? = nil
    ) {
        self.antigravity = antigravity
        self.aiService = aiService
        self.workspace = workspace
        self.preferences = preferences
        self._selectedTab = State(initialValue: initialTab)
        self.onRunAgentPrompt = onRunAgentPrompt
        self.onOpenFileURL = onOpenFileURL
    }

    public var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    Text(preferences.tr("Tài khoản Google", "Google Account")).tag(0)
                    Text(preferences.tr("Chế độ Agent", "Agent Mode")).tag(1)
                    Text(preferences.tr("Artifacts", "Artifacts")).tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if selectedTab == 0 {
                    accountAndConnectionTab
                } else if selectedTab == 1 {
                    agentModeAndSkillsTab
                } else {
                    artifactsTab
                }
            }
            .navigationTitle("Google Antigravity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(preferences.tr("Xong", "Done")) {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            customEndpointInput = antigravity.customEndpointURL
            customFormatSelection = antigravity.customEndpointFormat
        }
    }

    // MARK: - Tab 1: Google Account & Connection

    private var accountAndConnectionTab: some View {
        Form {
            Section {
                if let acct = antigravity.account {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(
                                    colors: [Color(hex: "#4285F4"), Color(hex: "#34A853"), Color(hex: "#FBBC05")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ))
                                .frame(width: 44, height: 44)
                            Text(acct.initials)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(acct.name)
                                .font(.headline)
                            Text(acct.email)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.green)
                                Text(acct.authMethod.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.green)
                            }
                        }

                        Spacer()
                    }
                    .padding(.vertical, 4)

                    Button {
                        Task {
                            isSyncingProvider = true
                            _ = await antigravity.syncToAIAgent(aiService, activate: true)
                            isSyncingProvider = false
                        }
                    } label: {
                        HStack {
                            Label(
                                preferences.tr("Kích hoạt & Đồng bộ Model Antigravity", "Activate & Sync Antigravity Models"),
                                systemImage: "sparkles"
                            )
                            Spacer()
                            if isSyncingProvider {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSyncingProvider)

                    Button(role: .destructive) {
                        antigravity.signOut()
                    } label: {
                        Label(preferences.tr("Đăng xuất tài khoản", "Sign Out"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 28))
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preferences.tr("Chưa kết nối Antigravity", "Antigravity Not Connected"))
                                .font(.subheadline.weight(.semibold))
                            Text(preferences.tr(
                                "Đăng nhập tài khoản Google (OAuth 2.0 PKCE), dùng Gemini API Key hoặc kết nối Proxy Antigravity của bạn.",
                                "Sign in with Google Account (OAuth 2.0 PKCE), use a Gemini API Key, or connect your Antigravity Proxy."
                            ))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if !antigravity.statusMessage.isEmpty {
                    Text(antigravity.statusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let err = antigravity.errorMessage, !err.isEmpty {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            } header: {
                Text(preferences.tr("Trạng thái Antigravity", "Antigravity Status"))
            }

            // Google OAuth 2.0 PKCE Section
            Section {
                TextField(
                    preferences.tr("Google OAuth Client ID (iOS App)", "Google OAuth Client ID (iOS App)"),
                    text: $antigravity.googleOAuthClientID
                )
                .font(.system(size: 13, design: .monospaced))
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)

                Button {
                    antigravity.signInWithGoogle()
                } label: {
                    HStack {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .foregroundColor(Color(hex: "#4285F4"))
                        Text(preferences.tr("Đăng nhập bằng tài khoản Google", "Sign in with Google Account"))
                            .font(.body.weight(.semibold))
                        Spacer()
                        if antigravity.isAuthenticating {
                            ProgressView()
                        }
                    }
                }
                .disabled(antigravity.isAuthenticating)

                DisclosureGroup(
                    preferences.tr("Hướng dẫn lấy Google OAuth Client ID", "How to get a Google OAuth Client ID"),
                    isExpanded: $showOAuthGuide
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(preferences.tr(
                            "1. Mở Google Cloud Console -> APIs & Services -> Credentials.",
                            "1. Open Google Cloud Console -> APIs & Services -> Credentials."
                        ))
                        Text(preferences.tr(
                            "2. Tạo OAuth 2.0 Client ID loại iOS với Bundle ID: com.dev.app3012.",
                            "2. Create an iOS OAuth 2.0 Client ID with Bundle ID: com.dev.app3012."
                        ))
                        Text(preferences.tr(
                            "3. Bật Generative Language API trong dự án Google Cloud và dán Client ID vào ô trên.",
                            "3. Enable the Generative Language API in your Google Cloud project and paste the Client ID above."
                        ))
                        Button {
                            if let url = URL(string: "https://console.cloud.google.com/apis/credentials") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("Google Cloud Console", systemImage: "safari")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.top, 4)
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
                }
            } header: {
                Text(preferences.tr("Đăng nhập Google Account (OAuth 2.0 PKCE)", "Google Account Sign-In (OAuth 2.0 PKCE)"))
            }

            // Quick Connect via Google AI Studio API Key
            Section {
                SecureField("AIzaSy...", text: $geminiAPIKeyInput)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)

                TextField(
                    preferences.tr("Email / Ghi chú tài khoản (tùy chọn)", "Account Email / Label (optional)"),
                    text: $geminiAccountLabel
                )
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)

                Button {
                    antigravity.connectWithGeminiAPIKey(geminiAPIKeyInput, accountLabel: geminiAccountLabel)
                    geminiAPIKeyInput = ""
                    Task {
                        isSyncingProvider = true
                        _ = await antigravity.syncToAIAgent(aiService, activate: true)
                        isSyncingProvider = false
                    }
                } label: {
                    Label(
                        preferences.tr("Kết nối nhanh bằng Gemini API Key", "Quick Connect with Gemini API Key"),
                        systemImage: "key.fill"
                    )
                    .font(.body.weight(.semibold))
                }
                .disabled(geminiAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    if let url = URL(string: "https://aistudio.google.com/apikey") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label(
                        preferences.tr("Lấy API Key miễn phí tại Google AI Studio", "Get API Key at Google AI Studio"),
                        systemImage: "arrow.up.right.square"
                    )
                    .font(.caption)
                }
            } header: {
                Text(preferences.tr("Kết nối nhanh — Google AI Studio", "Quick Connect — Google AI Studio"))
            }

            // Custom Antigravity Proxy / Endpoint
            Section {
                TextField("https://your-antigravity-proxy/v1", text: $customEndpointInput)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)

                Picker(preferences.tr("Định dạng API", "API Format"), selection: $customFormatSelection) {
                    Text("OpenAI-compatible").tag(AIAPIFormat.openAICompatible)
                    Text("Google Gemini").tag(AIAPIFormat.gemini)
                    Text("Anthropic Messages").tag(AIAPIFormat.anthropic)
                }

                SecureField(preferences.tr("API Key / Token (nếu có)", "API Key / Token (optional)"), text: $customKeyInput)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)

                Button {
                    antigravity.connectWithCustomEndpoint(
                        baseURL: customEndpointInput,
                        apiKey: customKeyInput,
                        format: customFormatSelection
                    )
                    customKeyInput = ""
                    Task {
                        isSyncingProvider = true
                        _ = await antigravity.syncToAIAgent(aiService, activate: true)
                        isSyncingProvider = false
                    }
                } label: {
                    Label(
                        preferences.tr("Kết nối Endpoint Antigravity riêng", "Connect Custom Antigravity Endpoint"),
                        systemImage: "server.rack"
                    )
                }
                .disabled(customEndpointInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text(preferences.tr("Antigravity Proxy / VPS Endpoint", "Antigravity Proxy / VPS Endpoint"))
            }
        }
    }

    // MARK: - Tab 2: Agent Mode & Skills

    private var agentModeAndSkillsTab: some View {
        Form {
            Section {
                Toggle(
                    preferences.tr("Bật quy trình Agentic Antigravity", "Enable Antigravity Agentic Workflow"),
                    isOn: $antigravity.isAntigravityEnabled
                )
                Toggle(
                    preferences.tr("Tự lưu Artifacts vào .antigravity/", "Auto-save Artifacts to .antigravity/"),
                    isOn: $antigravity.autoSaveArtifactsToWorkspace
                )
            } header: {
                Text(preferences.tr("Cài đặt chung", "General"))
            }

            Section {
                ForEach(AntigravityAgentMode.allCases) { mode in
                    Button {
                        antigravity.agentMode = mode
                        antigravity.isAntigravityEnabled = true
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(antigravity.agentMode == mode ? .accentColor : .secondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(mode.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                Text(mode.summary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if antigravity.agentMode == mode {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text(preferences.tr("Chế độ làm việc (Agent Mode)", "Agent Mode"))
            }

            Section {
                quickWorkflowButton(
                    title: "/plan — " + preferences.tr("Lập kế hoạch & Task List cho dự án", "Create Plan & Task List"),
                    subtitle: preferences.tr("Phân tích workspace hiện tại và tạo task.md + implementation_plan.md", "Analyze workspace and generate task.md + implementation_plan.md"),
                    symbol: "list.bullet.clipboard",
                    prompt: "/plan Hãy phân tích mã nguồn hiện tại và lập kế hoạch triển khai chi tiết kèm Task List."
                )
                quickWorkflowButton(
                    title: "/antigravity — " + preferences.tr("Chạy quy trình Antigravity đầy đủ", "Run Full Antigravity Workflow"),
                    subtitle: preferences.tr("Task -> Plan -> Code Diff -> Walkthrough", "Task -> Plan -> Code Diff -> Walkthrough"),
                    symbol: "sparkles",
                    prompt: "/antigravity Kiểm tra và tối ưu mã nguồn đang mở theo chuẩn Antigravity."
                )
                quickWorkflowButton(
                    title: "/walkthrough — " + preferences.tr("Tạo báo cáo Walkthrough", "Generate Walkthrough Report"),
                    subtitle: preferences.tr("Tổng hợp thay đổi & kiểm tra lỗi cho @git hiện tại", "Summarize changes & verify current @git diff"),
                    symbol: "checkmark.shield",
                    prompt: "/walkthrough Tổng hợp các thay đổi hiện tại (@git) và tạo báo cáo Walkthrough."
                )
            } header: {
                Text(preferences.tr("Lệnh nhanh Antigravity", "Antigravity Quick Actions"))
            }
        }
    }

    private func quickWorkflowButton(title: String, subtitle: String, symbol: String, prompt: String) -> some View {
        Button {
            dismiss()
            onRunAgentPrompt?(prompt)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundColor(.accentColor)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Tab 3: Artifacts

    private var artifactsTab: some View {
        Form {
            // Task List Section
            Section {
                if antigravity.taskItems.isEmpty {
                    Text(preferences.tr(
                        "Chưa có Task List. Hãy chạy /plan hoặc bật Planning Mode trong Coding Agent.",
                        "No Task List yet. Run /plan or enable Planning Mode in the Coding Agent."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                } else {
                    ForEach(antigravity.taskItems) { item in
                        Button {
                            antigravity.toggleTaskItem(id: item.id, workspaceRoot: workspace.rootURL)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.status == .done ? "checkmark.circle.fill" : (item.status == .inProgress ? "clock.fill" : "circle"))
                                    .foregroundColor(item.status == .done ? .green : (item.status == .inProgress ? .orange : .secondary))
                                Text(item.title)
                                    .font(.subheadline)
                                    .strikethrough(item.status == .done)
                                    .foregroundColor(item.status == .done ? .secondary : .primary)
                            }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Task List (task.md)")
                    Spacer()
                    if !antigravity.taskItems.isEmpty {
                        Text("\(antigravity.completedTasksCount)/\(antigravity.taskItems.count)")
                            .font(.caption.monospacedDigit())
                    }
                }
            }

            // Implementation Plan Section
            Section {
                if let plan = antigravity.artifacts[.implementationPlan], !plan.content.isEmpty {
                    ScrollView {
                        Text(plan.content)
                            .font(.system(size: 12.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 220)

                    HStack(spacing: 10) {
                        Button {
                            antigravity.approveImplementationPlan()
                            antigravity.agentMode = .fast
                            dismiss()
                            onRunAgentPrompt?("Tôi đã duyệt Implementation Plan. Hãy bắt đầu triển khai các thay đổi theo kế hoạch này và xuất <file_edit> đầy đủ.")
                        } label: {
                            Label(
                                plan.isApproved
                                    ? preferences.tr("Đã duyệt — Thực thi tiếp", "Approved — Continue")
                                    : preferences.tr("Duyệt & Thực thi (Proceed)", "Approve & Proceed"),
                                systemImage: "play.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                        }

                        Spacer()

                        if let url = existingArtifactURL(.implementationPlan) {
                            Button {
                                dismiss()
                                onOpenFileURL?(url)
                            } label: {
                                Label(preferences.tr("Mở file", "Open"), systemImage: "doc.text")
                                    .font(.caption)
                            }
                        }
                    }
                } else {
                    Text(preferences.tr(
                        "Chưa có Implementation Plan. Dùng /plan để Antigravity tạo kế hoạch trước khi sửa code.",
                        "No Implementation Plan yet. Use /plan to generate one before editing code."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            } header: {
                Text("Implementation Plan (implementation_plan.md)")
            }

            // Walkthrough Section
            Section {
                if let walk = antigravity.artifacts[.walkthrough], !walk.content.isEmpty {
                    ScrollView {
                        Text(walk.content)
                            .font(.system(size: 12.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 200)

                    HStack {
                        Button {
                            UIPasteboard.general.string = walk.content
                            copiedWalkthrough = true
                        } label: {
                            Label(
                                copiedWalkthrough ? preferences.tr("Đã sao chép!", "Copied!") : preferences.tr("Sao chép Walkthrough", "Copy Walkthrough"),
                                systemImage: copiedWalkthrough ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        Spacer()
                        if let url = existingArtifactURL(.walkthrough) {
                            Button {
                                dismiss()
                                onOpenFileURL?(url)
                            } label: {
                                Label(preferences.tr("Mở file", "Open"), systemImage: "doc.text")
                                    .font(.caption)
                            }
                        }
                    }
                } else {
                    Text(preferences.tr(
                        "Chưa có Walkthrough. Dùng /walkthrough sau khi hoàn tất thay đổi.",
                        "No Walkthrough yet. Use /walkthrough after completing your changes."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            } header: {
                Text("Walkthrough (walkthrough.md)")
            }

            if !antigravity.artifacts.isEmpty {
                Section {
                    Button(role: .destructive) {
                        antigravity.clearArtifacts()
                    } label: {
                        Label(preferences.tr("Xóa tất cả Artifacts hiện tại", "Clear All Current Artifacts"), systemImage: "trash")
                    }
                }
            }
        }
    }

    private func existingArtifactURL(_ kind: AntigravityArtifactKind) -> URL? {
        let url = antigravity.artifactFileURL(for: kind, workspaceRoot: workspace.rootURL)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
