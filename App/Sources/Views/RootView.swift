import SwiftUI

struct RootView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showTOTPSetup = false

    var body: some View {
        ZStack {
            if viewModel.isAuthenticated {
                Stage1DashboardView(
                    viewModel: viewModel,
                    showTOTPSetup: $showTOTPSetup
                )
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
    @State private var webStatus = "Откройся и войди в Госуслуги"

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

// MARK: - Stage 1 Diagnostic Dashboard

private struct Stage1DashboardView: View {
    @ObservedObject var viewModel: AppViewModel
    @Binding var showTOTPSetup: Bool

    var body: some View {
        NavigationStack {
            List {
                if let status = viewModel.statusMessage {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(status)
                                .font(.subheadline)
                        }
                    }
                }

                if let error = viewModel.errorMessage {
                    Section("Статус") {
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                if let snap = viewModel.snapshot {
                    Section("Профиль (Этап 1 — тест API)") {
                        LabeledContent("Ученик", value: snap.student.fullName.isEmpty ? "—" : snap.student.fullName)
                        if let firstClass = snap.classes.first {
                            LabeledContent("Класс", value: firstClass.displayClassName)
                        }
                        LabeledContent("Учебный год", value: snap.currentYear)
                        LabeledContent("Обновлено", value: snap.fetchedAt.formatted(date: .abbreviated, time: .shortened))
                    }

                    Section("Загружено с сервера") {
                        LabeledContent("Уроков", value: "\(snap.lessons.count)")
                        LabeledContent("Домашних заданий", value: "\(snap.homeworks.count)")
                        LabeledContent("Оценок", value: "\(snap.marks.count)")
                        LabeledContent("Статусов ДЗ", value: "\(snap.homeworkStatuses.count)")
                    }

                    if !snap.lessons.isEmpty {
                        Section("Пример уроков (первые 5)") {
                            ForEach(sortedPreviewLessons(snap.lessons), id: \.stableId) { lesson in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(lesson.subjectName ?? "Без названия")
                                            .font(.headline)
                                        if let teacher = lesson.formattedTeacherName {
                                            Text(teacher)
                                                .font(.caption)
                                                .italic()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    HStack(spacing: 12) {
                                        if let start = lesson.startDatetime {
                                            Text(start)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let room = lesson.room, !room.isEmpty {
                                            Text("каб. \(room)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if lesson.isCancelled {
                                            Text("ОТМЕНЁН")
                                                .font(.caption2.bold())
                                                .foregroundStyle(.red)
                                        }
                                        if lesson.isSkipped {
                                            Text("Н")
                                                .font(.caption2.bold())
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }

                    if !snap.marks.isEmpty {
                        Section("Последние оценки (первые 5)") {
                            ForEach(sortedPreviewMarks(snap.marks), id: \.stableId) { mark in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(mark.subjectName ?? "Предмет")
                                            .font(.subheadline.weight(.medium))
                                        Text(mark.workTypeDescription ?? mark.markDate ?? "")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(mark.markValue1?.value ?? "?")
                                        .font(.title3.bold())
                                }
                            }
                        }
                    }
                } else {
                    Section {
                        Text("Данных пока нет. Потяни вниз для обновления.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Безопасность и сессия") {
                    Toggle(
                        BiometricAuthManager.shared.biometryDisplayName + " на вход",
                        isOn: $viewModel.faceIDEnabled
                    )

                    Button {
                        showTOTPSetup = true
                    } label: {
                        HStack {
                            Text("Тихий авто-вход (TOTP)")
                            Spacer()
                            Text(viewModel.hasTOTPConfig ? "Включён" : "Настроить")
                                .foregroundStyle(viewModel.hasTOTPConfig ? .green : .secondary)
                        }
                    }

                    Button("Перезайти через WebView") {
                        viewModel.needsManualLogin = true
                    }

                    Button("Выйти из аккаунта", role: .destructive) {
                        Task { await viewModel.logout() }
                    }
                }
            }
            .navigationTitle("holy diary")
            .refreshable {
                await viewModel.refreshData()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await viewModel.refreshData() }
                    } label: {
                        if viewModel.isLoading {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(viewModel.isLoading)
                }
            }
        }
    }

    private func sortedPreviewLessons(_ lessons: [LessonDTO]) -> [LessonDTO] {
        let sorted = lessons.sorted { ($0.startDatetime ?? "") > ($1.startDatetime ?? "") }
        return Array(sorted.prefix(5))
    }

    private func sortedPreviewMarks(_ marks: [MarkDTO]) -> [MarkDTO] {
        let sorted = marks.sorted { ($0.markDate ?? "") > ($1.markDate ?? "") }
        return Array(sorted.prefix(5))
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