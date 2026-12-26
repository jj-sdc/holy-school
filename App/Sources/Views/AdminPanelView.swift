import SwiftUI

struct AdminPanelView: View {
    @ObservedObject var store: LocalUserStore
    @ObservedObject private var admin = SupabaseAdminManager.shared
    @ObservedObject private var logger = AppLogger.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSection = 0
    @State private var email = ""
    @State private var password = ""
    @State private var copiedLogs = false

    // Форма замены
    @State private var eventType = "lesson_replace"
    @State private var targetClass = "9Б"
    @State private var targetDate = Date()
    @State private var subjectName = ""
    @State private var newRoom = ""
    @State private var commentBody = ""

    private var classOptions: [String] {
        let base = ["ALL", "9А", "9Б", "9В", "9Г", "9Д", "9Е", "9Ж", "9З", "9И", "9К"]
        let extra = store.availableCloudClasses.filter { !base.contains($0) }
        return base + extra
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Раздел", selection: $selectedSection) {
                    Text("Управление").tag(0)
                    Text("Логи (\(logger.entries.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                if selectedSection == 0 {
                    adminControlsList
                } else {
                    logsView
                }
            }
            .navigationTitle("Админка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task {
                if admin.isSignedIn {
                    await admin.loadAllActiveEvents(store: store)
                }
            }
        }
    }

    private var adminControlsList: some View {
        List {
            if !admin.isSignedIn {
                Section(
                    header: Text("Вход администратора"),
                    footer: Text("Используй логин и пароль админ-аккаунта из Supabase Auth.")
                ) {
                    TextField("Email", text: $email)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)

                    SecureField("Пароль", text: $password)

                    Button {
                        Task {
                            _ = await admin.signIn(email: email, password: password, store: store)
                        }
                    } label: {
                        HStack {
                            Text("Войти")
                            Spacer()
                            if admin.isBusy { ProgressView() }
                        }
                    }
                    .disabled(email.isEmpty || password.isEmpty || admin.isBusy)
                }
            } else {
                Section(
                    header: Text("Превью класса (тест)"),
                    footer: Text("Переключает кабинеты и замены под выбранный класс. В Дневнике появится плашка превью.")
                ) {
                    Picker("Класс для превью", selection: Binding(
                        get: { store.adminPreviewClass ?? "" },
                        set: { newVal in
                            store.adminPreviewClass = newVal.isEmpty ? nil : newVal
                            Task { await NotificationManager.shared.syncCloudEvents(store: store) }
                        }
                    )) {
                        Text("Мой класс (\(store.detectedClassName.isEmpty ? "авто" : store.detectedClassName))").tag("")
                        ForEach(classOptions.filter { $0 != "ALL" }, id: \.self) { cls in
                            Text(cls).tag(cls)
                        }
                    }
                }

                Section("Новая замена / отмена") {
                    Picker("Тип", selection: $eventType) {
                        Text("Замена урока").tag("lesson_replace")
                        Text("Отмена урока").tag("lesson_cancel")
                        Text("Смена кабинета").tag("room_change")
                    }

                    Picker("Класс", selection: $targetClass) {
                        ForEach(classOptions, id: \.self) { cls in
                            Text(cls == "ALL" ? "Вся школа (ALL)" : cls).tag(cls)
                        }
                    }

                    DatePicker("Дата", selection: $targetDate, displayedComponents: .date)

                    TextField("Предмет (как в дневнике, напр. Физика)", text: $subjectName)
                    TextField("Новый кабинет (если меняется)", text: $newRoom)
                    TextField("Комментарий (напр. вместо Физики — Алгебра)", text: $commentBody)

                    Button {
                        Task {
                            let title: String
                            switch eventType {
                            case "lesson_cancel":
                                title = "Отмена: \(subjectName)"
                            case "room_change":
                                title = "Каб. \(newRoom): \(subjectName)"
                            default:
                                title = "Замена: \(subjectName)"
                            }
                            let ok = await admin.publishEvent(
                                eventType: eventType,
                                title: title,
                                body: commentBody,
                                targetDate: targetDate,
                                targetClass: targetClass,
                                subjectName: subjectName,
                                newRoom: newRoom,
                                store: store
                            )
                            if ok {
                                subjectName = ""
                                newRoom = ""
                                commentBody = ""
                            }
                        }
                    } label: {
                        HStack {
                            Text("Опубликовать в реалтайме")
                                .fontWeight(.semibold)
                            Spacer()
                            if admin.isBusy { ProgressView() }
                        }
                    }
                    .disabled(subjectName.trimmingCharacters(in: .whitespaces).isEmpty || admin.isBusy)
                }

                Section("Активные события (\(admin.allActiveEvents.count))") {
                    if admin.allActiveEvents.isEmpty {
                        Text("Активных замен нет")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(admin.allActiveEvents) { ev in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(ev.targetClass ?? "ALL") · \(ev.title)")
                                        .font(.subheadline.bold())
                                    if let body = ev.body, !body.isEmpty {
                                        Text(body)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let d = ev.targetDate {
                                        Text(d)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    Task { await admin.deactivateEvent(id: ev.id, store: store) }
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                }

                Section {
                    Button("Выйти из админки (\(admin.adminEmail))", role: .destructive) {
                        admin.signOut()
                    }
                }
            }

            if let status = admin.statusText {
                Section {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var logsView: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Button {
                        logger.copyAllToClipboard()
                        copiedLogs = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedLogs = false
                        }
                    } label: {
                        Label(copiedLogs ? "Скопировано!" : "Скопировать всё", systemImage: copiedLogs ? "checkmark" : "doc.on.doc")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Синхр. облако") {
                        Task { _ = await NotificationManager.shared.syncCloudEvents(store: store, manualCheck: true) }
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button(role: .destructive) {
                        logger.clear()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }

            Section("Диагностика") {
                Text("Класс: \(store.effectiveClassName.isEmpty ? "—" : store.effectiveClassName) · Регион: \(store.detectedRegion.isEmpty ? "—" : store.detectedRegion) · 65Крд: \(store.isKrasnodarSchool65 ? "ДА" : "НЕТ")")
                    .font(.caption.monospaced())
                Text("Кабинеты в кэше: \(store.availableCloudClasses.isEmpty ? "пусто" : store.availableCloudClasses.joined(separator: ", "))")
                    .font(.caption.monospaced())
                Text("Облачных событий для класса: \(NotificationManager.shared.cloudLessonEvents.count)")
                    .font(.caption.monospaced())
            }

            Section("События (\(logger.entries.count))") {
                if logger.entries.isEmpty {
                    Text("Логов пока нет")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(logger.entries.reversed()) { entry in
                        Text(entry.line)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }
}