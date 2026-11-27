import AuthenticationServices
import Combine
import Crypto
import Foundation
import Security
import UIKit

// MARK: - Antigravity Account & Auth Models

public enum AntigravityAuthMethod: String, Codable, Sendable {
    case googleOAuth
    case geminiAPIKey
    case customProxy

    public var displayName: String {
        switch self {
        case .googleOAuth: return "Google OAuth 2.0"
        case .geminiAPIKey: return "Google AI Studio (API Key)"
        case .customProxy: return "Custom Antigravity Endpoint"
        }
    }
}

public struct AntigravityAccountProfile: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var email: String
    public var name: String
    public var pictureURL: String
    public var authMethod: AntigravityAuthMethod
    public var signedInAt: Date

    public init(
        id: String,
        email: String,
        name: String,
        pictureURL: String = "",
        authMethod: AntigravityAuthMethod,
        signedInAt: Date = Date()
    ) {
        self.id = id
        self.email = email
        self.name = name
        self.pictureURL = pictureURL
        self.authMethod = authMethod
        self.signedInAt = signedInAt
    }

    public var initials: String {
        let source = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? email : name
        let parts = source.split(whereSeparator: { $0 == " " || $0 == "@" || $0 == "." })
        let chars = parts.prefix(2).compactMap { $0.first }
        return chars.isEmpty ? "AG" : String(chars).uppercased()
    }
}

// MARK: - Antigravity Agent Modes & Artifacts

public enum AntigravityAgentMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case planning
    case fast
    case verification

    public var id: String { rawValue }

    public var shortBadge: String {
        switch self {
        case .planning: return "Plan"
        case .fast: return "Fast"
        case .verification: return "Verify"
        }
    }

    public var symbol: String {
        switch self {
        case .planning: return "list.bullet.clipboard"
        case .fast: return "bolt.fill"
        case .verification: return "checkmark.seal.fill"
        }
    }

    public var title: String {
        switch self {
        case .planning:
            return L10n.tr("Planning (Lập kế hoạch)", "Planning Mode")
        case .fast:
            return L10n.tr("Fast (Thực thi nhanh)", "Fast Execution")
        case .verification:
            return L10n.tr("Verification (Kiểm chứng)", "Verification Mode")
        }
    }

    public var summary: String {
        switch self {
        case .planning:
            return L10n.tr(
                "Tạo Task List & Implementation Plan để bạn duyệt trước khi sửa nhiều tệp.",
                "Creates a Task List & Implementation Plan for review before applying multi-file edits."
            )
        case .fast:
            return L10n.tr(
                "Thực thi trực tiếp, tạo Diff code nhanh cho các tác vụ gọn nhẹ.",
                "Executes directly with fast code diffs for straightforward tasks."
            )
        case .verification:
            return L10n.tr(
                "Rà soát lỗi, kiểm tra biên và xuất báo cáo Walkthrough chi tiết.",
                "Reviews edge cases, verifies changes, and produces a Walkthrough report."
            )
        }
    }
}

public enum AntigravityArtifactKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case task
    case implementationPlan
    case walkthrough

    public var id: String { rawValue }

    public var fileName: String {
        switch self {
        case .task: return "task.md"
        case .implementationPlan: return "implementation_plan.md"
        case .walkthrough: return "walkthrough.md"
        }
    }

    public var title: String {
        switch self {
        case .task: return L10n.tr("Task List", "Task List")
        case .implementationPlan: return L10n.tr("Implementation Plan", "Implementation Plan")
        case .walkthrough: return L10n.tr("Walkthrough", "Walkthrough")
        }
    }

    public var symbol: String {
        switch self {
        case .task: return "checklist"
        case .implementationPlan: return "doc.text.magnifyingglass"
        case .walkthrough: return "checkmark.shield"
        }
    }
}

public struct AntigravityTaskItem: Identifiable, Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case todo
        case inProgress
        case done

        public var markdownMarker: String {
            switch self {
            case .todo: return "[ ]"
            case .inProgress: return "[/]"
            case .done: return "[x]"
            }
        }
    }

    public let id: UUID
    public var title: String
    public var status: Status

    public init(id: UUID = UUID(), title: String, status: Status = .todo) {
        self.id = id
        self.title = title
        self.status = status
    }
}

public struct AntigravityArtifact: Identifiable, Codable, Equatable, Sendable {
    public var id: String { kind.rawValue }
    public let kind: AntigravityArtifactKind
    public var content: String
    public var updatedAt: Date
    public var isApproved: Bool

    public init(
        kind: AntigravityArtifactKind,
        content: String,
        updatedAt: Date = Date(),
        isApproved: Bool = false
    ) {
        self.kind = kind
        self.content = content
        self.updatedAt = updatedAt
        self.isApproved = isApproved
    }
}

// MARK: - ASWebAuthenticationSession Presentation Helper

@MainActor
private final class AntigravityWebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }),
           let keyWindow = active.windows.first(where: { $0.isKeyWindow }) ?? active.windows.first {
            return keyWindow
        }
        if let anyWindow = scenes.first?.windows.first {
            return anyWindow
        }
        return ASPresentationAnchor()
    }
}

// MARK: - Antigravity Service

@MainActor
public final class AntigravityService: ObservableObject {
    public static let shared = AntigravityService()

    public static let defaultCallbackScheme = "app3012.antigravity"
    public static let defaultGeminiBaseURL = "https://generativelanguage.googleapis.com/v1beta"
    public static let googleOAuthScopes = "openid email profile https://www.googleapis.com/auth/generative-language.retriever"

    @Published public private(set) var account: AntigravityAccountProfile? = nil
    @Published public private(set) var isAuthenticating: Bool = false
    @Published public var statusMessage: String = ""
    @Published public var errorMessage: String? = nil

    @Published public var isAntigravityEnabled: Bool {
        didSet { UserDefaults.standard.set(isAntigravityEnabled, forKey: enabledKey) }
    }

    @Published public var agentMode: AntigravityAgentMode {
        didSet { UserDefaults.standard.set(agentMode.rawValue, forKey: modeKey) }
    }

    @Published public var autoSaveArtifactsToWorkspace: Bool {
        didSet { UserDefaults.standard.set(autoSaveArtifactsToWorkspace, forKey: autoSaveArtifactsKey) }
    }

    @Published public var googleOAuthClientID: String {
        didSet { UserDefaults.standard.set(googleOAuthClientID, forKey: clientIDKey) }
    }

    @Published public var customEndpointURL: String {
        didSet { UserDefaults.standard.set(customEndpointURL, forKey: customEndpointKey) }
    }

    @Published public var customEndpointFormat: AIAPIFormat {
        didSet { UserDefaults.standard.set(customEndpointFormat.rawValue, forKey: customFormatKey) }
    }

    @Published public private(set) var artifacts: [AntigravityArtifactKind: AntigravityArtifact] = [:]
    @Published public private(set) var taskItems: [AntigravityTaskItem] = []

    private let accountKey = "3012.antigravity.account"
    private let enabledKey = "3012.antigravity.enabled"
    private let modeKey = "3012.antigravity.mode"
    private let autoSaveArtifactsKey = "3012.antigravity.autoSaveArtifacts"
    private let clientIDKey = "3012.antigravity.googleClientID"
    private let customEndpointKey = "3012.antigravity.customEndpoint"
    private let customFormatKey = "3012.antigravity.customFormat"
    private let artifactsKey = "3012.antigravity.artifacts"

    private let accessTokenKeychainKey = "antigravity.google.access_token"
    private let refreshTokenKeychainKey = "antigravity.google.refresh_token"
    private let tokenExpiryKey = "3012.antigravity.tokenExpiry"
    private let apiKeyKeychainKey = "antigravity.gemini.api_key"

    private var webAuthSession: ASWebAuthenticationSession? = nil
    private let webAuthPresenter = AntigravityWebAuthPresenter()
    private var pendingCodeVerifier: String? = nil
    private var pendingRedirectURI: String? = nil
    private var pendingOAuthState: String? = nil

    public var isSignedIn: Bool {
        account != nil
    }

    public var activeCredentialSync: String {
        guard let acct = account else { return "" }
        switch acct.authMethod {
        case .googleOAuth:
            return (KeychainVault.loadString(forKey: accessTokenKeychainKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .geminiAPIKey, .customProxy:
            return (KeychainVault.loadString(forKey: apiKeyKeychainKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public var effectiveBaseURL: String {
        if account?.authMethod == .customProxy {
            let trimmed = customEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return Self.defaultGeminiBaseURL
    }

    public var effectiveAPIFormat: AIAPIFormat {
        if account?.authMethod == .customProxy {
            return customEndpointFormat
        }
        return .gemini
    }

    public var completedTasksCount: Int {
        taskItems.filter { $0.status == .done }.count
    }

    public var hasPendingPlanReview: Bool {
        guard let plan = artifacts[.implementationPlan] else { return false }
        return !plan.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !plan.isApproved
    }

    public init() {
        self.isAntigravityEnabled = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
        if let rawMode = UserDefaults.standard.string(forKey: modeKey),
           let parsedMode = AntigravityAgentMode(rawValue: rawMode) {
            self.agentMode = parsedMode
        } else {
            self.agentMode = .planning
        }
        self.autoSaveArtifactsToWorkspace = UserDefaults.standard.object(forKey: autoSaveArtifactsKey) as? Bool ?? true
        self.googleOAuthClientID = UserDefaults.standard.string(forKey: clientIDKey) ?? ""
        self.customEndpointURL = UserDefaults.standard.string(forKey: customEndpointKey) ?? "https://generativelanguage.googleapis.com/v1beta"
        if let rawFmt = UserDefaults.standard.string(forKey: customFormatKey),
           let parsedFmt = AIAPIFormat(rawValue: rawFmt) {
            self.customEndpointFormat = parsedFmt
        } else {
            self.customEndpointFormat = .openAICompatible
        }

        loadPersistedState()
    }

    // MARK: - Google Account OAuth 2.0 + PKCE Sign-In

    /// Derives the standard Google iOS reversed-client-ID scheme when given a `*.apps.googleusercontent.com` ID,
    /// otherwise falls back to `app3012.antigravity`.
    public static func callbackScheme(for clientID: String) -> String {
        let clean = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = ".apps.googleusercontent.com"
        if clean.hasSuffix(suffix) {
            let prefix = String(clean.dropLast(suffix.count))
            if !prefix.isEmpty {
                return "com.googleusercontent.apps.\(prefix)"
            }
        }
        return defaultCallbackScheme
    }

    public func signInWithGoogle() {
        let clientID = googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            errorMessage = L10n.tr(
                "Vui lòng nhập Google OAuth Client ID (iOS App) trước khi đăng nhập bằng Google, hoặc dùng kết nối nhanh bằng Gemini API Key ở bên dưới.",
                "Please enter your Google OAuth iOS Client ID before signing in with Google, or use Quick Connect with a Gemini API Key below."
            )
            return
        }

        let scheme = Self.callbackScheme(for: clientID)
        let redirectURI = "\(scheme):/oauth2redirect/google"
        let verifier = Self.generateRandomURLSafeString(byteCount: 48)
        let challenge = Self.pkceS256Challenge(for: verifier)
        let state = Self.generateRandomURLSafeString(byteCount: 24)

        pendingCodeVerifier = verifier
        pendingRedirectURI = redirectURI
        pendingOAuthState = state

        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.googleOAuthScopes),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent select_account")
        ]

        guard let authURL = comps.url else {
            errorMessage = L10n.tr("Không thể tạo URL đăng nhập Google OAuth.", "Failed to construct Google OAuth URL.")
            return
        }

        isAuthenticating = true
        errorMessage = nil
        statusMessage = L10n.tr("Đang mở đăng nhập tài khoản Google...", "Opening Google Account sign-in...")

        let session = ASWebAuthenticationSession(
            url: authURL,
            callbackURLScheme: scheme
        ) { [weak self] callbackURL, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.webAuthSession = nil
                if let error {
                    self.isAuthenticating = false
                    let nsErr = error as NSError
                    if nsErr.domain == ASWebAuthenticationSessionErrorDomain,
                       nsErr.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        self.statusMessage = L10n.tr("Đã hủy đăng nhập Google.", "Google sign-in canceled.")
                    } else {
                        self.errorMessage = error.localizedDescription
                    }
                    return
                }
                guard let callbackURL else {
                    self.isAuthenticating = false
                    self.errorMessage = L10n.tr("Không nhận được phản hồi từ Google.", "No callback URL received from Google.")
                    return
                }
                await self.completeGoogleOAuthCallback(url: callbackURL)
            }
        }
        session.presentationContextProvider = webAuthPresenter
        session.prefersEphemeralWebBrowserSession = false
        self.webAuthSession = session
        if !session.start() {
            self.isAuthenticating = false
            self.webAuthSession = nil
            self.errorMessage = L10n.tr("Không thể khởi chạy phiên đăng nhập Google.", "Unable to start Google authentication session.")
        }
    }

    @discardableResult
    public func handleOpenURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == Self.defaultCallbackScheme.lowercased() || scheme.hasPrefix("com.googleusercontent.apps.") else {
            return false
        }
        Task { @MainActor in
            await completeGoogleOAuthCallback(url: url)
        }
        return true
    }

    private func completeGoogleOAuthCallback(url: URL) async {
        defer { isAuthenticating = false }
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            errorMessage = L10n.tr("Callback URL không hợp lệ.", "Invalid callback URL.")
            return
        }
        let items = comps.queryItems ?? []
        if let err = items.first(where: { $0.name == "error" })?.value {
            errorMessage = "Google OAuth: \(err)"
            return
        }
        if let expectedState = pendingOAuthState,
           let returnedState = items.first(where: { $0.name == "state" })?.value,
           returnedState != expectedState {
            errorMessage = L10n.tr("Trạng thái bảo mật OAuth không khớp (state mismatch).", "OAuth state mismatch.")
            return
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty,
              let verifier = pendingCodeVerifier,
              let redirectURI = pendingRedirectURI else {
            errorMessage = L10n.tr("Thiếu mã xác thực (authorization code) từ Google.", "Missing Google authorization code.")
            return
        }

        statusMessage = L10n.tr("Đang trao đổi token với Google...", "Exchanging token with Google...")

        do {
            let clientID = googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.formURLEncoded([
                "client_id": clientID,
                "code": code,
                "code_verifier": verifier,
                "grant_type": "authorization_code",
                "redirect_uri": redirectURI
            ])

            let (data, resp) = try await URLSession.shared.data(for: req)
            let codeStatus = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(codeStatus),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let accessToken = obj["access_token"] as? String, !accessToken.isEmpty else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                throw NSError(domain: "AntigravityAuth", code: codeStatus, userInfo: [
                    NSLocalizedDescriptionKey: "Google Token HTTP \(codeStatus): \(raw.prefix(240))"
                ])
            }

            let expiresIn = (obj["expires_in"] as? Double) ?? Double(obj["expires_in"] as? Int ?? 3600)
            let refreshToken = obj["refresh_token"] as? String

            KeychainVault.saveString(accessToken, forKey: accessTokenKeychainKey)
            if let refreshToken, !refreshToken.isEmpty {
                KeychainVault.saveString(refreshToken, forKey: refreshTokenKeychainKey)
            }
            UserDefaults.standard.set(Date().addingTimeInterval(max(60, expiresIn - 60)).timeIntervalSince1970, forKey: tokenExpiryKey)

            let profile = await fetchGoogleUserInfo(accessToken: accessToken)
            self.account = profile
            persistAccount()
            self.errorMessage = nil
            self.statusMessage = L10n.tr(
                "Đã đăng nhập Google: \(profile.email)",
                "Signed in with Google: \(profile.email)"
            )
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    private func fetchGoogleUserInfo(accessToken: String) async -> AntigravityAccountProfile {
        var req = URLRequest(url: URL(string: "https://www.googleapis.com/oauth2/v3/userinfo")!)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let sub = (obj["sub"] as? String) ?? UUID().uuidString
            let email = (obj["email"] as? String) ?? "google-user"
            let name = (obj["name"] as? String) ?? email
            let picture = (obj["picture"] as? String) ?? ""
            return AntigravityAccountProfile(
                id: sub,
                email: email,
                name: name,
                pictureURL: picture,
                authMethod: .googleOAuth
            )
        }
        return AntigravityAccountProfile(
            id: UUID().uuidString,
            email: "Google Account",
            name: "Google Antigravity User",
            authMethod: .googleOAuth
        )
    }

    /// Returns a fresh Google OAuth access token (refreshing automatically when expired) or stored API key.
    public func validCredential() async -> String {
        guard let acct = account else { return "" }
        switch acct.authMethod {
        case .geminiAPIKey, .customProxy:
            return (KeychainVault.loadString(forKey: apiKeyKeychainKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .googleOAuth:
            let existing = (KeychainVault.loadString(forKey: accessTokenKeychainKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let expiryEpoch = UserDefaults.standard.double(forKey: tokenExpiryKey)
            if !existing.isEmpty && Date().timeIntervalSince1970 < expiryEpoch {
                return existing
            }
            if let refreshed = await refreshGoogleOAuthToken() {
                return refreshed
            }
            return existing
        }
    }

    @discardableResult
    public func refreshGoogleOAuthToken() async -> String? {
        let clientID = googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let refreshToken = (KeychainVault.loadString(forKey: refreshTokenKeychainKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty, !refreshToken.isEmpty else { return nil }

        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.formURLEncoded([
            "client_id": clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ])

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newAccessToken = obj["access_token"] as? String, !newAccessToken.isEmpty else {
            return nil
        }

        let expiresIn = (obj["expires_in"] as? Double) ?? Double(obj["expires_in"] as? Int ?? 3600)
        KeychainVault.saveString(newAccessToken, forKey: accessTokenKeychainKey)
        UserDefaults.standard.set(Date().addingTimeInterval(max(60, expiresIn - 60)).timeIntervalSince1970, forKey: tokenExpiryKey)
        return newAccessToken
    }

    // MARK: - Quick Connect (Gemini API Key / Custom Antigravity Proxy)

    public func connectWithGeminiAPIKey(_ apiKey: String, accountLabel: String = "") {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            errorMessage = L10n.tr("Vui lòng nhập Google Gemini API Key.", "Please enter a Google Gemini API Key.")
            return
        }
        KeychainVault.saveString(cleanKey, forKey: apiKeyKeychainKey)
        let label = accountLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        self.account = AntigravityAccountProfile(
            id: "gemini-key",
            email: label.isEmpty ? "Google AI Studio" : label,
            name: "Google Antigravity",
            authMethod: .geminiAPIKey
        )
        persistAccount()
        errorMessage = nil
        statusMessage = L10n.tr(
            "Đã kết nối Google Antigravity qua Gemini API Key.",
            "Connected Google Antigravity via Gemini API Key."
        )
    }

    public func connectWithCustomEndpoint(baseURL: String, apiKey: String, format: AIAPIFormat) {
        let cleanURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else {
            errorMessage = L10n.tr("Vui lòng nhập URL máy chủ Antigravity / Proxy.", "Please enter an Antigravity / Proxy endpoint URL.")
            return
        }
        self.customEndpointURL = cleanURL
        self.customEndpointFormat = format
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanKey.isEmpty {
            KeychainVault.delete(forKey: apiKeyKeychainKey)
        } else {
            KeychainVault.saveString(cleanKey, forKey: apiKeyKeychainKey)
        }
        self.account = AntigravityAccountProfile(
            id: "custom-proxy",
            email: cleanURL,
            name: "Antigravity Proxy",
            authMethod: .customProxy
        )
        persistAccount()
        errorMessage = nil
        statusMessage = L10n.tr(
            "Đã kết nối Antigravity tới \(cleanURL).",
            "Connected Antigravity to \(cleanURL)."
        )
    }

    public func signOut() {
        let tokenToRevoke = KeychainVault.loadString(forKey: accessTokenKeychainKey)
        KeychainVault.delete(forKey: accessTokenKeychainKey)
        KeychainVault.delete(forKey: refreshTokenKeychainKey)
        KeychainVault.delete(forKey: apiKeyKeychainKey)
        UserDefaults.standard.removeObject(forKey: tokenExpiryKey)
        self.account = nil
        UserDefaults.standard.removeObject(forKey: accountKey)
        self.errorMessage = nil
        self.statusMessage = L10n.tr("Đã đăng xuất khỏi Antigravity.", "Signed out of Antigravity.")

        if let tokenToRevoke, !tokenToRevoke.isEmpty,
           let revokeURL = URL(string: "https://oauth2.googleapis.com/revoke") {
            var req = URLRequest(url: revokeURL)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.formURLEncoded(["token": tokenToRevoke])
            Task.detached {
                _ = try? await URLSession.shared.data(for: req)
            }
        }
    }

    // MARK: - Sync with AIAgentService

    @discardableResult
    public func syncToAIAgent(_ aiService: AIAgentService, activate: Bool = true) async -> UUID? {
        guard let preset = AIProviderPreset.preset(id: "antigravity") else { return nil }
        let profileID: UUID
        if let existing = aiService.profiles.first(where: { $0.presetID == "antigravity" }) {
            profileID = existing.id
        } else {
            profileID = aiService.addProfile(preset: preset)
        }

        if var p = aiService.profile(id: profileID) {
            p.format = effectiveAPIFormat
            p.baseURL = effectiveBaseURL
            p.name = account?.authMethod == .customProxy ? "Google Antigravity (Proxy)" : "Google Antigravity"
            aiService.updateProfile(p)
        }

        let cred = await validCredential()
        if !cred.isEmpty {
            aiService.setAPIKey(cred, for: profileID)
        }
        if activate {
            aiService.setActiveProfile(profileID)
        }
        _ = await aiService.refreshModels(for: profileID, announceChanges: false)
        return profileID
    }

    // MARK: - Antigravity System Prompt Overlay & Artifact Extraction

    public func systemPromptOverlay() -> String {
        guard isAntigravityEnabled else { return "" }
        switch agentMode {
        case .planning:
            return """
            [ANTIGRAVITY MODE: PLANNING]
            Operate like Google Antigravity's agentic workflow:
            1. For non-trivial tasks, produce a concise task checklist inside:
               <antigravity_task>
               - [ ] Step 1
               - [ ] Step 2
               </antigravity_task>
            2. Produce a clear implementation plan inside:
               <antigravity_plan>
               ## Proposed Changes
               ...
               </antigravity_plan>
            3. You may also include <file_edit path="...">...</file_edit> blocks if the user asked to implement directly.
            """
        case .fast:
            return """
            [ANTIGRAVITY MODE: FAST]
            Operate in Antigravity Fast Execution mode: skip lengthy planning, directly produce accurate <file_edit path="...">...</file_edit> blocks and concise explanations.
            """
        case .verification:
            return """
            [ANTIGRAVITY MODE: VERIFICATION]
            Operate in Antigravity Verification mode: inspect edge cases, bugs, build/runtime issues, and output a structured walkthrough summary inside:
            <antigravity_walkthrough>
            ## What Changed
            ...
            ## Verification
            ...
            </antigravity_walkthrough>
            """
        }
    }

    /// Extracts `<antigravity_task>`, `<antigravity_plan>`, and `<antigravity_walkthrough>` blocks from AI output,
    /// updates live artifacts, optionally saves them to `.antigravity/` in the workspace, and returns cleaned display text.
    public func extractArtifacts(from responseText: String, workspaceRoot: URL? = nil) -> String {
        var cleaned = responseText
        let specs: [(tag: String, kind: AntigravityArtifactKind)] = [
            ("antigravity_task", .task),
            ("antigravity_plan", .implementationPlan),
            ("antigravity_walkthrough", .walkthrough)
        ]

        var changed = false
        for spec in specs {
            let pattern = "<\(spec.tag)>([\\s\\S]*?)</\(spec.tag)>"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            let ns = cleaned as NSString
            let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }

            for match in matches.reversed() {
                if match.numberOfRanges >= 2 {
                    let body = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !body.isEmpty {
                        updateArtifact(kind: spec.kind, content: body, workspaceRoot: workspaceRoot)
                        changed = true
                    }
                }
                let badge = "\n> **Antigravity \(spec.kind.title)** (`\(spec.kind.fileName)`) đã được cập nhật.\n"
                cleaned = (cleaned as NSString).replacingCharacters(in: match.range, with: badge)
            }
        }

        if changed {
            persistArtifacts()
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func updateArtifact(kind: AntigravityArtifactKind, content: String, workspaceRoot: URL? = nil) {
        artifacts[kind] = AntigravityArtifact(
            kind: kind,
            content: content,
            updatedAt: Date(),
            isApproved: kind == .implementationPlan ? false : true
        )
        if kind == .task {
            taskItems = Self.parseTaskChecklist(from: content)
        }
        persistArtifacts()
        if autoSaveArtifactsToWorkspace, let workspaceRoot {
            writeArtifactToWorkspace(kind: kind, content: content, workspaceRoot: workspaceRoot)
        }
    }

    public func toggleTaskItem(id: UUID, workspaceRoot: URL? = nil) {
        guard let idx = taskItems.firstIndex(where: { $0.id == id }) else { return }
        switch taskItems[idx].status {
        case .todo: taskItems[idx].status = .done
        case .inProgress: taskItems[idx].status = .done
        case .done: taskItems[idx].status = .todo
        }
        let rebuilt = taskItems.map { "- \($0.status.markdownMarker) \($0.title)" }.joined(separator: "\n")
        artifacts[.task] = AntigravityArtifact(kind: .task, content: rebuilt, updatedAt: Date(), isApproved: true)
        persistArtifacts()
        if autoSaveArtifactsToWorkspace, let workspaceRoot {
            writeArtifactToWorkspace(kind: .task, content: rebuilt, workspaceRoot: workspaceRoot)
        }
    }

    public func approveImplementationPlan() {
        guard var plan = artifacts[.implementationPlan] else { return }
        plan.isApproved = true
        artifacts[.implementationPlan] = plan
        persistArtifacts()
    }

    public func clearArtifacts() {
        artifacts.removeAll()
        taskItems.removeAll()
        UserDefaults.standard.removeObject(forKey: artifactsKey)
    }

    public func artifactFileURL(for kind: AntigravityArtifactKind, workspaceRoot: URL) -> URL {
        workspaceRoot
            .appendingPathComponent(".antigravity", isDirectory: true)
            .appendingPathComponent(kind.fileName)
    }

    private func writeArtifactToWorkspace(kind: AntigravityArtifactKind, content: String, workspaceRoot: URL) {
        let dir = workspaceRoot.appendingPathComponent(".antigravity", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent(kind.fileName)
        try? content.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private static func parseTaskChecklist(from markdown: String) -> [AntigravityTaskItem] {
        var items: [AntigravityTaskItem] = []
        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
                items.append(AntigravityTaskItem(title: String(line.dropFirst(6)), status: .done))
            } else if line.hasPrefix("- [/] ") {
                items.append(AntigravityTaskItem(title: String(line.dropFirst(6)), status: .inProgress))
            } else if line.hasPrefix("- [ ] ") {
                items.append(AntigravityTaskItem(title: String(line.dropFirst(6)), status: .todo))
            }
        }
        return items
    }

    // MARK: - Persistence & Crypto Helpers

    private func loadPersistedState() {
        if let data = UserDefaults.standard.data(forKey: accountKey),
           let saved = try? JSONDecoder().decode(AntigravityAccountProfile.self, from: data) {
            self.account = saved
        }
        if let data = UserDefaults.standard.data(forKey: artifactsKey),
           let list = try? JSONDecoder().decode([AntigravityArtifact].self, from: data) {
            var map: [AntigravityArtifactKind: AntigravityArtifact] = [:]
            for item in list { map[item.kind] = item }
            self.artifacts = map
            if let taskArt = map[.task] {
                self.taskItems = Self.parseTaskChecklist(from: taskArt.content)
            }
        }
    }

    private func persistAccount() {
        if let account, let data = try? JSONEncoder().encode(account) {
            UserDefaults.standard.set(data, forKey: accountKey)
        }
    }

    private func persistArtifacts() {
        let list = Array(artifacts.values)
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: artifactsKey)
        }
    }

    private static func generateRandomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in 0..<bytes.count { bytes[i] = UInt8.random(in: 0...255) }
        }
        return base64URLEncode(Data(bytes))
    }

    private static func pkceS256Challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formURLEncoded(_ params: [String: String]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        let body = params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return body.data(using: .utf8)
    }
}
