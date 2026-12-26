import PhotosUI
import SwiftUI

struct MoreTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore
    @ObservedObject private var theme = ThemeManager.shared
    @Binding var showTOTPSetup: Bool

    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var cropAvatarItem: AvatarCropItem?
    @State private var showLogoutConfirm = false
    @State private var showPasscodeSetup = false
    @State private var showPasscodeOptions = false
    @State private var showAdminPanel = false
    @State private var adminTapCount = 0

    private var formattedName: String {
        LocalUserStore.formattedFullName(viewModel.snapshot?.student.fullName)
    }

    private var initialLetter: String {
        let first = LocalUserStore.firstName(from: viewModel.snapshot?.student.fullName)
        return String(first.prefix(1)).uppercased()
    }

    private var vacationDaysLeft: Int? {
        guard let target = store.vacationDate else { return nil }
        let cal = MySchoolDateHelper.calendar
        let startToday = cal.startOfDay(for: Date())
        let startTarget = cal.startOfDay(for: target)
        return cal.dateComponents([.day], from: startToday, to: startTarget).day
    }

    private var knownSubjects: [String] {
        let raw = viewModel.snapshot?.lessons.compactMap(\.subjectName) ?? []
        return Array(Set(raw))
    }

    var body: some View {
        NavigationStack {
            List {
                // Карточка профиля
                Section {
                    HStack(spacing: 14) {
                        PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                            ZStack(alignment: .bottomTrailing) {
                                if let img = store.avatarImage {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipShape(Circle())
                                } else {
                                    ZStack {
                                        Circle()
                                            .fill(theme.accentColor.opacity(0.16))
                                            .frame(width: 64, height: 64)
                                        Text(initialLetter)
                                            .font(.system(size: 26, weight: .bold, design: theme.fontDesign))
                                            .foregroundStyle(theme.accentColor)
                                    }
                                }

                                Image(systemName: "camera.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(theme.accentColor, in: Circle())
                                    .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                            }
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(formattedName)
                                .font(.system(.headline, design: theme.fontDesign, weight: .bold))

                            if let cls = viewModel.snapshot?.classes.first {
                                let school = cls.shortName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                Text(school.isEmpty ? "Класс \(cls.displayClassName)" : "\(cls.displayClassName) · \(school)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            if let snap = viewModel.snapshot {
                                Text("Обновлено: \(snap.fetchedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "ru_RU"))))")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .contextMenu {
                        if store.avatarImage != nil {
                            Button("Удалить аватарку", role: .destructive) {
                                store.removeAvatar()
                            }
                        }
                    }
                }
                .onChange(of: avatarPickerItem) { _, newItem in
                    guard let newItem else { return }
                    Task {
                        let data = try? await newItem.loadTransferable(type: Data.self)
                        avatarPickerItem = nil
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        if let data, let uiImage = UIImage(data: data) {
                            cropAvatarItem = AvatarCropItem(image: uiImage)
                        }
                    }
                }

                // Отсчёт до каникул
                Section("Отсчёт до каникул") {
                    if let days = vacationDaysLeft {
                        HStack {
                            Image(systemName: "airplane.departure")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.vacationTitle.isEmpty ? "Каникулы" : store.vacationTitle)
                                    .font(.headline)
                                Text(days > 0 ? "Осталось \(days) дн." : (days == 0 ? "Уже сегодня!" : "Уже начались"))
                                    .font(.subheadline)
                                    .foregroundStyle(days <= 0 ? Color.green : Color.secondary)
                            }
                            Spacer()
                            Button("Сброс") {
                                store.vacationDate = nil
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    }

                    TextField("Название (например, Каникулы)", text: Binding(
                        get: { store.vacationTitle },
                        set: { store.vacationTitle = $0 }
                    ))

                    DatePicker(
                        "Дата начала",
                        selection: Binding(
                            get: { store.vacationDate ?? Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date() },
                            set: { store.vacationDate = $0 }
                        ),
                        displayedComponents: .date
                    )
                }

                // Отдельные окна настроек
                Section("Настройки") {
                    NavigationLink {
                        AppearanceSettingsView(theme: theme, subjects: knownSubjects)
                    } label: {
                        SettingsRowLabel(
                            icon: "paintpalette.fill",
                            color: .pink,
                            title: "Внешка и тема",
                            subtitle: "\(theme.config.backgroundStyle.rawValue) · \(theme.config.cardStyle.rawValue)"
                        )
                    }

                    NavigationLink {
                        BellsSettingsView(store: store)
                    } label: {
                        SettingsRowLabel(
                            icon: "bell.fill",
                            color: .orange,
                            title: "Звонки и таймер",
                            subtitle: store.activeBellPreset.name
                        )
                    }

                    NavigationLink {
                        ThresholdsSettingsView(store: store)
                    } label: {
                        SettingsRowLabel(
                            icon: "chart.line.uptrend.xyaxis",
                            color: .blue,
                            title: "Пороги оценок",
                            subtitle: String(format: "5: %.2f · 4: %.2f", store.gradeThresholds.five, store.gradeThresholds.four)
                        )
                    }

                    NavigationLink {
                        AIPromptSettingsView(store: store)
                    } label: {
                        SettingsRowLabel(
                            icon: "sparkles",
                            color: .purple,
                            title: "Кнопка «Для ИИ»",
                            subtitle: "Текст промпта для ДЗ"
                        )
                    }

                    NavigationLink {
                        NotificationsSettingsView(store: store)
                    } label: {
                        SettingsRowLabel(
                            icon: "bell.badge.fill",
                            color: .red,
                            title: "Уведомления и облако",
                            subtitle: "Оценки, замены и БПЛА"
                        )
                    }

                    Toggle(isOn: Binding(
                        get: { store.newYearModeEnabled },
                        set: { store.newYearModeEnabled = $0 }
                    )) {
                        SettingsRowLabel(
                            icon: "snowflake",
                            color: .cyan,
                            title: "Новогодний режим",
                            subtitle: "Снежинки и зимний вайб"
                        )
                    }

                    Toggle(isOn: Binding(
                        get: { store.uncensoredMode },
                        set: { store.uncensoredMode = $0 }
                    )) {
                        SettingsRowLabel(
                            icon: "flame.fill",
                            color: .indigo,
                            title: "Без цензуры",
                            subtitle: "Дерзкие приветствия и тексты"
                        )
                    }
                }

                // Безопасность и сессия
                Section("Безопасность и сессия") {
                    Toggle(
                        BiometricAuthManager.shared.biometryDisplayName + " на вход",
                        isOn: Binding(
                            get: { viewModel.faceIDEnabled },
                            set: { newValue in
                                if newValue {
                                    viewModel.faceIDEnabled = true
                                } else {
                                    Task {
                                        if await viewModel.verifyOwner(reason: "Отключить биометрию") {
                                            viewModel.faceIDEnabled = false
                                        }
                                    }
                                }
                            }
                        )
                    )

                    Button {
                        if store.isPasscodeEnabled {
                            Task {
                                if await viewModel.verifyOwner(reason: "Изменить или отключить код-пароль") {
                                    showPasscodeOptions = true
                                }
                            }
                        } else {
                            showPasscodeSetup = true
                        }
                    } label: {
                        HStack {
                            Text("Код-пароль")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(store.isPasscodeEnabled ? "Включён" : "Выкл.")
                                .foregroundStyle(store.isPasscodeEnabled ? Color.green : Color.secondary)
                        }
                    }

                    Button {
                        viewModel.needsManualLogin = false
                        if viewModel.hasTOTPConfig {
                            Task {
                                if await viewModel.verifyOwner(reason: "Открыть настройки TOTP") {
                                    showTOTPSetup = true
                                }
                            }
                        } else {
                            showTOTPSetup = true
                        }
                    } label: {
                        HStack {
                            Text("Тихий авто-вход (TOTP)")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(viewModel.hasTOTPConfig ? "Включён" : "Настроить")
                                .foregroundStyle(viewModel.hasTOTPConfig ? Color.green : Color.secondary)
                        }
                    }

                    Button("Перезайти через Госуслуги") {
                        showTOTPSetup = false
                        viewModel.needsManualLogin = true
                    }

                    Button("Выйти из аккаунта", role: .destructive) {
                        showLogoutConfirm = true
                    }
                }

                // Скрытый вход в админку: 5 тапов по версии
                Section {
                    HStack {
                        Spacer()
                        Text("holy diary · v0.2.0\(store.adminPreviewClass.map { " · Превью \($0)" } ?? "")")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .onTapGesture {
                                adminTapCount += 1
                                if adminTapCount >= 5 {
                                    adminTapCount = 0
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    showAdminPanel = true
                                }
                            }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 96, for: .scrollContent)
            .navigationTitle("Ещё")
            .sheet(isPresented: $showPasscodeSetup) {
                PasscodeSetupSheet(store: store)
            }
            .sheet(isPresented: $showAdminPanel) {
                AdminPanelView(store: store)
            }
            .fullScreenCover(item: $cropAvatarItem) { item in
                AvatarCropperView(image: item.image) { croppedData in
                    store.saveAvatar(croppedData)
                }
            }
            .confirmationDialog("Код-пароль", isPresented: $showPasscodeOptions, titleVisibility: .visible) {
                Button("Сменить код-пароль") {
                    showPasscodeSetup = true
                }
                Button("Отключить код-пароль", role: .destructive) {
                    store.clearPasscode()
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("Выйти (удалить сессию и TOTP)", role: .destructive) {
                    Task { await viewModel.logout() }
                }
                Button("Снести вообще все данные", role: .destructive) {
                    Task { await viewModel.wipeAllData() }
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }
}

// MARK: - Settings Row Icon Label

private struct SettingsRowLabel: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Separate Settings Screens

private struct BellsSettingsView: View {
    @ObservedObject var store: LocalUserStore

    private var preset: BellPreset { store.activeBellPreset }

    var body: some View {
        List {
            Section("Режим") {
                Picker("Пресет звонков", selection: Binding(
                    get: { store.activeBellPresetId },
                    set: { store.activeBellPresetId = $0 }
                )) {
                    ForEach(store.bellPresets) { item in
                        Text(item.name).tag(item.id)
                    }
                }

                Toggle("Таймер по пресету звонков", isOn: Binding(
                    get: { store.useBellPresetForTimer },
                    set: { store.useBellPresetForTimer = $0 }
                ))
            }

            Section("Время уроков · \(preset.name)") {
                ForEach(preset.slots) { slot in
                    BellSlotRow(slot: slot) { updated in
                        store.updateBellSlot(updated, in: preset.id)
                    }
                }
            }

            Section {
                Button("Сбросить звонки по умолчанию", role: .destructive) {
                    store.resetBellPresets()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .navigationTitle("Звонки и таймер")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ThresholdsSettingsView: View {
    @ObservedObject var store: LocalUserStore

    var body: some View {
        List {
            Section(footer: Text("Эти пороги используются для расцветки среднего балла и расчётов в калькуляторе оценок.")) {
                ThresholdStepperRow(
                    title: "На «5» от",
                    color: .green,
                    value: Binding(
                        get: { store.gradeThresholds.five },
                        set: {
                            var t = store.gradeThresholds
                            t.five = $0
                            store.gradeThresholds = t
                        }
                    ),
                    range: 4.1...4.95
                )

                ThresholdStepperRow(
                    title: "На «4» от",
                    color: .blue,
                    value: Binding(
                        get: { store.gradeThresholds.four },
                        set: {
                            var t = store.gradeThresholds
                            t.four = $0
                            store.gradeThresholds = t
                        }
                    ),
                    range: 3.1...4.0
                )

                ThresholdStepperRow(
                    title: "На «3» от",
                    color: .orange,
                    value: Binding(
                        get: { store.gradeThresholds.three },
                        set: {
                            var t = store.gradeThresholds
                            t.three = $0
                            store.gradeThresholds = t
                        }
                    ),
                    range: 2.1...3.0
                )
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .navigationTitle("Пороги оценок")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AIPromptSettingsView: View {
    @ObservedObject var store: LocalUserStore

    var body: some View {
        List {
            Section(
                header: Text("Префикс промпта"),
                footer: Text("Этот текст автоматически добавляется перед предметом и заданием при нажатии кнопки «Для ИИ».")
            ) {
                TextField("Текст промпта...", text: Binding(
                    get: { store.aiPromptPrefix },
                    set: { store.aiPromptPrefix = $0 }
                ), axis: .vertical)
                .lineLimit(3...6)
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .navigationTitle("Кнопка «Для ИИ»")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Helpers

private struct ThresholdStepperRow: View {
    let title: String
    let color: Color
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        Stepper(value: $value, in: range, step: 0.05) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f", value))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(color)
            }
        }
    }
}

private struct BellSlotRow: View {
    let slot: BellSlot
    let onUpdate: (BellSlot) -> Void

    private var startBinding: Binding<Date> {
        Binding(
            get: { makeDate(hour: slot.startHour, minute: slot.startMinute) },
            set: { newDate in
                let comps = MySchoolDateHelper.calendar.dateComponents([.hour, .minute], from: newDate)
                var updated = slot
                updated.startHour = comps.hour ?? slot.startHour
                updated.startMinute = comps.minute ?? slot.startMinute
                onUpdate(updated)
            }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { makeDate(hour: slot.endHour, minute: slot.endMinute) },
            set: { newDate in
                let comps = MySchoolDateHelper.calendar.dateComponents([.hour, .minute], from: newDate)
                var updated = slot
                updated.endHour = comps.hour ?? slot.endHour
                updated.endMinute = comps.minute ?? slot.endMinute
                onUpdate(updated)
            }
        )
    }

    var body: some View {
        HStack {
            Text("\(slot.number)-й")
                .font(.subheadline.bold())
                .frame(width: 36, alignment: .leading)

            Spacer()

            DatePicker("", selection: startBinding, displayedComponents: .hourAndMinute)
                .labelsHidden()

            Text("–")
                .foregroundStyle(.secondary)

            DatePicker("", selection: endBinding, displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
    }

    private func makeDate(hour: Int, minute: Int) -> Date {
        var comps = MySchoolDateHelper.calendar.dateComponents([.year, .month, .day], from: Date())
        comps.hour = hour
        comps.minute = minute
        return MySchoolDateHelper.calendar.date(from: comps) ?? Date()
    }
}