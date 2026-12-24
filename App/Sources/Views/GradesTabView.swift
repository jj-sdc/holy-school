import SwiftUI

private enum GradesSectionMode: String, CaseIterable, Identifiable {
    case grades = "Оценки"
    case radar = "Радар"

    var id: String { rawValue }
}

struct GradesTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore

    @State private var mode: GradesSectionMode = .grades
    @State private var selectedPeriodTag: String = "ALL"
    @State private var didPickInitialPeriod = false
    @State private var selectedSubject: SubjectGradeSummary?

    private var studyPeriods: [StudyPeriodDTO] {
        (viewModel.snapshot?.classes.first?.periods ?? [])
            .filter { $0.periodIsStudy?.value != false && ($0.periodId?.isEmpty == false) }
    }

    private var activePeriodFilter: String? {
        selectedPeriodTag == "ALL" ? nil : selectedPeriodTag
    }

    private var summaries: [SubjectGradeSummary] {
        DiaryAnalyticsEngine.subjectSummaries(
            in: viewModel.snapshot,
            periodId: activePeriodFilter
        )
    }

    private var overallGPA: Double? {
        DiaryAnalyticsEngine.overallGPA(from: summaries)
    }

    private var totalMarksCount: Int {
        summaries.reduce(0) { $0 + $1.markCount }
    }

    private var totalSkipsCount: Int {
        summaries.reduce(0) { $0 + $1.skipsCount }
    }

    private var radarItems: [AskRadarItem] {
        DiaryAnalyticsEngine.askRadar(
            in: viewModel.snapshot,
            thresholds: store.gradeThresholds
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Раздел", selection: $mode) {
                    ForEach(GradesSectionMode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.systemBackground))

                Divider()

                if mode == .grades {
                    gradesContent
                } else {
                    radarContent
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(mode == .grades ? "Оценки" : "Радар")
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
            .onAppear {
                selectInitialPeriodIfNeeded()
            }
            .onChange(of: viewModel.snapshot?.fetchedAt) { _, _ in
                selectInitialPeriodIfNeeded()
            }
            .sheet(item: $selectedSubject) { summary in
                SubjectCalculatorSheet(summary: summary, store: store)
            }
        }
    }

    // MARK: - Grades List

    private var gradesContent: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if !studyPeriods.isEmpty {
                    HStack {
                        Text("Период")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Период", selection: $selectedPeriodTag) {
                            Text("Все загруженные").tag("ALL")
                            ForEach(studyPeriods, id: \.periodId) { period in
                                if let id = period.periodId {
                                    Text(periodLabel(period)).tag(id)
                                }
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }

                // Сводная карточка GPA
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Средний балл")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let gpa = overallGPA {
                            Text(String(format: "%.2f", gpa))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(store.gradeThresholds.color(for: gpa))
                        } else {
                            Text("—")
                                .font(.title.bold())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        Label("\(totalMarksCount) оценок", systemImage: "star.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Label("\(totalSkipsCount) пропусков", systemImage: "person.fill.xmark")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(totalSkipsCount > 0 ? .orange : .secondary)
                    }
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                if summaries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Оценок за этот период нет")
                            .font(.headline)
                        Text("Попробуй выбрать «Все загруженные» или обновить дневник.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                } else {
                    ForEach(summaries) { summary in
                        Button {
                            selectedSubject = summary
                        } label: {
                            SubjectGradeCard(
                                summary: summary,
                                thresholds: store.gradeThresholds
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .refreshable {
            await viewModel.refreshData()
        }
    }

    // MARK: - Ask Radar

    private var radarContent: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "scope")
                        .font(.title3)
                        .foregroundStyle(.red)
                    Text("Оценка шанса, что спросят: учитывает число оценок, давность последней, спорный балл и ближайшие уроки.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                if radarItems.isEmpty {
                    Text("Недостаточно данных для расчёта радара.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 48)
                } else {
                    ForEach(radarItems) { item in
                        AskRadarCard(item: item)
                    }
                }
            }
            .padding(16)
        }
        .refreshable {
            await viewModel.refreshData()
        }
    }

    private func selectInitialPeriodIfNeeded() {
        guard !didPickInitialPeriod else { return }
        if let activeId = DiaryAnalyticsEngine.activePeriod(in: viewModel.snapshot)?.periodId,
           !activeId.isEmpty {
            let hasMarksInActive = !DiaryAnalyticsEngine.subjectSummaries(
                in: viewModel.snapshot,
                periodId: activeId
            ).isEmpty
            selectedPeriodTag = hasMarksInActive ? activeId : "ALL"
            didPickInitialPeriod = true
        }
    }

    private func periodLabel(_ period: StudyPeriodDTO) -> String {
        let num = period.periodNum?.value ?? ""
        let desc = period.periodTypeDescription ?? "Период"
        return num.isEmpty ? desc : "\(num) \(desc.lowercased())"
    }
}

// MARK: - Subject Card

private struct SubjectGradeCard: View {
    let summary: SubjectGradeSummary
    let thresholds: GradeThresholds

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.subjectName)
                    .font(.headline)
                    .lineLimit(1)

                Spacer()

                if let fact = summary.periodFact, !fact.isEmpty {
                    Text("Итог: \(fact)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }

                if let avg = summary.weightedAverage {
                    Text(String(format: "%.2f", avg))
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(thresholds.color(for: avg))
                } else {
                    Text("—")
                        .font(.title3.bold())
                        .foregroundStyle(.secondary)
                }
            }

            if !summary.marks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.marks.prefix(12), id: \.stableId) { mark in
                            MarkBadgeView(mark: mark, thresholds: thresholds)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack {
                Text("Оценок: \(summary.markCount)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if summary.skipsCount > 0 {
                    Text("· Н: \(summary.skipsCount)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }

                Spacer()

                Label("Калькулятор", systemImage: "plusminus")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Ask Radar Card

private struct AskRadarCard: View {
    let item: AskRadarItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.subjectName)
                        .font(.headline)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        Text("Оценок: \(item.markCount)")
                        if let avg = item.average {
                            Text(String(format: "Ср: %.2f", avg))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(item.score)%")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(item.level.color)
                    Text(item.level.title)
                        .font(.caption2.bold())
                        .foregroundStyle(item.level.color)
                }
            }

            ProgressView(value: Double(item.score), total: 100)
                .tint(item.level.color)

            Text(item.reasons.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Interactive Grade Calculator Sheet

private struct SubjectCalculatorSheet: View {
    let summary: SubjectGradeSummary
    @ObservedObject var store: LocalUserStore

    @Environment(\.dismiss) private var dismiss
    @State private var simulated: [SimulatedMark] = []
    @State private var selectedWeight: Double = 1.0

    private var thresholds: GradeThresholds { store.gradeThresholds }

    private var currentAvg: Double? {
        DiaryAnalyticsEngine.weightedAverage(marks: summary.marks)
    }

    private var simulatedAvg: Double? {
        DiaryAnalyticsEngine.weightedAverage(marks: summary.marks, extra: simulated)
    }

    private var advices: [GradeGoalAdvice] {
        DiaryAnalyticsEngine.goalAdvices(
            marks: summary.marks,
            extra: simulated,
            thresholds: thresholds
        )
    }

    var body: some View {
        NavigationStack {
            List {
                // Текущий и прогнозный балл
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Сейчас")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let cur = currentAvg {
                                Text(String(format: "%.2f", cur))
                                    .font(.title2.bold().monospacedDigit())
                                    .foregroundStyle(thresholds.color(for: cur))
                            } else {
                                Text("—").font(.title2.bold())
                            }
                        }

                        Spacer()

                        if !simulated.isEmpty {
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)

                            Spacer()

                            VStack(alignment: .trailing, spacing: 4) {
                                Text("Прогноз")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let sim = simulatedAvg {
                                    Text(String(format: "%.2f", sim))
                                        .font(.title.bold().monospacedDigit())
                                        .foregroundStyle(thresholds.color(for: sim))
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Симулятор добавления оценок
                Section("Прикинуть оценки") {
                    Picker("Вес оценки", selection: $selectedWeight) {
                        Text("×1").tag(1.0)
                        Text("×1.5").tag(1.5)
                        Text("×2").tag(2.0)
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        ForEach([5, 4, 3, 2], id: \.self) { value in
                            Button {
                                simulated.append(SimulatedMark(value: value, weight: selectedWeight))
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                Text("+\(value)")
                                    .font(.headline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        thresholds.color(for: value).opacity(0.16),
                                        in: RoundedRectangle(cornerRadius: 10)
                                    )
                                    .foregroundStyle(thresholds.color(for: value))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !simulated.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(simulated) { item in
                                    Button {
                                        simulated.removeAll { $0.id == item.id }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("\(item.value)")
                                                .font(.subheadline.bold())
                                            if item.weight > 1.01 {
                                                Text("×\(formatWeight(item.weight))")
                                                    .font(.caption2)
                                            }
                                            Image(systemName: "xmark")
                                                .font(.caption2)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(
                                            thresholds.color(for: item.value).opacity(0.18),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(thresholds.color(for: item.value))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        Button("Сбросить прогноз", role: .destructive) {
                            simulated.removeAll()
                        }
                        .font(.subheadline)
                    }
                }

                // Советы до цели
                if !advices.isEmpty {
                    Section("Что нужно для исправления (вес ×1)") {
                        ForEach(advices, id: \.targetGrade) { advice in
                            HStack {
                                Text("До \(advice.targetGrade)")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(thresholds.color(for: advice.targetGrade))
                                Text(String(format: "(≥%.2f)", advice.targetThreshold))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(adviceText(advice))
                                    .font(.subheadline)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }

                // Все реальные оценки по предмету
                Section("История оценок (\(summary.marks.count))") {
                    if summary.marks.isEmpty {
                        Text("Оценок пока нет")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(summary.marks, id: \.stableId) { mark in
                            HStack(spacing: 12) {
                                MarkBadgeView(mark: mark, thresholds: thresholds)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mark.workTypeDescription ?? mark.workName ?? "Отметка")
                                        .font(.subheadline.weight(.medium))
                                    HStack(spacing: 8) {
                                        if let date = mark.markDate, !date.isEmpty {
                                            Text(date)
                                        }
                                        if mark.numericWeight > 1.01 {
                                            Text("вес ×\(formatWeight(mark.numericWeight))")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                    if let comment = mark.comment?.trimmingCharacters(in: .whitespacesAndNewlines),
                                       !comment.isEmpty {
                                        Text(comment)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle(summary.subjectName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    private func adviceText(_ advice: GradeGoalAdvice) -> String {
        var parts: [String] = []
        if let fives = advice.neededFives, fives > 0 {
            parts.append("\(fives) × «5»")
        }
        if let fours = advice.neededFours, fours > 0 {
            parts.append("\(fours) × «4»")
        }
        return parts.isEmpty ? "Сложно дотянуть" : parts.joined(separator: " или ")
    }

    private func formatWeight(_ w: Double) -> String {
        w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
    }
}