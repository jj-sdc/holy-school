import SwiftUI
import UIKit

struct RootView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject private var store: LocalUserStore
    @ObservedObject private var notifications = NotificationManager.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: Int = 0
    @State private var cachedHomeworkBadge: Int = 0
    @State private var showTOTPSetup = false
    @State private var showWelcomeSplash = false
    @State private var welcomePending = true
    @State private var wasInBackground = false
    @State private var welcomeDismissTask: Task<Void, Never>?

    init(viewModel: AppViewModel, store: LocalUserStore = .shared) {
        self.viewModel = viewModel
        self.store = store
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            if store.newYearModeEnabled {
                SnowfallOverlayView(density: 28)
                    .ignoresSafeArea(edges: .bottom)
            }

            if viewModel.isAuthenticated {
                ZStack {
                    DiaryTabView(
                        viewModel: viewModel,
                        store: store,
                        onAvatarTap: {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                                selectedTab = 3
                            }
                        }
                    )
                    .tabPageStyle(isActive: selectedTab == 0, delta: 0 - selectedTab)

                    HomeworkTabView(viewModel: viewModel, store: store)
                        .tabPageStyle(isActive: selectedTab == 1, delta: 1 - selectedTab)

                    GradesTabView(viewModel: viewModel, store: store)
                        .tabPageStyle(isActive: selectedTab == 2, delta: 2 - selectedTab)

                    MoreTabView(
                        viewModel: viewModel,
                        store: store,
                        showTOTPSetup: $showTOTPSetup
                    )
                    .tabPageStyle(isActive: selectedTab == 3, delta: 3 - selectedTab)
                }
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: selectedTab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .bottom)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    FloatingTabBar(
                        selectedTab: $selectedTab,
                        homeworkBadge: cachedHomeworkBadge
                    )
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let uav = notifications.activeUAVAlert {
                        UAVAlertBanner(event: uav) {
                            withAnimation(.snappy) {
                                notifications.activeUAVAlert = nil
                            }
                        }
                    }
                }
            } else {
                LoginLandingView(viewModel: viewModel)
            }

            if showWelcomeSplash && !viewModel.isLocked {
                WelcomeGreetingOverlay(
                    firstName: LocalUserStore.firstName(from: viewModel.snapshot?.student.fullName),
                    hasRecentTwo: DiaryAnalyticsEngine.hasRecentTwo(in: viewModel.snapshot),
                    isNewYearMode: store.newYearModeEnabled
                ) {
                    dismissWelcome()
                }
                .transition(.opacity)
                .zIndex(10)
            }

            if viewModel.isLocked {
                AppLockOverlayView(viewModel: viewModel, store: store)
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .sheet(isPresented: $viewModel.needsManualLogin) {
            WebLoginSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $showTOTPSetup) {
            TOTPSetupSheetView(viewModel: viewModel)
        }
        .onAppear {
            recomputeBadge()
            triggerWelcomeIfReady()
        }
        .onChange(of: viewModel.snapshot?.fetchedAt) { _, _ in
            recomputeBadge()
        }
        .onReceive(store.objectWillChange) { _ in
            Task { @MainActor in
                recomputeBadge()
            }
        }
        .environment(\.locale, Locale(identifier: "ru_RU"))
        .task {
            await viewModel.bootstrap()
        }
        .onChange(of: viewModel.isLocked) { _, locked in
            if !locked {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    triggerWelcomeIfReady()
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                wasInBackground = true
                showWelcomeSplash = false
                viewModel.lockImmediatelyIfNeeded()
            } else if newPhase == .active && wasInBackground {
                wasInBackground = false
                Task { await NotificationManager.shared.syncCloudEvents(store: store) }
                if viewModel.isLocked {
                    Task { await viewModel.handleReturnFromBackground() }
                }
            }
        }
    }

    private func recomputeBadge() {
        cachedHomeworkBadge = DiaryAnalyticsEngine.allHomeworks(in: viewModel.snapshot, store: store)
            .filter { !$0.isCompleted && !$0.isOverdue }
            .count
    }

    private func triggerWelcomeIfReady() {
        guard viewModel.isAuthenticated, !viewModel.isLocked, welcomePending else { return }
        welcomePending = false
        showWelcomeSplash = true

        welcomeDismissTask?.cancel()
        welcomeDismissTask = Task {
            try? await Task.sleep(nanoseconds: 2_100_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                dismissWelcome()
            }
        }
    }

    private func dismissWelcome() {
        welcomeDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.28)) {
            showWelcomeSplash = false
        }
    }
}

private extension View {
    func tabPageStyle(isActive: Bool, delta: Int) -> some View {
        self
            .opacity(isActive ? 1 : 0)
            .scaleEffect(isActive ? 1.0 : 0.97)
            .offset(x: isActive ? 0 : (delta < 0 ? -24 : 24))
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 1 : 0)
    }
}

// MARK: - Floating Glass Tab Bar

private struct FloatingTabBar: View {
    @Binding var selectedTab: Int
    let homeworkBadge: Int
    @Namespace private var tabHighlight

    private let items: [(tag: Int, title: String, icon: String)] = [
        (0, "Дневник", "calendar"),
        (1, "Домашка", "checklist"),
        (2, "Оценки", "chart.bar.fill"),
        (3, "Ещё", "ellipsis.circle.fill")
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.tag) { item in
                let isSelected = selectedTab == item.tag

                Button {
                    guard selectedTab != item.tag else { return }
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                        selectedTab = item.tag
                    }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: item.icon)
                                .font(.system(size: 18, weight: .semibold))
                                .frame(height: 20)

                            if item.tag == 1 && homeworkBadge > 0 {
                                Text(homeworkBadge > 99 ? "99" : "\(homeworkBadge)")
                                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.red, in: Capsule())
                                    .offset(x: 11, y: -5)
                            }
                        }

                        Text(item.title)
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.13))
                                .matchedGeometryEffect(id: "ACTIVE_TAB_PILL", in: tabHighlight)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.09), radius: 14, y: 5)
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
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