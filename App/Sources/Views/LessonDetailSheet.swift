import PhotosUI
import SwiftUI

private struct PreviewPhotoItem: Identifiable {
    let id: String
}

struct LessonDetailSheet: View {
    let item: ScheduleLessonItem
    let date: Date
    @ObservedObject var store: LocalUserStore

    @Environment(\.dismiss) private var dismiss

    @State private var noteText: String = ""
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var previewPhoto: PreviewPhotoItem?
    @State private var copiedHomeworkId: String?
    @State private var showRoomAlert = false
    @State private var roomInput = ""

    private var weekday: Int {
        MySchoolDateHelper.calendar.component(.weekday, from: date)
    }

    private var currentRoom: String? {
        store.resolveRoom(
            subject: item.lesson.subjectName,
            date: date,
            apiRoom: item.lesson.room
        )
    }

    private var photoFilenames: [String] {
        store.photoFilenames(for: item.lesson.stableId)
    }

    var body: some View {
        NavigationStack {
            List {
                // Информация об уроке
                Section("Урок") {
                    LabeledContent("Предмет", value: item.subjectTitle)
                    LabeledContent("Время", value: "\(item.lessonNumber)-й · \(item.timeRangeText)")

                    if let teacher = item.lesson.formattedTeacherName {
                        LabeledContent("Учитель", value: teacher)
                    }

                    HStack {
                        Text("Кабинет")
                        Spacer()
                        Text(currentRoom ?? "не указан")
                            .foregroundStyle(.secondary)
                        Button("Изм.") {
                            roomInput = currentRoom ?? ""
                            showRoomAlert = true
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }

                    if let theme = item.lesson.theme?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !theme.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Тема урока")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(theme)
                                .font(.subheadline)
                                .textSelection(.enabled)
                        }
                    }

                    if let linkRaw = item.lesson.link?.trimmingCharacters(in: .whitespacesAndNewlines),
                       let url = URL(string: linkRaw), !linkRaw.isEmpty {
                        Link(destination: url) {
                            Label("Открыть ссылку на урок", systemImage: "video.fill")
                        }
                    }

                    if item.lesson.isCancelled {
                        Label("Урок отменён", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                    }

                    if item.lesson.isSkipped {
                        let desc = item.lesson.skippingDescription ?? item.lesson.typeDescription ?? "Отмечен пропуск (Н)"
                        Label(desc, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                // Оценки за этот урок
                if !item.marks.isEmpty {
                    Section("Оценки за урок") {
                        ForEach(item.marks, id: \.stableId) { mark in
                            HStack(spacing: 12) {
                                MarkBadgeView(mark: mark, thresholds: store.gradeThresholds)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mark.workTypeDescription ?? mark.workName ?? "Отметка")
                                        .font(.subheadline.weight(.medium))
                                    if let comment = mark.comment?.trimmingCharacters(in: .whitespacesAndNewlines),
                                       !comment.isEmpty {
                                        Text(comment)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if mark.numericWeight > 1.01 {
                                        Text(String(format: "Вес: %.1f", mark.numericWeight))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                // Домашнее задание
                Section("Домашнее задание") {
                    if item.homeworks.isEmpty {
                        Text("На этот урок ничего не задано.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(item.homeworks) { hw in
                            let done = store.isHomeworkCompleted(id: hw.id, serverCompleted: hw.serverCompleted)

                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top, spacing: 10) {
                                    Button {
                                        store.toggleHomework(id: hw.id, serverCompleted: hw.serverCompleted)
                                    } label: {
                                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(done ? .green : .secondary)
                                    }
                                    .buttonStyle(.plain)

                                    Text(hw.cleanDescription)
                                        .font(.body)
                                        .strikethrough(done)
                                        .foregroundStyle(done ? .secondary : .primary)
                                        .textSelection(.enabled)
                                }

                                // Кнопка копирования для ИИ
                                HStack {
                                    Button {
                                        store.copyHomeworkForAI(
                                            subject: hw.subjectTitle,
                                            homeworkText: hw.cleanDescription
                                        )
                                        copiedHomeworkId = hw.id
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                            if copiedHomeworkId == hw.id {
                                                copiedHomeworkId = nil
                                            }
                                        }
                                    } label: {
                                        Label(
                                            copiedHomeworkId == hw.id ? "Скопировано!" : "Скопировать для ИИ",
                                            systemImage: copiedHomeworkId == hw.id ? "checkmark" : "sparkles"
                                        )
                                        .font(.caption.weight(.medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(copiedHomeworkId == hw.id ? .green : .accentColor)

                                    Spacer()
                                }

                                // Прикреплённые файлы от учителя
                                if !hw.materials.isEmpty {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ForEach(Array(hw.materials.enumerated()), id: \.offset) { _, mat in
                                            if let link = mat.link, let url = URL(string: link) {
                                                Link(destination: url) {
                                                    Label(mat.name ?? "Файл к ДЗ", systemImage: "paperclip")
                                                        .font(.caption)
                                                }
                                            } else if let name = mat.name {
                                                Label(name, systemImage: "paperclip")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // Личная заметка
                Section("Личная заметка") {
                    TextField("Что взять, дописать или не забыть...", text: $noteText, axis: .vertical)
                        .lineLimit(3...8)
                        .onChange(of: noteText) { _, newValue in
                            store.setNote(newValue, for: item.lesson.stableId)
                        }
                }

                // Локальные фотки тетради/доски
                Section("Фото (доска / тетрадь)") {
                    if !photoFilenames.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(photoFilenames, id: \.self) { filename in
                                    if let uiImage = store.loadImage(filename: filename) {
                                        ZStack(alignment: .topTrailing) {
                                            Image(uiImage: uiImage)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 96, height: 96)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                                .onTapGesture {
                                                    previewPhoto = PreviewPhotoItem(id: filename)
                                                }

                                            Button {
                                                store.deletePhoto(filename: filename, for: item.lesson.stableId)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.body)
                                                    .foregroundStyle(.white, .black.opacity(0.7))
                                            }
                                            .padding(4)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: 5,
                        matching: .images
                    ) {
                        Label("Добавить фото из галереи", systemImage: "photo.badge.plus")
                    }
                    .onChange(of: selectedPhotoItems) { _, newItems in
                        guard !newItems.isEmpty else { return }
                        Task {
                            for pickerItem in newItems {
                                if let data = try? await pickerItem.loadTransferable(type: Data.self) {
                                    store.addPhoto(data, for: item.lesson.stableId)
                                }
                            }
                            selectedPhotoItems = []
                        }
                    }
                }
            }
            .navigationTitle(item.subjectTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .onAppear {
                noteText = store.note(for: item.lesson.stableId)
            }
            .alert("Кабинет для этого дня", isPresented: $showRoomAlert) {
                TextField("Например, 205", text: $roomInput)
                Button("Сохранить") {
                    store.setCustomRoom(roomInput, for: item.subjectTitle, weekday: weekday)
                }
                Button("Отмена", role: .cancel) {}
            }
            .sheet(item: $previewPhoto) { photo in
                NavigationStack {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        if let uiImage = store.loadImage(filename: photo.id) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Закрыть") { previewPhoto = nil }
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
        }
    }
}