import PhotosUI
import SwiftUI
import UIKit

struct AppearanceSettingsView: View {
    @ObservedObject var theme: ThemeManager
    let subjects: [String]

    @State private var wallpaperPickerItem: PhotosPickerItem?
    @State private var showResetConfirm = false
    @State private var showImportAlert = false
    @State private var importCodeInput = ""
    @State private var shareFeedback: String?

    private var allSubjects: [String] {
        let base = [
            "Алгебра", "Геометрия", "Русский язык", "Литература",
            "Физика", "Химия", "Биология", "История",
            "Обществознание", "География", "Информатика",
            "Английский язык", "ОБЗР", "Труд", "Физкультура"
        ]
        var seen = Set<String>()
        var result: [String] = []
        for s in (subjects + base) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                result.append(trimmed)
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var body: some View {
        List {
            // Превью
            Section("Превью") {
                ThemePreviewCard(theme: theme)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    .listRowBackground(Color.clear)
            }

            // Готовые пресеты
            Section("Пресеты") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ThemePreset.allCases) { preset in
                            Button {
                                withAnimation(.snappy) {
                                    theme.applyPreset(preset)
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    LinearGradient(
                                        colors: preset.previewColors,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    .frame(width: 68, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                                    )

                                    Text(preset.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            // Фон
            Section("Фон") {
                Picker("Тип фона", selection: $theme.config.backgroundStyle) {
                    ForEach(AppBackgroundStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                if theme.config.backgroundStyle == .mesh {
                    HexColorPickerRow(title: "Цвет 1", hex: $theme.config.meshColor1Hex)
                    HexColorPickerRow(title: "Цвет 2", hex: $theme.config.meshColor2Hex)
                    HexColorPickerRow(title: "Цвет 3", hex: $theme.config.meshColor3Hex)
                }

                if theme.config.backgroundStyle == .wallpaper {
                    PhotosPicker(selection: $wallpaperPickerItem, matching: .images) {
                        Label(
                            theme.wallpaperImage == nil ? "Выбрать обои из галереи" : "Заменить обои",
                            systemImage: "photo.on.rectangle.angled"
                        )
                    }

                    if theme.wallpaperImage != nil {
                        Button {
                            withAnimation(.snappy) {
                                theme.applyColorsFromWallpaper()
                            }
                        } label: {
                            Label("Авто-цвета из обоев (как в ТГ)", systemImage: "wand.and.stars")
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Блюр")
                                Spacer()
                                Text("\(Int(theme.config.wallpaperBlur))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $theme.config.wallpaperBlur, in: 0...25, step: 1)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Затемнение")
                                Spacer()
                                Text("\(Int(theme.config.wallpaperDim * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $theme.config.wallpaperDim, in: 0...0.75, step: 0.05)
                        }

                        Button("Удалить обои", role: .destructive) {
                            theme.removeWallpaper()
                        }
                    }
                }
            }

            // Карточки и TabBar
            Section("Интерфейс и карточки") {
                Picker("Нижняя панель", selection: $theme.config.tabBarStyle) {
                    ForEach(AppTabBarStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Стиль карточек", selection: $theme.config.cardStyle) {
                    ForEach(AppCardStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Прозрачность карточек")
                        Spacer()
                        Text("\(Int(theme.config.cardOpacity * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $theme.config.cardOpacity, in: 0.35...1.0, step: 0.02)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Скругление углов")
                        Spacer()
                        Text("\(Int(theme.config.cardCornerRadius)) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $theme.config.cardCornerRadius, in: 8...28, step: 1)
                }

                Toggle("Свой цвет карточек", isOn: $theme.config.useCustomCardColor)
                if theme.config.useCustomCardColor {
                    HexColorPickerRow(title: "Цвет карточек", hex: $theme.config.cardHex)
                }

                Toggle("Свой цвет текста", isOn: $theme.config.useCustomTextColor)
                if theme.config.useCustomTextColor {
                    HexColorPickerRow(title: "Цвет текста", hex: $theme.config.textHex)
                }
            }

            // Шрифты и режим
            Section("Шрифт и фичи") {
                Picker("Шрифт", selection: $theme.config.fontStyle) {
                    ForEach(AppFontStyle.allCases) { font in
                        Text(font.rawValue).tag(font)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Компактный режим", isOn: $theme.config.compactMode)
                Toggle("Конфетти за пятёрку", isOn: $theme.config.confettiOnFive)
            }

            // Цвета (палитра + HEX)
            Section("Цвета и оценки (HEX)") {
                HexColorPickerRow(title: "Акцент", hex: $theme.config.accentHex)
                HexColorPickerRow(title: "Прогресс урока", hex: $theme.config.progressHex)
                HexColorPickerRow(title: "Оценка «5»", hex: $theme.config.grade5Hex)
                HexColorPickerRow(title: "Оценка «4»", hex: $theme.config.grade4Hex)
                HexColorPickerRow(title: "Оценка «3»", hex: $theme.config.grade3Hex)
                HexColorPickerRow(title: "Оценка «2»", hex: $theme.config.grade2Hex)
            }

            // Эмодзи предметов
            Section("Эмодзи предметов") {
                NavigationLink {
                    SubjectEmojiEditorView(theme: theme, subjects: allSubjects)
                } label: {
                    HStack {
                        Text("Иконки предметов")
                        Spacer()
                        Text("\(theme.config.subjectEmojis.count) задано")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Поделиться темой (как в ТГ)
            Section(
                header: Text("Обмен темами"),
                footer: Text("Скинь код другу — он вставит его сюда и получит точно такую же тему.")
            ) {
                Button {
                    UIPasteboard.general.string = theme.exportThemeCode()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    shareFeedback = "Код темы скопирован в буфер"
                } label: {
                    Label("Скопировать код моей темы", systemImage: "doc.on.doc")
                }

                Button {
                    importCodeInput = UIPasteboard.general.string ?? ""
                    showImportAlert = true
                } label: {
                    Label("Импортировать тему по коду", systemImage: "square.and.arrow.down")
                }

                if let shareFeedback {
                    Text(shareFeedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // Сброс
            Section {
                Button("Сбросить внешку по умолчанию", role: .destructive) {
                    showResetConfirm = true
                }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .navigationTitle("Внешка")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: wallpaperPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    theme.saveWallpaper(data, autoTheme: true)
                }
                wallpaperPickerItem = nil
            }
        }
        .alert("Импорт темы", isPresented: $showImportAlert) {
            TextField("holydiary-theme:...", text: $importCodeInput)
            Button("Применить") {
                if theme.importThemeCode(importCodeInput) {
                    shareFeedback = "Тема применена!"
                } else {
                    shareFeedback = "Кривой код темы"
                }
            }
            Button("Отмена", role: .cancel) {}
        }
        .confirmationDialog("Сбросить тему?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Сбросить всё", role: .destructive) {
                theme.resetToDefault()
            }
            Button("Отмена", role: .cancel) {}
        }
    }
}

// MARK: - Live Preview Card

private struct ThemePreviewCard: View {
    @ObservedObject var theme: ThemeManager

    var body: some View {
        ZStack {
            AppThemeBackgroundView(theme: theme)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("1")
                        .font(.system(.subheadline, design: theme.fontDesign, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(theme.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .foregroundStyle(.white)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Физика · 109")
                            .font(.system(.headline, design: theme.fontDesign, weight: .bold))
                            .foregroundStyle(theme.primaryTextColor)
                        Text("08:00 – 08:40")
                            .font(.system(.caption2, design: theme.fontDesign).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        ForEach([5, 4, 3, 2], id: \.self) { m in
                            let c = theme.gradeColor(for: m)
                            Text("\(m)")
                                .font(.system(.caption, design: theme.fontDesign, weight: .bold))
                                .frame(width: 24, height: 24)
                                .background(c.opacity(0.18), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .foregroundStyle(c)
                        }
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.progressColor.opacity(0.18))
                        Capsule().fill(theme.progressColor).frame(width: geo.size.width * 0.65)
                    }
                }
                .frame(height: 6)
            }
            .padding(theme.cardPadding)
            .themedCard(theme, strokeColor: theme.accentColor.opacity(0.6), lineWidth: 1.5)
            .padding(14)
        }
        .frame(height: 122)
    }
}

// MARK: - Color Picker + HEX Row

private struct HexColorPickerRow: View {
    let title: String
    @Binding var hex: String

    @State private var draftHex: String = ""

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(themeHex: hex) },
            set: { newColor in
                let converted = newColor.toThemeHex()
                hex = converted
                draftHex = converted
            }
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer()

            TextField("#007AFF", text: $draftHex)
                .font(.caption.monospaced().weight(.semibold))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .frame(width: 82)
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onChange(of: draftHex) { _, newValue in
                    if Color.isValidThemeHex(newValue) {
                        let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "#", with: "")
                            .uppercased()
                        let formatted = "#\(clean)"
                        if hex != formatted {
                            hex = formatted
                        }
                    }
                }
                .onSubmit {
                    if !Color.isValidThemeHex(draftHex) {
                        draftHex = hex
                    }
                }

            ColorPicker("", selection: colorBinding, supportsOpacity: false)
                .labelsHidden()
        }
        .onAppear {
            draftHex = hex
        }
        .onChange(of: hex) { _, newValue in
            if draftHex.uppercased() != newValue.uppercased() {
                draftHex = newValue
            }
        }
    }
}

// MARK: - Subject Emojis Editor

private struct SubjectEmojiEditorView: View {
    @ObservedObject var theme: ThemeManager
    let subjects: [String]

    var body: some View {
        List {
            Section(footer: Text("Оставь поле пустым, чтобы убрать эмодзи у предмета.")) {
                ForEach(subjects, id: \.self) { subject in
                    HStack {
                        Text(subject)
                            .lineLimit(1)
                        Spacer()
                        TextField(
                            "—",
                            text: Binding(
                                get: { theme.emoji(for: subject) ?? "" },
                                set: { theme.setEmoji(String($0.prefix(2)), for: subject) }
                            )
                        )
                        .multilineTextAlignment(.center)
                        .frame(width: 48)
                        .padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .navigationTitle("Эмодзи предметов")
        .navigationBarTitleDisplayMode(.inline)
    }
}