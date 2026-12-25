import SwiftUI
import WebKit

struct MeshLoginWebView: UIViewRepresentable {
    let onAuthenticated: () -> Void
    let onStatusChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onAuthenticated: onAuthenticated, onStatusChange: onStatusChange)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        if let url = URL(string: "https://school.mos.ru/?backUrl=https%3A%2F%2Fschool.mos.ru%2Fdiary%2Fschedules%2Fschedule") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onAuthenticated: () -> Void
        private let onStatusChange: (String) -> Void
        private var finished = false

        init(onAuthenticated: @escaping () -> Void, onStatusChange: @escaping (String) -> Void) {
            self.onAuthenticated = onAuthenticated
            self.onStatusChange = onStatusChange
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished else { return }
            let urlStr = webView.url?.absoluteString ?? ""
            if urlStr.contains("login.mos.ru") {
                onStatusChange("Войди в аккаунт mos.ru...")
            } else {
                onStatusChange("Проверяю токен МЭШ...")
            }
            checkMeshToken(in: webView)
        }

        private func checkMeshToken(in webView: WKWebView) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.finished else { return }
                if let tokenCookie = cookies.first(where: {
                    ($0.name == "aupd_token" || $0.name == "auth_token") && !$0.value.isEmpty
                }) {
                    self.finished = true
                    try? KeychainManager.shared.saveString(tokenCookie.value, for: .meshToken)
                    try? KeychainManager.shared.saveString("mesh", for: .diaryProvider)
                    try? KeychainManager.shared.saveCookies(cookies)
                    DispatchQueue.main.async {
                        self.onStatusChange("Токен МЭШ получен!")
                        self.onAuthenticated()
                    }
                }
            }
        }
    }
}