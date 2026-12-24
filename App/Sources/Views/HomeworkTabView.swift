import SwiftUI
import UIKit

private enum HomeworkFilter: String, CaseIterable, Identifiable {
    case active = "Актуальные"
    case overdue = "Просроч."
    case all = "Все"
    case completed = "Готовые"

    var id: String { rawValue }
}

private struct HomeworkDayGroup: Identifiable {
    let id: String
    let title: String
    let isOverdueGroup: Bool
    let items: [HomeworkItem]
}

struct HomeworkTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore

    @State private var filter: HomeworkFilter = .active
    @State private var searchText: String = ""
    @State private var copiedId: String?
    @State private var cachedAllItems: [HomeworkItem] = []

    private func count(for mode: HomeworkFilter) -> Int {
        switch mode {
        case .active:
            return cachedAllItems.filter { !$0.isCompleted && !$0.isOverdue }.count
        case .overdue:
            return cachedAllItems.filter { !$0.isCompleted && $0.isOverdue }.count
        case .all:
            return cachedAllItems.count
        case .completed:
            return cachedAllItems.filter { $0.isCompleted }.count
        }
    }

    private func filteredItems(for mode: HomeworkFilter) -> [HomeworkItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return cachedAllItems.filter { item in
            let matchesFilter: Bool
            switch mode {
            case .active:
                matchesFilter = !item.isCompleted && !item.isOverdue
            case .overdue:
                matchesFilter = !item.isCompleted && item.isOverdue
            case .all:
                matchesFilter = true
            case .completed:
                matchesFilter = item.isCompleted
            }

            guard matchesFilter else { return false }
            if query.isEmpty { return true }
            return item.subjectTitle.lowercased().contains(query) ||
                item.cleanDescription.lowercased().contains(query)
        }
    }

    private func groupedItems(for mode: HomeworkFilter) -> [HomeworkDayGroup] {
        var byDay: [String: (Date?, [HomeworkItem])] = [:]

        for item in filteredItems(for: mode) {
            let key = item.dueDayKey.isEmpty ? "no_date" : item.dueDayKey
            var entry = byDay[key] ?? (item.dueDate, [])
            entry.1.append(item)
            byDay[key] = entry
        }

        let sortedDays = byDay.sorted { lhs, rhs in
            let lDate = lhs.value.0 ?? .distantFuture
            let rDate = rhs.value.0 ?? .distantFuture
            return (mode == .overdue || mode == .completed) ? (lDate > rDate) : (lDate < rDate)
        }

        return sortedDays.map { key, pair in
            HomeworkDayGroup(
                id: key,
                title: sectionTitle(for: pair.0, fallbackKey: key),
                isOverdueGroup: mode == .overdue,
                items: pair.1
            )
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    TextField("Поиск по предмету или тексту", text: $searchText)
                        .font(.subheadline)
                        .autocorrectionDisabled()
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.top, 4)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HomeworkFilter.allCases) { mode in
                                FilterChip(
                                    title: mode.rawValue,
                                    count: count(for: mode),
                                    isSelected: filter == mode,
                                    isWarning: mode == .overdue
                                ) {
                                    withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                                        filter = mode
                                    }
                                }
                                .id(mode)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .onChange(of: filter) { _, newFilter in
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.snappy) {
                            proxy.scrollTo(newFilter, anchor: .center)
                        }
                    }
                }

                TabView(selection: $filter) {
                    ForEach(HomeworkFilter.allCases) { mode in
                        homeworkPage(for: mode)
                            .tag(mode)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.spring(response: 0.34, dampingFraction: 0.85), value: filter)
            }
            .background(Color.clear)
            .navigationTitle("Домашка")
            .toolbar {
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
                recomputeHomeworks()
            }
            .onChange(of: viewModel.snapshot?.fetchedAt) { _, _ in
                recomputeHomeworks()
            }
            .onReceive(store.objectWillChange) { _ in
                Task { @MainActor in
                    recomputeHomeworks()
                }
            }
        }
    }

    @ViewBuilder
    private func homeworkPage(for mode: HomeworkFilter) -> some View {
        let groups = groupedItems(for: mode)

        ScrollView {
            VStack(spacing: 14) {
                if groups.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: emptyIcon(for: mode))
                            .font(.system(size: 38))
                            .foregroundStyle(emptyColor(for: mode))
                        Text(emptyTitle(for: mode))
                            .font(.system(.headline, design: .rounded, weight: .bold))
                        Text(emptySubtitle(for: mode))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
                    .padding(.horizontal, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    )
                    .padding(.horizontal, 16)
                } else {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 6) {
                                    if group.isOverdueGroup {
                                        Image(systemName: "clock.badge.exclamationmark.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.red)
                                    }
                                    Text(group.title)
                                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                                        .foregroundStyle(group.isOverdueGroup ? Color.red : Color.secondary)

                                    Spacer()

                                    Text("\(group.items.count)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                }
                                .padding(.horizontal, 4)

                                VStack(spacing: 10) {
                                    ForEach(group.items) { item in
                                        HomeworkCardView(
                                            item: item,
                                            isCopied: copiedId == item.id,
                                            onToggle: {
                                                store.toggleHomework(
                                                    id: item.id,
                                                    serverCompleted: item.serverCompleted
                                                )
                                            },
                                            onCopyAI: {
                                                store.copyHomeworkForAI(
                                                    subject: item.subjectTitle,
                                                    homeworkText: item.cleanDescription
                                                )
                                                copiedId = item.id
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                                    if copiedId == item.id {
                                                        copiedId = nil
                                                    }
                                                }
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 100)
        }
        .refreshable {
            await viewModel.refreshData()
        }
    }

    private func recomputeHomeworks() {
        cachedAllItems = DiaryAnalyticsEngine.allHomeworks(in: viewModel.snapshot, store: store)
    }

    private func emptyIcon(for mode: HomeworkFilter) -> String {
        if !searchText.isEmpty { return "magnifyingglass" }
        switch mode {
        case .active, .overdue: return "checkmark.circle.fill"
        case .all, .completed: return "tray"
        }
    }

    private func emptyColor(for mode: HomeworkFilter) -> Color {
        if !searchText.isEmpty { return .secondary }
        switch mode {
        case .active, .overdue: return .green
        case .all, .completed: return .secondary
        }
    }

    private func emptyTitle(for mode: HomeworkFilter) -> String {
        if !searchText.isEmpty { return "Ничего не найдено" }
        switch mode {
        case .active: return "На ближайшие дни чисто"
        case .overdue: return "Просроченных нет"
        case .all: return "Заданий пока нет"
        case .completed: return "Нет выполненных ДЗ"
        }
    }

    private func emptySubtitle(for mode: HomeworkFilter) -> String {
        if !searchText.isEmpty { return "Попробуй другой запрос." }
        switch mode {
        case .active: return "Актуальных невыполненных заданий нет."
        case .overdue: return "Все старые хвосты закрыты."
        case .all: return "Потяни вниз, чтобы обновить дневник."
        case .completed: return "Отмечай выполненные задания галочкой."
        }
    }

    private static let weekdayDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EEEE (dd.MM)"
        return df
    }()

    private func sectionTitle(for date: Date?, fallbackKey: String) -> String {
        guard let date else {
            return fallbackKey == "no_date" ? "Без даты" : fallbackKey
        }
        let cal = MySchoolDateHelper.calendar
        let todayStart = cal.startOfDay(for: Date())
        let dayAfterTomorrow = cal.date(byAdding: .day, value: 2, to: todayStart)

        if cal.isDateInToday(date) { return "На сегодня" }
        if cal.isDateInTomorrow(date) { return "На завтра" }
        if let dayAfterTomorrow, cal.isDate(date, inSameDayAs: dayAfterTomorrow) {
            return "На послезавтра"
        }
        if cal.isDateInYesterday(date) { return "Вчера" }

        return Self.weekdayDateFormatter.string(from: date).capitalized
    }
}

// MARK: - Filter Chip

private struct FilterChip: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let isWarning: Bool
    let action: () -> Void

    private var activeTint: Color {
        isWarning ? .red : Color.accentColor
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))

                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white.opacity(0.24) : (isWarning ? Color.red.opacity(0.15) : Color(.tertiarySystemFill)))
                        )
                        .foregroundStyle(isSelected ? Color.white : (isWarning ? Color.red : Color.secondary))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                Capsule()
                    .fill(isSelected ? activeTint : Color(.secondarySystemGroupedBackground))
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? Color.clear : Color.primary.opacity(0.07), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Homework Card

private struct HomeworkCardView: View {
    let item: HomeworkItem
    let isCopied: Bool
    let onToggle: () -> Void
    let onCopyAI: () -> Void

    private var uniqueMaterials: [HomeworkMaterialDTO] {
        var seen = Set<String>()
        return item.materials.filter { mat in
            let key = "\(mat.name ?? "")|\(mat.link ?? "")"
            return seen.insert(key).inserted
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Button(action: onToggle) {
                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isCompleted ? Color.green : (item.isOverdue ? Color.red : Color.secondary))
                }
                .buttonStyle(.plain)
                .padding(.top, 1)

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.subjectTitle)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)

                    Text(item.cleanDescription)
                        .font(.subheadline)
                        .strikethrough(item.isCompleted)
                        .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary.opacity(0.9))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            if !uniqueMaterials.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(uniqueMaterials.enumerated()), id: \.offset) { _, mat in
                        if let link = mat.link, let url = URL(string: link) {
                            Link(destination: url) {
                                Label(mat.name ?? "Файл", systemImage: "paperclip")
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
                .padding(.leading, 34)
            }

            HStack {
                Spacer()
                Button(action: onCopyAI) {
                    Label(
                        isCopied ? "Скопировано" : "Для ИИ",
                        systemImage: isCopied ? "checkmark" : "sparkles"
                    )
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(isCopied ? Color.green.opacity(0.16) : Color.accentColor.opacity(0.12))
                    )
                    .foregroundStyle(isCopied ? Color.green : Color.accentColor)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .opacity(item.isCompleted ? 0.62 : 1.0)
    }
}