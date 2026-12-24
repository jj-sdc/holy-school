import SwiftUI

struct RootView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject private var store: LocalUserStore
    @State private var showTOTPSetup = false

    init(viewModel: AppViewModel, store: LocalUserStore = .shared) {
        self.viewModel = viewModel
        self.store = store
    }

    private var activeHomeworkBadge: Int {
        DiaryAnalyticsEngine.allHomeworks(in: viewModel.snapshot, store: store)
            .filter { !$0.isCompleted && !$0.isOverdue }
            .count
    }

    var body: some View {
        ZStack {
            if viewModel.isAuthenticated {
                TabView {
                    DiaryTabView(viewModel: viewModel, store: store)
                        .tabItem {
                            Label("Дневник", systemImage: "calendar")
                        }

                    HomeworkTabView(viewModel: viewModel, store: store)
                        .tabItem {
                            Label("Домашка", systemImage: "checklist")
                        }
                        .badge(activeHomeworkBadge > 0 ? activeHomeworkBadge : 0)

                    GradesTabView(viewModel: viewModel, store: store)
                        .tabItem {
                            Label("Оценки", systemImage: "chart.bar.fill")
                        }

                    MoreTabView(
                        viewModel: viewModel,
                        store: store,
                        showTOTPSetup: $showTOTPSetup
                    )
                    .tabItem {
                        Label("Ещё", systemImage: "ellipsis.circle.fill")
                    }
                }
            } else {
                LoginLandingView(viewModel: viewModel)
            }

            if viewModel.isLocked {
                BiometricLockOverlay(viewModel: viewModel)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $viewModel.needsManualLogin) {
            WebLoginSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $showTOTPSetup) {
            TOTPSetupSheetView(viewModel: viewModel)
        }
        .task {
            await viewModel.bootstrap()
        }
    }
}

// MARK: - Login Landing

private struct LoginLandingView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "book.closed.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("holy diary")
                    .font(.largeTitle.bold())
                Text("Твои данные и куки хранятся строго локально в Keychain на айфоне.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Spacer()

            Button {
                viewModel.needsManualLogin = true
            } label: {
                Text("Войти через Госуслуги")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
    }
}

// MARK: - WebView Login Sheet

private struct WebLoginSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var webStatus = "Войди в Госуслуги"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(webStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemBackground))

                GosuslugiLoginWebView(
                    onAuthenticated: {
                        Task {
                            await viewModel.handleWebLoginSuccess()
                            dismiss()
                        }
                    },
                    onStatusChange: { status in
                        webStatus = status
                    }
                )
            }
            .navigationTitle("Вход в Госуслуги")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Face ID Lock Overlay

private struct BiometricLockOverlay: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)

                Text("holy diary заблокирован")
                    .font(.title2.bold())

                Button("Разблокировать") {
                    Task { await viewModel.unlockWithBiometrics() }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }
}

// MARK: - TOTP Auto-Login Setup Sheet

private struct TOTPSetupSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var login: String = KeychainManager.shared.loadString(for: .gosuslugiLogin) ?? ""
    @State private var password: String = KeychainManager.shared.loadString(for: .gosuslugiPassword) ?? ""
    @State private var secret: String = KeychainManager.shared.loadString(for: .totpSecret) ?? ""
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text("Всё хранится только в iOS Keychain на этом устройстве и используется для автообновления сессии при 401.")) {
                    TextField("Логин Госуслуг (телефон/почта)", text: $login)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Пароль Госуслуг", text: $password)

                    TextField("Base32 TOTP-ключ или otpauth://", text: $secret)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }

                if !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("Проверка кода 2FA") {
                        TimelineView(.periodic(from: .now, by: 1.0)) { context in
                            if let code = try? TOTPGenerator.generateCode(secret: secret, date: context.date) {
                                let left = TOTPGenerator.secondsRemaining(at: context.date)
                                HStack {
                                    Text(code)
                                        .font(.title2.monospacedDigit().bold())
                                    Spacer()
                                    Text("\(left) сек")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Некорректный Base32-ключ")
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }

                if let localError {
                    Section {
                        Text(localError)
                            .foregroundStyle(.red)
                    }
                }

                if viewModel.hasTOTPConfig {
                    Section {
                        Button("Удалить сохранённые данные авто-входа", role: .destructive) {
                            viewModel.clearAutoLoginCredentials()
                            login = ""
                            password = ""
                            secret = ""
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("TOTP авто-вход")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        do {
                            try viewModel.saveAutoLoginCredentials(
                                login: login,
                                password: password,
                                totpSecret: secret
                            )
                            dismiss()
                        } catch {
                            localError = error.localizedDescription
                        }
                    }
                    .disabled(login.isEmpty || password.isEmpty || secret.isEmpty)
                }
            }
        }
    }
}