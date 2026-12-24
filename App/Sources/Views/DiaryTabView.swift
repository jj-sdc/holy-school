import SwiftUI

struct DiaryTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore

    @State private var selectedDate: Date = MySchoolDateHelper.startOfDay(Date())
    @State private var selectedLesson: ScheduleLessonItem?

    private var calendar: Calendar { MySchoolDateHelper.calendar }

    private var weekDates: [Date] {
        let startOfSelected = calendar.startOfDay(for: selectedDate)
        let weekday = calendar.component(.weekday, from: startOfSelected)
        // Понедельник = 2, Воскресенье = 1
        let offsetToMonday = (weekday == 1) ? -6 : (2 - weekday)
        guard let monday = calendar.date(byAdding: .day, value: offsetToMonday, to: startOfSelected) else {
            return []
        }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var dayLessons: [ScheduleLessonItem] {
        DiaryAnalyticsEngine.lessons(for: selectedDate, in: viewModel.snapshot, store: store)
    }

    private var todayLessons: [ScheduleLessonItem] {
        DiaryAnalyticsEngine.lessons(for: Date(), in: viewModel.snapshot, store: store)
    }

    private var isTodaySelected: Bool {
        calendar.isDateInToday(selectedDate)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                WeekStripView(
                    selectedDate: $selectedDate,
                    weekDates: weekDates,
                    lessonCountForDate: { date in
                        DiaryAnalyticsEngine.lessons(for: date, in: viewModel.snapshot, store: store).count
                    },
                    onShiftWeek: shiftWeek
                )

                Divider()

                ScrollView {
                    LazyVStack(spacing: 12) {
                        if let error = viewModel.errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(error)
                                    .font(.footnote)
                                Spacer()
                            }
                            .padding(12)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }

                        if isTodaySelected {
                            LiveLessonTimerCard(todayLessons: todayLessons)
                        }

                        if dayLessons.isEmpty {
                            EmptyDayCard(date: selectedDate)
                        } else {
                            ForEach(dayLessons) { item in
                                Button {
                                    selectedLesson = item
                                } label: {
                                    LessonRowCard(item: item, thresholds: store.gradeThresholds)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .refreshable {
                    await viewModel.refreshData()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(dayTitle(selectedDate))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !isTodaySelected {
                        Button("Сегодня") {
                            withAnimation(.snappy) {
                                selectedDate = MySchoolDateHelper.startOfDay(Date())
                            }
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }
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
            .sheet(item: $selectedLesson) { item in
                LessonDetailSheet(
                    item: item,
                    date: selectedDate,
                    store: store
                )
            }
        }
    }

    private func shiftWeek(by delta: Int) {
        if let next = calendar.date(byAdding: .weekOfYear, value: delta, to: selectedDate) {
            withAnimation(.snappy) {
                selectedDate = calendar.startOfDay(for: next)
            }
        }
    }

    private func dayTitle(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EEE, d MMMM"
        return df.string(from: date).capitalized
    }
}

// MARK: - Week Strip

private struct WeekStripView: View {
    @Binding var selectedDate: Date
    let weekDates: [Date]
    let lessonCountForDate: (Date) -> Int
    let onShiftWeek: (Int) -> Void

    private var calendar: Calendar { MySchoolDateHelper.calendar }
    private let shortDays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    var body: some View {
        HStack(spacing: 4) {
            Button {
                onShiftWeek(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 28, height: 48)
            }
            .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                ForEach(Array(weekDates.enumerated()), id: \.offset) { idx, date in
                    let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
                    let isToday = calendar.isDateInToday(date)
                    let hasLessons = lessonCountForDate(date) > 0

                    Button {
                        withAnimation(.snappy) {
                            selectedDate = calendar.startOfDay(for: date)
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(shortDays[idx])
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)

                            Text("\(calendar.component(.day, from: date))")
                                .font(.subheadline.weight(isSelected || isToday ? .bold : .medium))
                                .foregroundStyle(
                                    isSelected ? .white : (isToday ? Color.accentColor : .primary)
                                )

                            Circle()
                                .fill(
                                    isSelected
                                    ? .white
                                    : (hasLessons ? Color.accentColor.opacity(0.6) : .clear)
                                )
                                .frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                onShiftWeek(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 28, height: 48)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }
}

// MARK: - Live Timer Banner

private struct LiveLessonTimerCard: View {
    let todayLessons: [ScheduleLessonItem]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let state = DiaryAnalyticsEngine.timerState(for: todayLessons, now: context.date)

            switch state {
            case .inLesson(let lesson, _, let progress, _):
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Сейчас урок · \(lesson.lessonNumber)-й", systemImage: "bell.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                        Spacer()
                        Text("до звонка \(state.remainingFormatted)")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(.blue)
                    }

                    HStack(alignment: .firstTextBaseline) {
                        Text(lesson.subjectTitle)
                            .font(.headline)
                        Spacer()
                        if let room = lesson.resolvedRoom {
                            Text("каб. \(room)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    ProgressView(value: progress)
                        .tint(.blue)
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            case .inBreak(let nextLesson, _, _):
                HStack(spacing: 12) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Перемена · далее \(nextLesson.subjectTitle)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let room = nextLesson.resolvedRoom {
                            Text("каб. \(room) · начало в \(nextLesson.startTimeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("начало в \(nextLesson.startTimeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(state.remainingFormatted)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.green)
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            case .beforeSchool(let first, _, _):
                HStack(spacing: 12) {
                    Image(systemName: "sunrise.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("До 1-го урока: \(first.subjectTitle)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("в \(first.startTimeText)" + (first.resolvedRoom.map { " · каб. \($0)" } ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(state.remainingFormatted)
                        .font(.subheadline.monospacedDigit().bold())
                        .foregroundStyle(.orange)
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            case .afterSchool(let count):
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text("Уроки на сегодня закончились (\(count))")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

            case .noLessonsToday:
                EmptyView()
            }
        }
    }
}

// MARK: - Lesson Row Card

private struct LessonRowCard: View {
    let item: ScheduleLessonItem
    let thresholds: GradeThresholds

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Номер и время
            VStack(spacing: 4) {
                Text("\(item.lessonNumber)")
                    .font(.subheadline.bold())
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(item.lesson.isCancelled ? Color.red.opacity(0.15) : Color.accentColor.opacity(0.14))
                    )
                    .foregroundStyle(item.lesson.isCancelled ? .red : Color.accentColor)

                Text(item.startTimeText)
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)

                Text(item.endTimeText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 42)

            // Основная инфа
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.subjectTitle)
                        .font(.headline)
                        .strikethrough(item.lesson.isCancelled, color: .red)
                        .foregroundStyle(item.lesson.isCancelled ? .secondary : .primary)
                        .lineLimit(1)

                    if let room = item.resolvedRoom {
                        Text("каб. \(room)")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                if let teacher = item.lesson.formattedTeacherName {
                    Text(teacher)
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let firstHw = item.homeworks.first {
                    let allDone = item.homeworks.allSatisfy(\.isCompleted)
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: allDone ? "checkmark.circle.fill" : "doc.text")
                            .font(.caption)
                            .foregroundStyle(allDone ? .green : .secondary)
                            .padding(.top, 1)

                        Text(firstHw.cleanDescription)
                            .font(.caption)
                            .foregroundStyle(allDone ? .secondary : .primary)
                            .strikethrough(allDone)
                            .lineLimit(2)
                    }
                    .padding(.top, 2)
                }

                // Нижние индикаторы (дистант, заметка, фотки, отмена)
                HStack(spacing: 8) {
                    if item.lesson.isCancelled {
                        BadgePill(text: "ОТМЕНЁН", color: .red)
                    }
                    if item.lesson.isDistant?.value == true {
                        BadgePill(text: "ДИСТАНТ", color: .purple)
                    }
                    if item.hasLocalNote {
                        Label("Заметка", systemImage: "note.text")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if item.localPhotoCount > 0 {
                        Label("\(item.localPhotoCount)", systemImage: "photo")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 4)

            // Оценки и пропуск
            VStack(alignment: .trailing, spacing: 6) {
                if item.lesson.isSkipped {
                    Text("Н")
                        .font(.subheadline.bold())
                        .frame(width: 30, height: 30)
                        .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.orange)
                }

                ForEach(item.marks, id: \.stableId) { mark in
                    MarkBadgeView(mark: mark, thresholds: thresholds)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .opacity(item.lesson.isCancelled ? 0.72 : 1.0)
    }
}

struct MarkBadgeView: View {
    let mark: MarkDTO
    let thresholds: GradeThresholds

    var body: some View {
        let color = mark.numericValue.map { thresholds.color(for: $0) } ?? .secondary
        ZStack(alignment: .bottomTrailing) {
            Text(mark.markValue1?.value ?? "?")
                .font(.headline.bold())
                .frame(width: 32, height: 32)
                .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(color)

            if mark.numericWeight > 1.01 {
                Text("×\(formatWeight(mark.numericWeight))")
                    .font(.system(size: 8, weight: .bold))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(color, in: Capsule())
                    .foregroundStyle(.white)
                    .offset(x: 4, y: 4)
            }
        }
    }

    private func formatWeight(_ w: Double) -> String {
        w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
    }
}

private struct BadgePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct EmptyDayCard: View {
    let date: Date

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 36))
                .foregroundStyle(.orange.opacity(0.85))
            Text("Уроков нет")
                .font(.headline)
            Text("Отдыхай или выбери другой день сверху.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}