import SwiftUI
import UIKit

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
    @State private var radarDate: Date = MySchoolDateHelper.startOfDay(Date())

    @State private var cachedPeriods: [StudyPeriodDTO] = []
    @State private var cachedSummaries: [SubjectGradeSummary] = []
    @State private var cachedRadarItems: [AskRadarItem] = []

    private var calendar: Calendar { MySchoolDateHelper.calendar }

    private var overallGPA: Double? {
        DiaryAnalyticsEngine.overallGPA(from: cachedSummaries)
    }

    private var totalMarksCount: Int {
        cachedSummaries.reduce(0) { $0 + $1.markCount }
    }

    private var totalSkipsCount: Int {
        cachedSummaries.reduce(0) { $0 + $1.skipsCount }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("Раздел", selection: Binding(
                    get: { mode },
                    set: { newMode in
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                            mode = newMode
                        }
                    }
                )) {
                    ForEach(GradesSectionMode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 4)

                TabView(selection: $mode) {
                    ScrollView {
                        gradesContent
                            .padding(.top, 4)
                            .padding(.bottom, 100)
                    }
                    .refreshable {
                        await viewModel.refreshData()
                    }
                    .tag(GradesSectionMode.grades)

                    ScrollView {
                        radarContent
                            .padding(.top, 4)
                            .padding(.bottom, 100)
                    }
                    .refreshable {
                        await viewModel.refreshData()
                    }
                    .tag(GradesSectionMode.radar)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.spring(response: 0.34, dampingFraction: 0.85), value: mode)
            }
            .background(Color.clear)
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
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(viewModel.isLoading)
                }
            }
            .onAppear {
                recomputeAll()
            }
            .onChange(of: viewModel.snapshot?.fetchedAt) { _, _ in
                recomputeAll()
            }
            .onChange(of: selectedPeriodTag) { _, _ in
                recomputeSummaries()
            }
            .onChange(of: radarDate) { _, _ in
                recomputeRadar()
            }
            .onChange(of: mode) { _, newMode in
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if newMode == .radar {
                    recomputeRadar()
                }
            }
            .onReceive(store.objectWillChange) { _ in
                Task { @MainActor in
                    recomputeRadar()
                }
            }
            .sheet(item: $selectedSubject) { summary in
                SubjectCalculatorSheet(summary: summary, store: store)
            }
        }
    }

    private func recomputeAll() {
        cachedPeriods = DiaryAnalyticsEngine.studyPeriods(in: viewModel.snapshot)
        if !didPickInitialPeriod, !cachedPeriods.isEmpty {
            if let active = DiaryAnalyticsEngine.activePeriod(in: viewModel.snapshot) {
                selectedPeriodTag = periodKey(active)
            } else {
                selectedPeriodTag = "ALL"
            }
            didPickInitialPeriod = true
        }
        recomputeSummaries()
        recomputeRadar()
    }

    private func recomputeSummaries() {
        let period: StudyPeriodDTO? = selectedPeriodTag == "ALL"
            ? nil
            : cachedPeriods.first { periodKey($0) == selectedPeriodTag }
        cachedSummaries = DiaryAnalyticsEngine.subjectSummaries(
            in: viewModel.snapshot,
            period: period
        )
    }

    private func recomputeRadar() {
        cachedRadarItems = DiaryAnalyticsEngine.askRadar(
            for: radarDate,
            in: viewModel.snapshot,
            store: store
        )
    }

    // MARK: - Grades List

    private var gradesContent: some View {
        VStack(spacing: 14) {
            if !cachedPeriods.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(cachedPeriods.enumerated()), id: \.offset) { _, period in
                            let key = periodKey(period)
                            PeriodChipButton(
                                title: shortPeriodLabel(period),
                                isSelected: selectedPeriodTag == key
                            ) {
                                withAnimation(.snappy) {
                                    selectedPeriodTag = key
                                }
                            }
                        }

                        PeriodChipButton(
                            title: "За год",
                            isSelected: selectedPeriodTag == "ALL"
                        ) {
                            withAnimation(.snappy) {
                                selectedPeriodTag = "ALL"
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Средний балл")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if let gpa = overallGPA {
                        Text(String(format: "%.2f", gpa))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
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
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Label("\(totalSkipsCount) пропусков", systemImage: "person.fill.xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(totalSkipsCount > 0 ? Color.orange : Color.secondary)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .padding(.horizontal, 16)

            if cachedSummaries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Оценок за этот период нет")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    Text("Потяни экран вниз, чтобы подгрузить все четверти с 1 сентября.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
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
                LazyVStack(spacing: 10) {
                    ForEach(cachedSummaries) { summary in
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
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Schedule Ask Radar

    private var radarContent: some View {
        let highRiskCount = cachedRadarItems.filter { $0.level == .high }.count

        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    shiftRadarDate(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    withAnimation(.snappy) {
                        radarDate = MySchoolDateHelper.startOfDay(Date())
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(radarDayTitle(radarDate))
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.primary)
                        if !cachedRadarItems.isEmpty {
                            Text(
                                highRiskCount > 0
                                ? "Опасно на \(highRiskCount) из \(cachedRadarItems.count) уроков"
                                : "Спокойный день · \(cachedRadarItems.count) ур."
                            )
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(highRiskCount > 0 ? Color.red : Color.green)
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    shiftRadarDate(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .padding(.horizontal, 16)

            if cachedRadarItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.orange.opacity(0.85))
                    Text("На этот день уроков нет")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    Text("Переключи день стрелками сверху.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let nextSchool = DiaryAnalyticsEngine.nextDayWithLessons(after: radarDate, in: viewModel.snapshot) {
                        Button("К ближайшему учебному дню") {
                            withAnimation(.snappy) {
                                radarDate = nextSchool
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 44)
                .padding(.horizontal, 20)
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
                LazyVStack(spacing: 10) {
                    ForEach(cachedRadarItems) { item in
                        AskRadarCard(item: item)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func shiftRadarDate(by days: Int) {
        if let next = calendar.date(byAdding: .day, value: days, to: radarDate) {
            withAnimation(.snappy) {
                radarDate = calendar.startOfDay(for: next)
            }
        }
    }

    private static let radarDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EEE, d MMM"
        return df
    }()

    private func radarDayTitle(_ date: Date) -> String {
        let formatted = Self.radarDateFormatter.string(from: date).capitalized
        if calendar.isDateInToday(date) { return "Сегодня · \(formatted)" }
        if calendar.isDateInTomorrow(date) { return "Завтра · \(formatted)" }
        if calendar.isDateInYesterday(date) { return "Вчера · \(formatted)" }
        return formatted
    }

    private func periodKey(_ period: StudyPeriodDTO) -> String {
        if let id = period.periodId, !id.isEmpty { return id }
        return "\(period.periodNum?.value ?? "")_\(period.periodStartDate ?? "")"
    }

    private func shortPeriodLabel(_ period: StudyPeriodDTO) -> String {
        let num = period.periodNum?.value ?? ""
        let desc = (period.periodTypeDescription ?? "Четверть").lowercased()
        if desc.contains("четв") {
            return num.isEmpty ? "Четверть" : "\(num) четв."
        }
        if desc.contains("триместр") {
            return num.isEmpty ? "Триместр" : "\(num) трим."
        }
        if desc.contains("полугод") {
            return num.isEmpty ? "Полугодие" : "\(num) полуг."
        }
        return num.isEmpty ? desc.capitalized : "\(num) \(desc)"
    }
}

// MARK: - Period Chip

private struct PeriodChipButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor : Color(.secondarySystemGroupedBackground))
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

// MARK: - Subject Card

private struct SubjectGradeCard: View {
    let summary: SubjectGradeSummary
    let thresholds: GradeThresholds

    private var isUnattested: Bool {
        summary.missingMarksForAttestation != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(summary.subjectName)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .lineLimit(1)

                Spacer()

                if let fact = summary.periodFact, !fact.isEmpty {
                    Text("Итог: \(fact)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                } else if isUnattested {
                    Text("Неаттестация")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.red)
                }

                if let avg = summary.weightedAverage {
                    Text(String(format: "%.2f", avg))
                        .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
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
                        ForEach(summary.marks.prefix(14), id: \.stableId) { mark in
                            MarkBadgeView(mark: mark, thresholds: thresholds)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Text("Оценок пока нет")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let missing = summary.missingMarksForAttestation {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.red)
                    Text("Неаттестация · не хватает \(missing) \(missing == 1 ? "оценки" : "оценок")")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.red)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    isUnattested ? Color.red.opacity(0.35) : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
        )
    }
}

// MARK: - Ask Radar Card

private struct AskRadarCard: View {
    let item: AskRadarItem

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                Text("\(item.lessonNumber)")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(item.level.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(item.level.color)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.subjectName)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(item.timeText)
                            .monospacedDigit()
                        if let room = item.room {
                            Text("· каб. \(room)")
                        }
                        if let avg = item.average {
                            Text(String(format: "· %.2f", avg))
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(item.score)%")
                        .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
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
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    item.level == .high ? Color.red.opacity(0.35) : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
        )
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
                if let missing = summary.missingMarksForAttestation {
                    let left = max(0, missing - simulated.count)
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: left > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(left > 0 ? Color.red : Color.green)
                            Text(
                                left > 0
                                ? "Неаттестация: не хватает \(left) \(left == 1 ? "оценки" : "оценок")"
                                : "С этими оценками аттестация закрыта"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(left > 0 ? Color.red : Color.green)
                        }
                    }
                }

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