import SwiftUI
import UIKit

struct RootView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject private var store = LocalUserStore.shared
    @ObservedObject private var theme = ThemeManager.shared
    @ObservedObject private var notifications = NotificationManager.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: Int = 0
    @State private var cachedHomeworkBadge: Int = 0
    @State private var lastFiveCount: Int? = nil
    @State private var showConfetti = false
    @State private var confettiTriggerId = UUID()
    @State private var showTOTPSetup = false
    @State private var showWelcomeSplash = false
    @State private var welcomePending = true
    @State private var wasInBackground = false
    @State private var welcomeDismissTask: Task<Void, Never>?

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private var shouldShowPrivacyCurtain: Bool {
        scenePhase != .active
            && viewModel.isAuthenticated
            && !viewModel.isLocked
            && (viewModel.faceIDEnabled || store.isPasscodeEnabled)
    }

    var body: some View {
        ZStack {
            AppThemeBackgroundView(theme: theme)

            if store.newYearModeEnabled {
                SnowfallOverlayView(density: 24)
                    .ignoresSafeArea(edges: .bottom)
            }

            if viewModel.isAuthenticated {
                ZStack {
                    DiaryTabView(
                        viewModel: viewModel,
                        store: store,
                        onAvatarTap: {
                            selectedTab = 3
                        }
                    )
                    .tabPageStyle(isActive: selectedTab == 0)

                    HomeworkTabView(viewModel: viewModel, store: store)
                        .tabPageStyle(isActive: selectedTab == 1)

                    GradesTabView(viewModel: viewModel, store: store)
                        .tabPageStyle(isActive: selectedTab == 2)

                    MoreTabView(
                        viewModel: viewModel,
                        store: store,
                        showTOTPSetup: $showTOTPSetup
                    )
                    .tabPageStyle(isActive: selectedTab == 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .bottom)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    AdaptiveTabBar(
                        selectedTab: $selectedTab,
                        homeworkBadge: cachedHomeworkBadge,
                        theme: theme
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
                LoginLandingView(viewModel: viewModel, isUncensored: store.uncensoredMode)
            }

            if showConfetti {
                ConfettiBurstOverlay(seedId: confettiTriggerId)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .zIndex(15)
            }

            if showWelcomeSplash && !viewModel.isLocked {
                WelcomeGreetingOverlay(
                    firstName: LocalUserStore.firstName(from: viewModel.snapshot?.student.fullName),
                    hasRecentTwo: DiaryAnalyticsEngine.hasRecentTwo(in: viewModel.snapshot),
                    isNewYearMode: store.newYearModeEnabled,
                    isUncensored: store.uncensoredMode
                ) {
                    dismissWelcome()
                }
                .transition(.opacity)
                .zIndex(10)
            }

            // Шторка в App Switcher, чтобы оценки не светились при сворачивании
            if shouldShowPrivacyCurtain {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .zIndex(19)
            }

            if viewModel.isLocked {
                AppLockOverlayView(viewModel: viewModel, store: store)
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .tint(theme.accentColor)
        .sheet(isPresented: $viewModel.needsManualLogin) {
            WebLoginSheetView(viewModel: viewModel, isUncensored: store.uncensoredMode)
        }
        .sheet(isPresented: $showTOTPSetup) {
            TOTPSetupSheetView(viewModel: viewModel, isUncensored: store.uncensoredMode)
        }
        .onAppear {
            recomputeBadge()
            lastFiveCount = currentFiveMarksCount()
            triggerWelcomeIfReady()
        }
        .onChange(of: viewModel.snapshot?.fetchedAt) { _, _ in
            recomputeBadge()
            checkNewFivesForConfetti()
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
                triggerWelcomeIfReady()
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

    private func currentFiveMarksCount() -> Int {
        viewModel.snapshot?.marks.filter { $0.numericValue == 5 }.count ?? 0
    }

    private func checkNewFivesForConfetti() {
        let count = currentFiveMarksCount()
        defer { lastFiveCount = count }
        guard theme.config.confettiOnFive, let prev = lastFiveCount, count > prev else { return }
        confettiTriggerId = UUID()
        showConfetti = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            showConfetti = false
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
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                dismissWelcome()
            }
        }
    }

    private func dismissWelcome() {
        welcomeDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.22)) {
            showWelcomeSplash = false
        }
    }
}

private extension View {
    func tabPageStyle(isActive: Bool) -> some View {
        self
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 1 : 0)
            .animation(.easeOut(duration: 0.16), value: isActive)
    }
}

// MARK: - Adaptive Tab Bar (Pill / Classic)

private struct AdaptiveTabBar: View {
    @Binding var selectedTab: Int
    let homeworkBadge: Int
    @ObservedObject var theme: ThemeManager
    @Namespace private var tabHighlight

    private let items: [(tag: Int, title: String, icon: String)] = [
        (0, "Дневник", "calendar"),
        (1, "Домашка", "checklist"),
        (2, "Оценки", "chart.bar.fill"),
        (3, "Ещё", "ellipsis.circle.fill")
    ]

    var body: some View {
        let isClassic = theme.config.tabBarStyle == .classic

        HStack(spacing: 4) {
            ForEach(items, id: \.tag) { item in
                let isSelected = selectedTab == item.tag

                Button {
                    guard selectedTab != item.tag else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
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
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium, design: theme.fontDesign))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? theme.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, isClassic ? 7 : 8)
                    .background {
                        if isSelected && !isClassic {
                            Capsule()
                                .fill(theme.accentColor.opacity(0.14))
                                .matchedGeometryEffect(id: "ACTIVE_TAB_PILL", in: tabHighlight)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, isClassic ? 4 : 6)
        .background {
            if isClassic {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
            }
        }
        .overlay(alignment: .top) {
            if isClassic {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 0.5)
            }
        }
        .overlay {
            if !isClassic {
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
        }
        .shadow(color: isClassic ? .clear : Color.black.opacity(0.09), radius: 14, y: 5)
        .padding(.horizontal, isClassic ? 0 : 18)
        .padding(.bottom, isClassic ? 0 : 6)
    }
}

// MARK: - Confetti Overlay

private struct ConfettiBurstOverlay: View {
    let seedId: UUID
    @State private var startDate = Date()

    private let colors: [Color] = [.green, .yellow, .blue, .pink, .orange, .purple, .mint]

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(startDate)
            Canvas { ctx, size in
                guard elapsed >= 0, elapsed <= 2.4 else { return }
                let progress = elapsed / 2.4
                let opacity = max(0, 1.0 - max(0, (progress - 0.65) / 0.35))

                for i in 0..<42 {
                    let s = Double((i * 73 + seedId.hashValue) & 0x7FFF)
                    let xNorm = (s.truncatingRemainder(dividingBy: 1000)) / 1000.0
                    let speed = 0.6 + ((s / 17.0).truncatingRemainder(dividingBy: 100)) / 100.0
                    let sway = sin(elapsed * 4.0 + Double(i)) * 22.0
                    let x = xNorm * size.width + sway
                    let y = -20 + elapsed * (260 * speed) + 120 * elapsed * elapsed * 0.25
                    let w: CGFloat = (i % 2 == 0) ? 9 : 6
                    let h: CGFloat = (i % 3 == 0) ? 5 : 9

                    var copy = ctx
                    copy.opacity = opacity
                    copy.translateBy(x: x, y: y)
                    copy.rotate(by: .radians(elapsed * (3.0 + Double(i % 4))))
                    let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
                    copy.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(colors[i % colors.count]))
                }
            }
        }
        .onAppear { startDate = Date() }
    }
}

// MARK: - Login Landing

private struct LoginLandingView: View {
    @ObservedObject var viewModel: AppViewModel
    let isUncensored: Bool

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "book.closed.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("holy diary")
                    .font(.largeTitle.bold())
                Text(
                    isUncensored
                    ? "Потому что ориг «Моя школа» — ебучий симулятор крутилки. Твои куки лежат строго в Keychain на айфоне."
                    : "Быстрый клиент для «Моей школы». Куки и кэш шифруются и хранятся строго на устройстве."
                )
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
                viewModel.loginWithMesh = false
                viewModel.needsManualLogin = true
            } label: {
                Text(isUncensored ? "Войди бля в Госуслуги" : "Войти через Госуслуги")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)

            Button {
                viewModel.loginWithMesh = true
                viewModel.needsManualLogin = true
            } label: {
                Text("Войти через МЭШ (mos.ru)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
    }
}

// MARK: - WebView Login Sheet

private struct WebLoginSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    let isUncensored: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var webStatus = "Подключаюсь к Госуслугам..."

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(webStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemBackground))

                if viewModel.loginWithMesh {
                    MeshLoginWebView(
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
                } else {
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
            }
            .navigationTitle(
                viewModel.loginWithMesh
                ? "Вход в МЭШ"
                : (isUncensored ? "Вход (терпим)" : "Вход через Госуслуги")
            )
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

// MARK: - TOTP Auto-Login Setup Sheet (с QR-сканером и скрытым ключом)

private struct TOTPSetupSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    let isUncensored: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var login: String = KeychainManager.shared.loadString(for: .gosuslugiLogin) ?? ""
    @State private var password: String = KeychainManager.shared.loadString(for: .gosuslugiPassword) ?? ""
    @State private var secret: String = KeychainManager.shared.loadString(for: .totpSecret) ?? ""
    @State private var revealSecret = false
    @State private var showQRScanner = false
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    footer: Text(
                        isUncensored
                        ? "Строго в Keychain. Чтобы эта контора больше не выкидывала тебя посреди урока."
                        : "Данные хранятся строго в Keychain устройства и используются только для автоматического обновления сессии Госуслуг."
                    )
                ) {
                    TextField("Логин Госуслуг (телефон/почта)", text: $login)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Пароль Госуслуг", text: $password)

                    HStack {
                        if revealSecret {
                            TextField("Base32 TOTP-ключ или otpauth://", text: $secret)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Base32 TOTP-ключ или otpauth://", text: $secret)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                        }

                        Button {
                            revealSecret.toggle()
                        } label: {
                            Image(systemName: revealSecret ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        showQRScanner = true
                    } label: {
                        Label("Сканировать QR (камера или скрин)", systemImage: "qrcode.viewfinder")
                            .fontWeight(.semibold)
                    }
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
                                        .font(.subheadline.monospacedDigit())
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
            .sheet(isPresented: $showQRScanner) {
                TOTPQRScannerView { scanned in
                    secret = scanned
                }
            }
        }
    }
}