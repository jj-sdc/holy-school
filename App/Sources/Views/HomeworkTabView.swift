import SwiftUI

private enum HomeworkFilter: String, CaseIterable, Identifiable {
    case active = "Актуальные"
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

    private var allItems: [HomeworkItem] {
        DiaryAnalyticsEngine.allHomeworks(in: viewModel.snapshot, store: store)
    }

    private var filteredItems: [HomeworkItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return allItems.filter { item in
            let matchesFilter: Bool
            switch filter {
            case .active:
                matchesFilter = !item.isCompleted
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

    private var groupedItems: [HomeworkDayGroup] {
        var overdue: [HomeworkItem] = []
        var byDay: [String: (Date?, [HomeworkItem])] = [:]

        for item in filteredItems {
            if item.isOverdue && filter != .completed {
                overdue.append(item)
            } else {
                let key = item.dueDayKey.isEmpty ? "no_date" : item.dueDayKey
                var entry = byDay[key] ?? (item.dueDate, [])
                entry.1.append(item)
                byDay[key] = entry
            }
        }

        var groups: [HomeworkDayGroup] = []
        if !overdue.isEmpty {
            groups.append(
                HomeworkDayGroup(
                    id: "overdue",
                    title: "Просрочено",
                    isOverdueGroup: true,
                    items: overdue
                )
            )
        }

        let sortedDays = byDay.sorted { lhs, rhs in
            let lDate = lhs.value.0 ?? .distantFuture
            let rDate = rhs.value.0 ?? .distantFuture
            return lDate < rDate
        }

        for (key, pair) in sortedDays {
            groups.append(
                HomeworkDayGroup(
                    id: key,
                    title: sectionTitle(for: pair.0, fallbackKey: key),
                    isOverdueGroup: false,
                    items: pair.1
                )
            )
        }

        return groups
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Фильтр", selection: $filter) {
                    ForEach(HomeworkFilter.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.systemBackground))

                Divider()

                if groupedItems.isEmpty {
                    ScrollView {
                        VStack(spacing: 12) {
                            Image(systemName: filter == .active ? "checkmark.circle.fill" : "tray")
                                .font(.system(size: 40))
                                .foregroundStyle(filter == .active ? .green : .secondary)
                            Text(emptyTitle)
                                .font(.headline)
                            Text(emptySubtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                        .padding(.horizontal, 24)
                    }
                    .background(Color(.systemGroupedBackground))
                    .refreshable {
                        await viewModel.refreshData()
                    }
                } else {
                    List {
                        ForEach(groupedItems) { group in
                            Section {
                                ForEach(group.items) { item in
                                    HomeworkRowView(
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
                            } header: {
                                HStack(spacing: 6) {
                                    if group.isOverdueGroup {
                                        Image(systemName: "flame.fill")
                                            .foregroundStyle(.red)
                                    }
                                    Text(group.title)
                                        .foregroundStyle(group.isOverdueGroup ? .red : .secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .refreshable {
                        await viewModel.refreshData()
                    }
                }
            }
            .navigationTitle("Домашка")
            .searchable(text: $searchText, prompt: "Поиск по предмету или тексту")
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

    private var emptyTitle: String {
        if !searchText.isEmpty { return "Ничего не найдено" }
        switch filter {
        case .active: return "Всё сделано!"
        case .all: return "Заданий пока нет"
        case .completed: return "Нет выполненных ДЗ"
        }
    }

    private var emptySubtitle: String {
        if !searchText.isEmpty { return "Попробуй другой запрос." }
        switch filter {
        case .active: return "Невыполненных заданий не осталось."
        case .all: return "Потяни вниз, чтобы обновить дневник."
        case .completed: return "Отмечай выполненные задания галочкой."
        }
    }

    private func sectionTitle(for date: Date?, fallbackKey: String) -> String {
        guard let date else {
            return fallbackKey == "no_date" ? "Без даты" : fallbackKey
        }
        let cal = MySchoolDateHelper.calendar
        if cal.isDateInToday(date) { return "Сегодня" }
        if cal.isDateInTomorrow(date) { return "Завтра" }
        if cal.isDateInYesterday(date) { return "Вчера" }

        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EEEE, d MMMM"
        return df.string(from: date).capitalized
    }
}

private struct HomeworkRowView: View {
    let item: HomeworkItem
    let isCopied: Bool
    let onToggle: () -> Void
    let onCopyAI: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Button(action: onToggle) {
                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isCompleted ? .green : (item.isOverdue ? .red : .secondary))
                }
                .buttonStyle(.plain)
                .padding(.top, 1)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(item.subjectTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(item.isCompleted ? .secondary : .primary)

                        Spacer()

                        if item.isOverdue, let due = item.dueDate {
                            Text(due.formatted(.dateTime.day().month(.abbreviated)))
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.red.opacity(0.15), in: Capsule())
                                .foregroundStyle(.red)
                        }
                    }

                    Text(item.cleanDescription)
                        .font(.subheadline)
                        .strikethrough(item.isCompleted)
                        .foregroundStyle(item.isCompleted ? .secondary : .primary)
                        .textSelection(.enabled)
                }
            }

            if !item.materials.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(item.materials.enumerated()), id: \.offset) { _, mat in
                        if let link = mat.link, let url = URL(string: link) {
                            Link(destination: url) {
                                Label(mat.name ?? "Файл", systemImage: "paperclip")
                                    .font(.caption)
                            }
                        } else if let name = mat.name {
                            Label(name, systemImage: "paperclip")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 32)
            }

            HStack {
                Spacer()
                Button(action: onCopyAI) {
                    Label(
                        isCopied ? "Скопировано" : "Для ИИ",
                        systemImage: isCopied ? "checkmark" : "sparkles"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(isCopied ? .green : .accentColor)
            }
        }
        .padding(.vertical, 4)
    }
}