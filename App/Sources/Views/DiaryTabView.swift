import SwiftUI
import UIKit

struct DiaryTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore
    @ObservedObject private var theme = ThemeManager.shared
    @ObservedObject private var notifications = NotificationManager.shared
    var onAvatarTap: () -> Void = {}

    @State private var selectedDate: Date = MySchoolDateHelper.startOfDay(Date())
    @State private var selectedLesson: ScheduleLessonItem?
    @State private var cachedLessons: [ScheduleLessonItem] = []
    @State private var cachedLessonDayKeys: Set<String> = []
    @State private var slideDirection: Int = 1
    @State private var dragOffset: CGFloat = 0
    @State private var isHorizontalDragging = false
    @State private var lastSwipeEndedAt: Date = .distantPast

    private var calendar: Calendar { MySchoolDateHelper.calendar }

    private var weekDates: [Date] {
        let startOfSelected = calendar.startOfDay(for: selectedDate)
        let weekday = calendar.component(.weekday, from: startOfSelected)
        let offsetToMonday = (weekday == 1) ? -6 : (2 - weekday)
        guard let monday = calendar.date(byAdding: .day, value: offsetToMonday, to: startOfSelected) else {
            return []
        }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var isTodaySelected: Bool {
        calendar.isDateInToday(selectedDate)
    }

    private var userInitial: String {
        let name = LocalUserStore.firstName(from: viewModel.snapshot?.student.fullName)
        return String(name.prefix(1)).uppercased()
    }

    private var daySwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if !isHorizontalDragging {
                    guard abs(dx) > abs(dy) * 1.4, abs(dx) > 16 else { return }
                    isHorizontalDragging = true
                }
                dragOffset = max(-90, min(90, dx * 0.32))
            }
            .onEnded { value in
                let wasDragging = isHorizontalDragging
                if wasDragging {
                    lastSwipeEndedAt = Date()
                }
                defer {
                    isHorizontalDragging = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                        dragOffset = 0
                    }
                }
                guard wasDragging else { return }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if dx < -55 || predicted < -140 {
                    shiftDay(by: 1)
                } else if dx > 55 || predicted > 140 {
                    shiftDay(by: -1)
                }
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let previewClass = store.adminPreviewClass {
                        HStack(spacing: 8) {
                            Image(systemName: "eye.fill")
                                .font(.caption.bold())
                            Text("Превью класса: \(previewClass)")
                                .font(.caption.weight(.bold))
                            Spacer()
                            Button {
                                store.adminPreviewClass = nil
                                Task { await NotificationManager.shared.syncCloudEvents(store: store) }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.subheadline)
                            }
                            .buttonStyle(.plain)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.purple.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    WeekStripCard(
                        selectedDate: selectedDate,
                        weekDates: weekDates,
                        lessonDayKeys: cachedLessonDayKeys,
                        theme: theme,
                        onSelectDate: selectDate,
                        onShiftWeek: shiftWeek
                    )

                    if let error = viewModel.errorMessage {
                        CompactErrorBanner(
                            message: error,
                            isUncensored: store.uncensoredMode,
                            theme: theme
                        )
                    }

                    Group {
                        if isTodaySelected {
                            TimelineView(.periodic(from: .now, by: 30.0)) { context in
                                lessonsList(items: cachedLessons, now: context.date)
                            }
                        } else {
                            lessonsList(items: cachedLessons, now: Date())
                        }
                    }
                    .id(MySchoolDateHelper.dayKey(for: selectedDate))
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: slideDirection >= 0 ? .trailing : .leading)
                                .combined(with: .opacity),
                            removal: .move(edge: slideDirection >= 0 ? .leading : .trailing)
                                .combined(with: .opacity)
                        )
                    )
                    .offset(x: dragOffset)
                    .opacity(1.0 - min(0.18, abs(dragOffset) / 300.0))
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 100)
                .contentShape(Rectangle())
            }
            .simultaneousGesture(daySwipeGesture)
            .background(Color.clear)
            .navigationTitle(dayTitle(selectedDate))
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await viewModel.refreshData()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 10) {
                        Button(action: onAvatarTap) {
                            if let img = store.avatarImage {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 34, height: 34)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                    )
                            } else {
                                ZStack {
                                    Circle()
                                        .fill(theme.accentColor.opacity(0.16))
                                        .frame(width: 34, height: 34)
                                    Text(userInitial)
                                        .font(.system(.headline, design: theme.fontDesign, weight: .bold))
                                        .foregroundStyle(theme.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        if !isTodaySelected {
                            Button("Сегодня") {
                                selectDate(Date())
                            }
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(theme.accentColor.opacity(0.14), in: Capsule())
                        }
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
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(viewModel.isLoading)
                }
            }
            .onAppear {
                recomputeDayKeys()
                recomputeSchedule()
            }
            .onChange(of: selectedDate) { _, _ in
                recomputeSchedule()
            }
            .onChange(of: viewModel.snapshot?.fetchedAt) { _, _ in
                recomputeDayKeys()
                recomputeSchedule()
            }
            .onChange(of: notifications.cloudLessonEvents) { _, _ in
                recomputeSchedule()
            }
            .onReceive(store.objectWillChange) { _ in
                Task { @MainActor in
                    recomputeSchedule()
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

    private func selectDate(_ newDate: Date) {
        let start = calendar.startOfDay(for: newDate)
        guard start != selectedDate else { return }
        slideDirection = start > selectedDate ? 1 : -1
        let nextLessons = DiaryAnalyticsEngine.lessons(for: start, in: viewModel.snapshot, store: store)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            selectedDate = start
            cachedLessons = nextLessons
        }
    }

    private func shiftDay(by delta: Int) {
        if let next = calendar.date(byAdding: .day, value: delta, to: selectedDate) {
            selectDate(next)
        }
    }

    private func shiftWeek(by delta: Int) {
        if let next = calendar.date(byAdding: .weekOfYear, value: delta, to: selectedDate) {
            selectDate(next)
        }
    }

    private func recomputeDayKeys() {
        guard let lessons = viewModel.snapshot?.lessons else {
            cachedLessonDayKeys = []
            return
        }
        var keys = Set<String>()
        for lesson in lessons {
            if let raw = lesson.startDatetime, raw.count >= 10 {
                keys.insert(String(raw.prefix(10)))
            }
        }
        cachedLessonDayKeys = keys
    }

    private func recomputeSchedule() {
        cachedLessons = DiaryAnalyticsEngine.lessons(for: selectedDate, in: viewModel.snapshot, store: store)
    }

    @ViewBuilder
    private func lessonsList(items: [ScheduleLessonItem], now: Date) -> some View {
        if items.isEmpty {
            EmptyDayCard(theme: theme)
        } else {
            let timerState = isTodaySelected ? DiaryAnalyticsEngine.timerState(for: items, now: now) : .noLessonsToday

            LazyVStack(spacing: theme.listSpacing) {
                ForEach(items) { item in
                    if isTodaySelected {
                        if case .inBreak(let next, let startsAt, _) = timerState, next.id == item.id {
                            LiveBreakPill(
                                title: "Перемена",
                                targetDate: startsAt,
                                tint: .green,
                                icon: "cup.and.saucer.fill"
                            )
                        } else if case .beforeSchool(let first, let startsAt, _) = timerState, first.id == item.id {
                            LiveBreakPill(
                                title: "До 1-го урока",
                                targetDate: startsAt,
                                tint: .orange,
                                icon: "sunrise.fill"
                            )
                        }
                    }

                    Button {
                        guard !isHorizontalDragging,
                              Date().timeIntervalSince(lastSwipeEndedAt) > 0.35 else {
                            return
                        }
                        selectedLesson = item
                    } label: {
                        LessonRowCard(
                            item: item,
                            thresholds: store.gradeThresholds,
                            theme: theme,
                            now: now,
                            isToday: isTodaySelected,
                            cloudEvent: notifications.lessonEvent(for: selectedDate, subject: item.subjectTitle)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if isTodaySelected, case .afterSchool(let count) = timerState {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Text("Уроки на сегодня всё (\(count))")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private static let headerFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EEE, d MMMM"
        return df
    }()

    private func dayTitle(_ date: Date) -> String {
        Self.headerFormatter.string(from: date).capitalized
    }
}

// MARK: - Week Strip Card

private struct WeekStripCard: View {
    let selectedDate: Date
    let weekDates: [Date]
    let lessonDayKeys: Set<String>
    @ObservedObject var theme: ThemeManager
    let onSelectDate: (Date) -> Void
    let onShiftWeek: (Int) -> Void

    private var calendar: Calendar { MySchoolDateHelper.calendar }
    private let shortDays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    var body: some View {
        HStack(spacing: 2) {
            Button {
                onShiftWeek(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 48)
            }

            HStack(spacing: 4) {
                ForEach(Array(weekDates.enumerated()), id: \.offset) { idx, date in
                    let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
                    let isToday = calendar.isDateInToday(date)
                    let hasLessons = lessonDayKeys.contains(MySchoolDateHelper.dayKey(for: date))

                    Button {
                        onSelectDate(date)
                    } label: {
                        VStack(spacing: 4) {
                            Text(shortDays[idx])
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)

                            Text("\(calendar.component(.day, from: date))")
                                .font(.system(.subheadline, design: theme.fontDesign, weight: isSelected || isToday ? .bold : .semibold))
                                .foregroundStyle(
                                    isSelected ? Color.white : (isToday ? theme.accentColor : theme.primaryTextColor)
                                )

                            Circle()
                                .fill(
                                    isSelected
                                    ? Color.white
                                    : (hasLessons ? theme.accentColor.opacity(0.55) : Color.clear)
                                )
                                .frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? theme.accentColor : (isToday ? theme.accentColor.opacity(0.1) : Color.clear))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                onShiftWeek(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 48)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .themedCard(theme)
    }
}

// MARK: - Live Break Pill (стабильный, не дёргается)

private struct LiveBreakPill: View {
    let title: String
    let targetDate: Date
    let tint: Color
    let icon: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let rem = max(0, Int(targetDate.timeIntervalSince(context.date)))
            let text = rem >= 3600
                ? String(format: "%dч %02dм", rem / 3600, (rem % 3600) / 60)
                : String(format: "%02d:%02d", rem / 60, rem % 60)

            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Spacer()
                Text("через \(text)")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(tint)
                    .transaction { $0.animation = nil }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
            .overlay(Capsule().fill(tint.opacity(0.12)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.25), lineWidth: 1))
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Compact Error Banner

private struct CompactErrorBanner: View {
    let message: String
    let isUncensored: Bool
    @ObservedObject var theme: ThemeManager

    private var displayMessage: String {
        if message.contains("timed out") {
            return isUncensored
                ? "Госуслуги снова сдохли нахуй (проверь Direct в VPN)"
                : "Госуслуги не отвечают (проверь VPN / сеть)"
        }
        return message
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.orange)
            Text(displayMessage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .themedCard(theme, strokeColor: Color.orange.opacity(0.3))
    }
}

// MARK: - Lesson Row Card

private struct LessonRowCard: View {
    let item: ScheduleLessonItem
    let thresholds: GradeThresholds
    @ObservedObject var theme: ThemeManager
    let now: Date
    let isToday: Bool
    var cloudEvent: SchoolEventDTO? = nil

    private var isActiveNow: Bool {
        guard isToday, !item.lesson.isCancelled,
              let start = item.startDate, let end = item.endDate else {
            return false
        }
        return now >= start && now < end
    }

    private var isFinished: Bool {
        guard isToday, let end = item.endDate else { return false }
        return now >= end
    }

    private var displayTitle: String {
        if let emoji = theme.emoji(for: item.subjectTitle) {
            return "\(emoji) \(item.subjectTitle)"
        }
        return item.subjectTitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.config.compactMode ? 7 : 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 5) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(badgeBackground)
                            .frame(width: 30, height: 30)

                        if isFinished && !item.lesson.isCancelled {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("\(item.lessonNumber)")
                                .font(.system(.subheadline, design: theme.fontDesign, weight: .bold))
                                .foregroundStyle(badgeForeground)
                        }
                    }

                    VStack(spacing: 1) {
                        Text(item.startTimeText)
                            .font(.system(.caption2, design: theme.fontDesign, weight: .semibold).monospacedDigit())
                            .foregroundStyle(isActiveNow ? theme.accentColor : Color.secondary)
                        Text(item.endTimeText)
                            .font(.system(.caption2, design: theme.fontDesign).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(width: 40)

                VStack(alignment: .leading, spacing: theme.config.compactMode ? 3 : 5) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(displayTitle)
                            .font(.system(.headline, design: theme.fontDesign, weight: .bold))
                            .strikethrough(item.lesson.isCancelled || cloudEvent?.eventType == "lesson_cancel", color: .red)
                            .foregroundStyle(item.lesson.isCancelled ? Color.secondary : theme.primaryTextColor)
                            .lineLimit(1)

                        if let room = item.resolvedRoom {
                            let isChangedRoom = (cloudEvent?.newRoom?.isEmpty == false)
                            Text(room)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(
                                            isChangedRoom
                                            ? Color.orange.opacity(0.2)
                                            : (isActiveNow ? theme.accentColor.opacity(0.16) : Color(.tertiarySystemFill))
                                        )
                                )
                                .foregroundStyle(isChangedRoom ? Color.orange : (isActiveNow ? theme.accentColor : Color.secondary))
                        }
                    }

                    if let teacher = item.lesson.formattedTeacherName {
                        Text(teacher)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if let firstHw = item.homeworks.first {
                        let allDone = item.homeworks.allSatisfy(\.isCompleted)
                        HStack(alignment: .top, spacing: 7) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(allDone ? Color.green.opacity(0.6) : theme.accentColor.opacity(0.5))
                                .frame(width: 3)
                                .padding(.vertical, 2)

                            Text(firstHw.cleanDescription)
                                .font(.caption)
                                .foregroundStyle(allDone ? Color.secondary : theme.primaryTextColor.opacity(0.88))
                                .strikethrough(allDone)
                                .lineLimit(2)
                        }
                        .padding(.top, 3)
                    }

                    if item.lesson.isCancelled || item.lesson.isDistant?.value == true || item.hasLocalNote || item.localPhotoCount > 0 {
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
                        .padding(.top, 2)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    if item.lesson.isSkipped {
                        Text("Н")
                            .font(.system(.subheadline, design: theme.fontDesign, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(.orange)
                    }

                    ForEach(item.marks, id: \.stableId) { mark in
                        MarkBadgeView(mark: mark, thresholds: thresholds)
                    }
                }
            }

            if let cloudEvent {
                let isCancel = cloudEvent.eventType == "lesson_cancel"
                let tint: Color = isCancel ? .red : (cloudEvent.eventType == "room_change" ? .blue : .orange)
                let icon = isCancel ? "xmark.octagon.fill" : (cloudEvent.eventType == "room_change" ? "door.left.hand.open" : "arrow.triangle.2.circlepath")

                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.caption2)
                    Text(cloudEvent.body?.isEmpty == false ? (cloudEvent.body ?? cloudEvent.title) : cloudEvent.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(2)
                    Spacer()
                }
                .foregroundStyle(tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if isActiveNow, let start = item.startDate, let end = item.endDate {
                LiveActiveLessonProgressBar(start: start, end: end, tint: theme.progressColor)
            }
        }
        .padding(theme.cardPadding)
        .themedCard(
            theme,
            strokeColor: isActiveNow ? theme.accentColor.opacity(0.75) : nil,
            lineWidth: isActiveNow ? 1.5 : 1
        )
        .opacity(item.lesson.isCancelled ? 0.55 : (isFinished ? 0.52 : 1.0))
    }

    private var badgeBackground: Color {
        if item.lesson.isCancelled { return Color.red.opacity(0.14) }
        if isActiveNow { return theme.accentColor }
        if isFinished { return Color(.tertiarySystemFill) }
        return theme.accentColor.opacity(0.12)
    }

    private var badgeForeground: Color {
        if item.lesson.isCancelled { return .red }
        if isActiveNow { return .white }
        return theme.accentColor
    }
}

private struct LiveActiveLessonProgressBar: View {
    let start: Date
    let end: Date
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let now = context.date
            let total = max(1, end.timeIntervalSince(start))
            let progress = min(1.0, max(0.0, now.timeIntervalSince(start) / total))
            let elapsedMin = max(0, Int(now.timeIntervalSince(start)) / 60)
            let rem = max(0, Int(end.timeIntervalSince(now)))
            let remText = String(format: "%02d:%02d", rem / 60, rem % 60)

            VStack(spacing: 6) {
                HStack {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                        Text("Идёт · прошло \(elapsedMin) мин")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(tint)
                    }
                    Spacer()
                    Text("осталось \(remText)")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(tint)
                }
                .transaction { $0.animation = nil }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(tint.opacity(0.16))
                        Capsule()
                            .fill(tint)
                            .frame(width: max(8, geo.size.width * progress))
                    }
                }
                .frame(height: 6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.08))
            )
        }
    }
}

struct MarkBadgeView: View {
    let mark: MarkDTO
    let thresholds: GradeThresholds
    @ObservedObject private var theme = ThemeManager.shared

    var body: some View {
        let color = mark.numericValue.map { theme.gradeColor(for: $0) } ?? .secondary
        ZStack(alignment: .bottomTrailing) {
            Text(mark.markValue1?.value ?? "?")
                .font(.system(.headline, design: theme.fontDesign, weight: .bold))
                .frame(width: 32, height: 32)
                .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
    @ObservedObject var theme: ThemeManager

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 36))
                .foregroundStyle(.orange.opacity(0.85))
            Text("Уроков нет")
                .font(.system(.headline, design: theme.fontDesign, weight: .bold))
                .foregroundStyle(theme.primaryTextColor)
            Text("Отдыхай или выбери другой день сверху.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .themedCard(theme)
    }
}