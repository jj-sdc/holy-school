import Foundation
import SwiftUI
import WebKit

// MARK: - Cookie Utilities

enum GosuslugiCookieHelper {
    static let schoolURL = URL(string: "https://www.gosuslugi.ru/school")!

    @MainActor
    static func clearWebViewData() async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        await store.removeData(ofTypes: types, for: records)
    }

    static func filterRelevantCookies(_ cookies: [HTTPCookie]) -> [HTTPCookie] {
        cookies.filter { cookie in
            let domain = cookie.domain.lowercased()
            return domain.contains("gosuslugi.ru") || domain.contains("gu-st.ru")
        }
    }

    static func hasValidSession(cookies: [HTTPCookie], currentURL: URL?) -> Bool {
        let hasAuthCookie = cookies.contains { $0.name == "acc_t" && !$0.value.isEmpty }
        guard hasAuthCookie else { return false }

        guard let host = currentURL?.host?.lowercased() else { return false }
        if host.contains("esia") {
            return false
        }
        return host.contains("gosuslugi.ru")
    }
}

// MARK: - Manual WebView Login

struct GosuslugiLoginWebView: UIViewRepresentable {
    let onAuthenticated: () -> Void
    let onStatusChange: ((String) -> Void)?

    init(
        onAuthenticated: @escaping () -> Void,
        onStatusChange: ((String) -> Void)? = nil
    ) {
        self.onAuthenticated = onAuthenticated
        self.onStatusChange = onStatusChange
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onAuthenticated: onAuthenticated, onStatusChange: onStatusChange)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

        context.coordinator.startPolling(webView: webView)
        webView.load(URLRequest(url: GosuslugiCookieHelper.schoolURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopPolling()
        uiView.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let onAuthenticated: () -> Void
        private let onStatusChange: ((String) -> Void)?
        private var didComplete = false
        private var pollTask: Task<Void, Never>?

        init(onAuthenticated: @escaping () -> Void, onStatusChange: ((String) -> Void)?) {
            self.onAuthenticated = onAuthenticated
            self.onStatusChange = onStatusChange
        }

        func startPolling(webView: WKWebView) {
            stopPolling()
            pollTask = Task { [weak self, weak webView] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard let self, let webView, !self.didComplete else { break }
                    await self.checkSession(in: webView)
                }
            }
        }

        func stopPolling() {
            pollTask?.cancel()
            pollTask = nil
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            if let host = webView.url?.host {
                onStatusChange?("Загрузка \(host)...")
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { [weak self, weak webView] in
                guard let self, let webView else { return }
                await self.checkSession(in: webView)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        private func checkSession(in webView: WKWebView) async {
            guard !didComplete else { return }
            let allCookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            let relevant = GosuslugiCookieHelper.filterRelevantCookies(allCookies)

            if GosuslugiCookieHelper.hasValidSession(cookies: relevant, currentURL: webView.url) {
                didComplete = true
                stopPolling()
                try? KeychainManager.shared.saveCookies(relevant)
                onStatusChange?("Вход выполнен")
                onAuthenticated()
            }
        }
    }
}

// MARK: - Silent TOTP Auto-Login Coordinator

enum SilentAutoLoginResult: Equatable, Sendable {
    case success
    case captchaRequired
    case missingCredentials
    case failed(String)
}

@MainActor
final class SilentAutoLoginCoordinator: NSObject, WKNavigationDelegate {
    static let shared = SilentAutoLoginCoordinator()

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<SilentAutoLoginResult, Never>?
    private var pollTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?

    private var login: String = ""
    private var password: String = ""
    private var totpSecret: String = ""

    private var didClickEntryLogin = false
    private var didSubmitCredentials = false
    private var didSubmitTOTP = false
    private var lastDebugStep = "init"

    private override init() {
        super.init()
    }

    nonisolated static var hasStoredCredentials: Bool {
        guard let login = KeychainManager.shared.loadString(for: .gosuslugiLogin), !login.isEmpty,
              let pass = KeychainManager.shared.loadString(for: .gosuslugiPassword), !pass.isEmpty,
              let secret = KeychainManager.shared.loadString(for: .totpSecret), !secret.isEmpty else {
            return false
        }
        return true
    }

    func performSilentLoginIfConfigured() async -> SilentAutoLoginResult {
        guard let savedLogin = KeychainManager.shared.loadString(for: .gosuslugiLogin), !savedLogin.isEmpty,
              let savedPassword = KeychainManager.shared.loadString(for: .gosuslugiPassword), !savedPassword.isEmpty,
              let savedSecret = KeychainManager.shared.loadString(for: .totpSecret), !savedSecret.isEmpty else {
            return .missingCredentials
        }

        if continuation != nil {
            return .failed("Авто-вход уже выполняется")
        }

        self.login = savedLogin
        self.password = savedPassword
        self.totpSecret = savedSecret
        self.didClickEntryLogin = false
        self.didSubmitCredentials = false
        self.didSubmitTOTP = false
        self.lastDebugStep = "start"

        return await withCheckedContinuation { cont in
            self.continuation = cont
            self.startHiddenWebView()
        }
    }

    private func startHiddenWebView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.navigationDelegate = self
        wv.alpha = 0.01
        wv.isUserInteractionEnabled = false
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) {
            window.addSubview(wv)
        }

        self.webView = wv
        wv.load(URLRequest(url: GosuslugiCookieHelper.schoolURL))

        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.finish(.failed("Таймаут авто-входа (\(self.lastDebugStep))"))
        }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self, self.continuation != nil else { break }
                await self.stepAutomation()
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { [weak self] in
            await self?.stepAutomation()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        finish(.failed(error.localizedDescription))
    }

    private func stepAutomation() async {
        guard let webView, continuation != nil else { return }

        let currentHost = webView.url?.host?.lowercased() ?? "none"
        lastDebugStep = currentHost

        // 1. Проверка готовой сессии
        let allCookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let relevant = GosuslugiCookieHelper.filterRelevantCookies(allCookies)
        if GosuslugiCookieHelper.hasValidSession(cookies: relevant, currentURL: webView.url) {
            try? KeychainManager.shared.saveCookies(relevant)
            finish(.success)
            return
        }

        // 2. Если мы на gosuslugi.ru/school и нас ещё не кинуло в ESIA — жмём "Войти"
        if !currentHost.contains("esia") {
            if !didClickEntryLogin {
                let clickEntryJS = """
                (function() {
                    const els = Array.from(document.querySelectorAll('a, button'));
                    const btn = els.find(el => {
                        const t = (el.innerText || el.textContent || '').trim().toLowerCase();
                        return t === 'войти' || t === 'войти через госуслуги';
                    });
                    if (btn) { btn.click(); return 'CLICKED'; }
                    return 'NO_BTN';
                })();
                """
                if let res = try? await webView.evaluateJavaScript(clickEntryJS) as? String, res == "CLICKED" {
                    didClickEntryLogin = true
                    lastDebugStep = "clicked_entry_login"
                }
            }
            return
        }

        // 3. Капча
        let captchaJS = """
        (function() {
            const text = (document.body ? document.body.innerText : '').toLowerCase();
            if (document.querySelector('img[src*="captcha"], input[name*="captcha"], [class*="captcha"], [id*="captcha"]')) {
                return 'CAPTCHA';
            }
            if (text.includes('введите символы с картинки') || text.includes('подтвердите, что вы не робот')) {
                return 'CAPTCHA';
            }
            return 'OK';
        })();
        """
        if let res = try? await webView.evaluateJavaScript(captchaJS) as? String, res == "CAPTCHA" {
            finish(.captchaRequired)
            return
        }

        // 4. Логин + пароль
        if !didSubmitCredentials {
            let loginLiteral = Self.jsStringLiteral(login)
            let passLiteral = Self.jsStringLiteral(password)

            let fillCredsJS = """
            (function() {
                const loginInput = document.querySelector('#login, input[name="login"], input[autocomplete="username"]');
                const passInput = document.querySelector('#password, input[name="password"], input[type="password"]');
                if (!loginInput || !passInput) return 'NO_FORM';

                function setVal(el, val) {
                    el.focus();
                    const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
                    setter.call(el, val);
                    el.dispatchEvent(new Event('input', { bubbles: true }));
                    el.dispatchEvent(new Event('change', { bubbles: true }));
                    el.blur();
                }

                setVal(loginInput, \(loginLiteral));
                setVal(passInput, \(passLiteral));

                const btn = Array.from(document.querySelectorAll('button')).find(b =>
                    (b.innerText || '').trim().toLowerCase() === 'войти'
                ) || document.querySelector('button[type="submit"], button[data-testid="login-btn"]');
                if (btn) {
                    btn.click();
                    return 'SUBMITTED';
                }
                return 'FILLED_NO_BTN';
            })();
            """

            if let res = try? await webView.evaluateJavaScript(fillCredsJS) as? String {
                lastDebugStep = "creds:\(res)"
                if res == "SUBMITTED" {
                    didSubmitCredentials = true
                    return
                }
            }
        }

        // 5. 6-значный TOTP
        if !didSubmitTOTP {
            guard let totpCode = try? TOTPGenerator.generateCode(secret: totpSecret) else {
                finish(.failed("Не удалось сгенерировать TOTP-код"))
                return
            }
            let codeLiteral = Self.jsStringLiteral(totpCode)

            let fillTotpJS = """
            (function() {
                function setVal(el, val) {
                    el.focus();
                    const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
                    setter.call(el, val);
                    try {
                        el.dispatchEvent(new InputEvent('input', { data: val, inputType: 'insertText', bubbles: true }));
                    } catch (e) {
                        el.dispatchEvent(new Event('input', { bubbles: true }));
                    }
                    el.dispatchEvent(new Event('change', { bubbles: true }));
                }

                const code = \(codeLiteral);
                const visible = Array.from(document.querySelectorAll('input')).filter(i => {
                    if (i.type === 'hidden' || i.type === 'password' || i.disabled) return false;
                    const r = i.getBoundingClientRect();
                    return r.width > 0 && r.height > 0;
                });

                const splitInputs = visible.filter(i =>
                    i.maxLength === 1 || i.getAttribute('inputmode') === 'numeric' || i.type === 'tel'
                );
                if (splitInputs.length === 6) {
                    for (let i = 0; i < 6; i++) setVal(splitInputs[i], code[i]);
                    const btn = Array.from(document.querySelectorAll('button')).find(b => {
                        const t = (b.innerText || '').trim().toLowerCase();
                        return t.includes('продолжить') || t.includes('подтвердить') || t === 'войти';
                    });
                    if (btn && !btn.disabled) btn.click();
                    return 'TOTP_SUBMITTED';
                }

                const single = visible.find(i =>
                    i.autocomplete === 'one-time-code'
                    || (i.name || '').toLowerCase().includes('code')
                    || (i.name || '').toLowerCase().includes('totp')
                    || (i.id || '').toLowerCase().includes('code')
                    || i.getAttribute('inputmode') === 'numeric'
                    || i.type === 'tel'
                );
                if (single) {
                    setVal(single, code);
                    const btn = Array.from(document.querySelectorAll('button')).find(b => {
                        const t = (b.innerText || '').trim().toLowerCase();
                        return t.includes('продолжить') || t.includes('подтвердить') || t === 'войти';
                    }) || document.querySelector('button[type="submit"]');
                    if (btn && !btn.disabled) btn.click();
                    return 'TOTP_SUBMITTED';
                }

                return 'NO_TOTP';
            })();
            """

            if let res = try? await webView.evaluateJavaScript(fillTotpJS) as? String {
                lastDebugStep = "totp:\(res)"
                if res == "TOTP_SUBMITTED" {
                    didSubmitTOTP = true
                    return
                }
            }
        } else {
            // 6. Пропускаем всплывашки после 2FA (типа "Подключить MAX / Позже")
            let skipJS = """
            (function() {
                const els = Array.from(document.querySelectorAll('button, a'));
                const skip = els.find(el => {
                    const t = (el.innerText || '').trim().toLowerCase();
                    return t === 'пропустить' || t === 'позже' || t === 'не сейчас' || t === 'напомнить позже';
                });
                if (skip) { skip.click(); return 'SKIPPED'; }
                return 'NONE';
            })();
            """
            if let res = try? await webView.evaluateJavaScript(skipJS) as? String, res == "SKIPPED" {
                lastDebugStep = "skipped_popup"
            }
        }
    }

    private func finish(_ result: SilentAutoLoginResult) {
        pollTask?.cancel()
        pollTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil

        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil

        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }

    private static func jsStringLiteral(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }
}