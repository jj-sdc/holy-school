import SwiftUI

struct MoreTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore
    @Binding var showTOTPSetup: Bool

    @State private var showLogoutConfirm = false
    @State private var showBellEditor = false

    private var vacationDaysLeft: Int? {
        guard let target = store.vacationDate else { return nil }
        let cal = MySchoolDateHelper.calendar
        let startToday = cal.startOfDay(for: Date())
        let startTarget = cal.startOfDay(for: target)
        return cal.dateComponents([.day], from: startToday, to: startTarget).day
    }

    var body: some View {
        NavigationStack {
            List {
                // Профиль
                if let snap = viewModel.snapshot {
                    Section("Профиль") {
                        LabeledContent("Ученик", value: snap.student.fullName.isEmpty ? "—" : snap.student.fullName)
                        if let cls = snap.classes.first {
                            LabeledContent("Класс", value: cls.displayClassName)
                            if let school = cls.shortName, !school.isEmpty {
                                LabeledContent("Школа", value: school)
                            }
                        }
                        LabeledContent("Обновлено", value: snap.fetchedAt.formatted(date: .abbreviated, time: .shortened))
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
                                    .foregroundStyle(days <= 0 ? .green : .secondary)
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

                // Расписание звонков
                Section("Звонки и таймер") {
                    Picker("Режим звонков", selection: Binding(
                        get: { store.activeBellPresetId },
                        set: { store.activeBellPresetId = $0 }
                    )) {
                        ForEach(store.bellPresets) { preset in
                            Text(preset.name).tag(preset.id)
                        }
                    }

                    Toggle("Таймер по пресету звонков", isOn: Binding(
                        get: { store.useBellPresetForTimer },
                        set: { store.useBellPresetForTimer = $0 }
                    ))

                    Button {
                        showBellEditor = true
                    } label: {
                        HStack {
                            Text("Редактировать время уроков")
                            Spacer()
                            Text("\(store.activeBellPreset.slots.count) ур.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Пороги оценок
                Section("Пороги округления") {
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

                // Промпт для ИИ
                Section("Кнопка «Для ИИ» в ДЗ") {
                    TextField("Префикс промпта", text: Binding(
                        get: { store.aiPromptPrefix },
                        set: { store.aiPromptPrefix = $0 }
                    ), axis: .vertical)
                    .lineLimit(2...4)
                }

                // Безопасность и аккаунт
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

                    Button("Перезайти через Госуслуги") {
                        viewModel.needsManualLogin = true
                    }

                    Button("Выйти из аккаунта", role: .destructive) {
                        showLogoutConfirm = true
                    }
                }
            }
            .navigationTitle("Ещё")
            .sheet(isPresented: $showBellEditor) {
                BellScheduleEditorSheet(store: store)
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("Выйти и очистить кэш", role: .destructive) {
                    Task { await viewModel.logout() }
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }
}

// MARK: - Threshold Stepper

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

// MARK: - Bell Schedule Editor

private struct BellScheduleEditorSheet: View {
    @ObservedObject var store: LocalUserStore
    @Environment(\.dismiss) private var dismiss

    private var preset: BellPreset { store.activeBellPreset }

    var body: some View {
        NavigationStack {
            List {
                Section(preset.name) {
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
            .navigationTitle("Звонки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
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