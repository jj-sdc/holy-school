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
            ScrollView {
                VStack(spacing: 16) {
                    // Шапка урока
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text("\(item.lessonNumber)-й урок")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)

                            Label(item.timeRangeText, systemImage: "clock")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Button {
                                roomInput = currentRoom ?? ""
                                showRoomAlert = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "door.left.hand.open")
                                    Text(currentRoom.map { "каб. \($0)" } ?? "Кабинет")
                                    Image(systemName: "pencil")
                                        .font(.caption2)
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                                .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(item.subjectTitle)
                            .font(.system(.title2, design: .rounded, weight: .bold))

                        if let teacher = item.lesson.formattedTeacherName {
                            Label(teacher, systemImage: "person.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        if let theme = item.lesson.theme?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !theme.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Тема урока")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(theme)
                                    .font(.subheadline)
                                    .textSelection(.enabled)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        if let linkRaw = item.lesson.link?.trimmingCharacters(in: .whitespacesAndNewlines),
                           let url = URL(string: linkRaw), !linkRaw.isEmpty {
                            Link(destination: url) {
                                Label("Открыть ссылку на урок", systemImage: "video.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        if item.lesson.isCancelled {
                            Label("Урок отменён", systemImage: "xmark.octagon.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.red)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if item.lesson.isSkipped {
                            let desc = item.lesson.skippingDescription ?? item.lesson.typeDescription ?? "Отмечен пропуск (Н)"
                            Label(desc, systemImage: "exclamationmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .detailCard()

                    // Оценки за урок
                    if !item.marks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderLabel(title: "Оценки", icon: "star.fill", color: .orange)

                            ForEach(item.marks, id: \.stableId) { mark in
                                HStack(spacing: 12) {
                                    MarkBadgeView(mark: mark, thresholds: store.gradeThresholds)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(mark.workTypeDescription ?? mark.workName ?? "Отметка")
                                            .font(.subheadline.weight(.semibold))
                                        if let comment = mark.comment?.trimmingCharacters(in: .whitespacesAndNewlines),
                                           !comment.isEmpty {
                                            Text(comment)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if mark.numericWeight > 1.01 {
                                            Text(String(format: "Вес ×%.1f", mark.numericWeight))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .detailCard()
                    }

                    // Домашнее задание
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderLabel(title: "Домашнее задание", icon: "checklist", color: Color.accentColor)

                        if item.homeworks.isEmpty {
                            Text("На этот урок ничего не задано.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(item.homeworks) { hw in
                                let done = store.isHomeworkCompleted(id: hw.id, serverCompleted: hw.serverCompleted)
                                let mats = deduplicatedMaterials(hw.materials)

                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(alignment: .top, spacing: 10) {
                                        Button {
                                            store.toggleHomework(id: hw.id, serverCompleted: hw.serverCompleted)
                                        } label: {
                                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(done ? Color.green : Color.secondary)
                                        }
                                        .buttonStyle(.plain)

                                        Text(hw.cleanDescription)
                                            .font(.subheadline)
                                            .strikethrough(done)
                                            .foregroundStyle(done ? Color.secondary : Color.primary)
                                            .textSelection(.enabled)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }

                                    if !mats.isEmpty {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ForEach(Array(mats.enumerated()), id: \.offset) { _, mat in
                                                if let link = mat.link, let url = URL(string: link) {
                                                    Link(destination: url) {
                                                        Label(mat.name ?? "Файл к ДЗ", systemImage: "paperclip")
                                                            .font(.caption.weight(.medium))
                                                            .padding(.horizontal, 10)
                                                            .padding(.vertical, 6)
                                                            .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                    }
                                                } else if let name = mat.name {
                                                    Label(name, systemImage: "paperclip")
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                        .padding(.leading, 30)
                                    }

                                    HStack {
                                        Spacer()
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
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(
                                                Capsule()
                                                    .fill(copiedHomeworkId == hw.id ? Color.green.opacity(0.16) : Color.accentColor.opacity(0.12))
                                            )
                                            .foregroundStyle(copiedHomeworkId == hw.id ? Color.green : Color.accentColor)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .detailCard()

                    // Личная заметка
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderLabel(title: "Личная заметка", icon: "note.text", color: .purple)

                        TextField("Что взять, дописать или не забыть...", text: $noteText, axis: .vertical)
                            .font(.subheadline)
                            .lineLimit(3...8)
                            .padding(12)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onChange(of: noteText) { _, newValue in
                                store.setNote(newValue, for: item.lesson.stableId)
                            }
                    }
                    .detailCard()

                    // Фото доски / тетради
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderLabel(title: "Фото (доска / тетрадь)", icon: "photo.on.rectangle.angled", color: .teal)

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
                                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                                    .onTapGesture {
                                                        previewPhoto = PreviewPhotoItem(id: filename)
                                                    }

                                                Button {
                                                    store.deletePhoto(filename: filename, for: item.lesson.stableId)
                                                } label: {
                                                    Image(systemName: "xmark.circle.fill")
                                                        .font(.body)
                                                        .foregroundStyle(Color.white, Color.black.opacity(0.7))
                                                }
                                                .padding(4)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        PhotosPicker(
                            selection: $selectedPhotoItems,
                            maxSelectionCount: 5,
                            matching: .images
                        ) {
                            Label("Добавить фото из галереи", systemImage: "photo.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(Color.accentColor)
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
                    .detailCard()
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Подробности")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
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

    private func deduplicatedMaterials(_ mats: [HomeworkMaterialDTO]) -> [HomeworkMaterialDTO] {
        var seen = Set<String>()
        return mats.filter { seen.insert("\($0.name ?? "")|\($0.link ?? "")").inserted }
    }
}

private struct SectionHeaderLabel: View {
    let title: String
    let icon: String
    let color: Color

    HStack(spacing: 6) {
                            Text("\(item.lessonNumber)-й урок")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)

                            Text(item.timeRangeText)
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Spacer(minLength: 4)

                            Button {
                                roomInput = currentRoom ?? ""
                                showRoomAlert = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "door.left.hand.open")
                                    Text(currentRoom.map { "каб. \($0)" } ?? "Кабинет")
                                    Image(systemName: "pencil")
                                        .font(.caption2)
                                }
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                                .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                        }

private extension View {
    func detailCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
    }
}