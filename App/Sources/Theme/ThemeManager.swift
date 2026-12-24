import SwiftUI
import UIKit

// MARK: - Theme Enums

enum AppBackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case system = "Системный"
    case mesh = "Градиент"
    case wallpaper = "Обои"

    var id: String { rawValue }
}

enum AppTabBarStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case floatingPill = "Пилюля"
    case classic = "Классика"

    var id: String { rawValue }
}

enum AppCardStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case solid = "Сплошной"
    case glass = "Стекло"

    var id: String { rawValue }
}

enum AppFontStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case rounded = "Округлый"
    case standard = "Обычный"
    case monospaced = "Моно"

    var id: String { rawValue }

    var design: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .standard: return .default
        case .monospaced: return .monospaced
        }
    }
}

// MARK: - Theme Config

struct ThemeConfig: Codable, Equatable, Sendable {
    var backgroundStyle: AppBackgroundStyle = .system
    var wallpaperFilename: String? = nil
    var wallpaperBlur: Double = 6.0
    var wallpaperDim: Double = 0.25

    var meshColor1Hex: String = "#1D4ED8"
    var meshColor2Hex: String = "#7C3AED"
    var meshColor3Hex: String = "#0F172A"

    var tabBarStyle: AppTabBarStyle = .floatingPill
    var cardStyle: AppCardStyle = .solid
    var cardOpacity: Double = 0.94
    var cardCornerRadius: Double = 20.0

    var fontStyle: AppFontStyle = .rounded
    var compactMode: Bool = false
    var confettiOnFive: Bool = true

    var useCustomCardColor: Bool = false
    var useCustomTextColor: Bool = false

    var accentHex: String = "#007AFF"
    var progressHex: String = "#007AFF"
    var cardHex: String = "#1C1C1E"
    var textHex: String = "#FFFFFF"

    var grade5Hex: String = "#34C759"
    var grade4Hex: String = "#007AFF"
    var grade3Hex: String = "#FF9500"
    var grade2Hex: String = "#FF3B30"

    var subjectEmojis: [String: String] = [:]
}

// MARK: - Built-in Presets

enum ThemePreset: String, CaseIterable, Identifiable {
    case system = "Стандарт"
    case neon = "Неон"
    case midnight = "Ночь"
    case glass = "Стекло"

    var id: String { rawValue }

    var previewColors: [Color] {
        switch self {
        case .system: return [Color(themeHex: "#007AFF"), Color(themeHex: "#34C759")]
        case .neon: return [Color(themeHex: "#A855F7"), Color(themeHex: "#EC4899")]
        case .midnight: return [Color(themeHex: "#0F172A"), Color(themeHex: "#38BDF8")]
        case .glass: return [Color(themeHex: "#0EA5E9"), Color(themeHex: "#6366F1")]
        }
    }

    func makeConfig(preserving wallpaper: String?, emojis: [String: String]) -> ThemeConfig {
        var c = ThemeConfig()
        c.wallpaperFilename = wallpaper
        c.subjectEmojis = emojis

        switch self {
        case .system:
            break
        case .neon:
            c.backgroundStyle = .mesh
            c.meshColor1Hex = "#3B0764"
            c.meshColor2Hex = "#BE185D"
            c.meshColor3Hex = "#09090B"
            c.cardStyle = .glass
            c.cardOpacity = 0.82
            c.accentHex = "#E879F9"
            c.progressHex = "#F472B6"
            c.grade5Hex = "#4ADE80"
            c.grade4Hex = "#38BDF8"
            c.grade3Hex = "#FACC15"
            c.grade2Hex = "#FB7185"
        case .midnight:
            c.backgroundStyle = .mesh
            c.meshColor1Hex = "#0F172A"
            c.meshColor2Hex = "#1E3A8A"
            c.meshColor3Hex = "#020617"
            c.cardStyle = .solid
            c.useCustomCardColor = true
            c.cardHex = "#111827"
            c.cardOpacity = 0.90
            c.accentHex = "#38BDF8"
            c.progressHex = "#38BDF8"
        case .glass:
            c.backgroundStyle = .mesh
            c.meshColor1Hex = "#0EA5E9"
            c.meshColor2Hex = "#6366F1"
            c.meshColor3Hex = "#1E1B4B"
            c.cardStyle = .glass
            c.cardOpacity = 0.78
            c.cardCornerRadius = 24
            c.accentHex = "#60A5FA"
            c.progressHex = "#818CF8"
        }
        return c
    }
}

// MARK: - ThemeManager

@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    static let appGroupId = "group.com.jjsdc.holydiary"

    @Published var config: ThemeConfig {
        didSet { save() }
    }
    @Published var wallpaperImage: UIImage?

    private let baseDirectoryURL: URL
    private let configURL: URL

    private init() {
        let containerURL = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupId)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!

        self.baseDirectoryURL = containerURL.appendingPathComponent("HolyTheme", isDirectory: true)
        self.configURL = baseDirectoryURL.appendingPathComponent("theme_config.json")

        try? FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(ThemeConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = ThemeConfig()
        }

        if let filename = config.wallpaperFilename {
            let path = baseDirectoryURL.appendingPathComponent(filename).path
            self.wallpaperImage = UIImage(contentsOfFile: path)
        }
    }

    // MARK: - Resolved Colors & Metrics

    var accentColor: Color { Color(themeHex: config.accentHex) }
    var progressColor: Color { Color(themeHex: config.progressHex) }
    var meshColor1: Color { Color(themeHex: config.meshColor1Hex) }
    var meshColor2: Color { Color(themeHex: config.meshColor2Hex) }
    var meshColor3: Color { Color(themeHex: config.meshColor3Hex) }

    var primaryTextColor: Color {
        config.useCustomTextColor ? Color(themeHex: config.textHex) : .primary
    }

    var cardCornerRadius: CGFloat { CGFloat(config.cardCornerRadius) }
    var cardPadding: CGFloat { config.compactMode ? 10 : 14 }
    var listSpacing: CGFloat { config.compactMode ? 7 : 10 }
    var fontDesign: Font.Design { config.fontStyle.design }

    func gradeColor(for mark: Int) -> Color {
        switch mark {
        case 5: return Color(themeHex: config.grade5Hex)
        case 4: return Color(themeHex: config.grade4Hex)
        case 3: return Color(themeHex: config.grade3Hex)
        default: return Color(themeHex: config.grade2Hex)
        }
    }

    func gradeColor(for average: Double, thresholds: GradeThresholds) -> Color {
        if average >= thresholds.five { return Color(themeHex: config.grade5Hex) }
        if average >= thresholds.four { return Color(themeHex: config.grade4Hex) }
        if average >= thresholds.three { return Color(themeHex: config.grade3Hex) }
        return Color(themeHex: config.grade2Hex)
    }

    // MARK: - Subject Emojis

    func emoji(for subject: String?) -> String? {
        guard let subject else { return nil }
        let key = subject.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let custom = config.subjectEmojis[key], !custom.isEmpty {
            return custom
        }
        return nil
    }

    func setEmoji(_ emoji: String, for subject: String) {
        let key = subject.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }
        let cleaned = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            config.subjectEmojis.removeValue(forKey: key)
        } else {
            config.subjectEmojis[key] = cleaned
        }
    }

    // MARK: - Wallpaper

    func saveWallpaper(_ data: Data) {
        if let old = config.wallpaperFilename {
            try? FileManager.default.removeItem(at: baseDirectoryURL.appendingPathComponent(old))
        }
        guard let img = UIImage(data: data) else { return }
        let resized = downscaleImage(img, maxSide: 1600)
        guard let jpeg = resized.jpegData(compressionQuality: 0.85) else { return }

        let filename = "wallpaper_\(UUID().uuidString).jpg"
        do {
            try jpeg.write(to: baseDirectoryURL.appendingPathComponent(filename), options: .atomic)
            wallpaperImage = resized
            config.wallpaperFilename = filename
            config.backgroundStyle = .wallpaper
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            return
        }
    }

    func removeWallpaper() {
        if let old = config.wallpaperFilename {
            try? FileManager.default.removeItem(at: baseDirectoryURL.appendingPathComponent(old))
        }
        wallpaperImage = nil
        config.wallpaperFilename = nil
        if config.backgroundStyle == .wallpaper {
            config.backgroundStyle = .system
        }
    }

    // MARK: - Presets & Reset

    func applyPreset(_ preset: ThemePreset) {
        config = preset.makeConfig(
            preserving: config.wallpaperFilename,
            emojis: config.subjectEmojis
        )
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func resetToDefault() {
        removeWallpaper()
        config = ThemeConfig()
    }

    private func downscaleImage(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxSide else { return image }
        let scale = maxSide / longest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }
}

// MARK: - HEX Color Helpers

extension Color {
    init(themeHex raw: String) {
        let hex = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .uppercased()

        var int: UInt64 = 0
        guard hex.count == 6, Scanner(string: hex).scanHexInt64(&int) else {
            self = .accentColor
            return
        }

        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self = Color(red: r, green: g, blue: b)
    }

    func toThemeHex() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return "#007AFF"
        }
        return String(
            format: "#%02X%02X%02X",
            Int(round(max(0, min(1, r)) * 255)),
            Int(round(max(0, min(1, g)) * 255)),
            Int(round(max(0, min(1, b)) * 255))
        )
    }

    static func isValidThemeHex(_ raw: String) -> Bool {
        let hex = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard hex.count == 6 else { return false }
        return UInt64(hex, radix: 16) != nil
    }
}

// MARK: - Reusable Background & Card Modifiers

struct AppThemeBackgroundView: View {
    @ObservedObject var theme: ThemeManager

    var body: some View {
        ZStack {
            switch theme.config.backgroundStyle {
            case .system:
                Color(.systemGroupedBackground)

            case .mesh:
                meshBackground

            case .wallpaper:
                if let img = theme.wallpaperImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .blur(radius: theme.config.wallpaperBlur, opaque: true)
                        .overlay(Color.black.opacity(theme.config.wallpaperDim))
                } else {
                    Color(.systemGroupedBackground)
                }
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var meshBackground: some View {
        let c1 = theme.meshColor1
        let c2 = theme.meshColor2
        let c3 = theme.meshColor3

        if #available(iOS 18.0, *) {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                    SIMD2<Float>(0, 0.5), SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1, 0.5),
                    SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1)
                ],
                colors: [
                    c1, c2, c3,
                    c2, c3, c1,
                    c3, c1, c2
                ]
            )
            .overlay(Color.black.opacity(0.18))
        } else {
            LinearGradient(
                colors: [c1, c2, c3],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(Color.black.opacity(0.15))
        }
    }
}

struct ThemedCardModifier: ViewModifier {
    @ObservedObject var theme: ThemeManager
    var strokeColor: Color?
    var lineWidth: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
        let stroke = strokeColor ?? Color.primary.opacity(theme.config.cardStyle == .glass ? 0.14 : 0.06)

        content
            .background {
                if theme.config.cardStyle == .glass {
                    shape
                        .fill(.ultraThinMaterial)
                        .opacity(max(0.35, theme.config.cardOpacity))
                        .overlay {
                            if theme.config.useCustomCardColor {
                                shape.fill(Color(themeHex: theme.config.cardHex).opacity(0.28))
                            }
                        }
                } else {
                    shape
                        .fill(
                            theme.config.useCustomCardColor
                            ? Color(themeHex: theme.config.cardHex)
                            : Color(.secondarySystemGroupedBackground)
                        )
                        .opacity(theme.config.cardOpacity)
                }
            }
            .overlay(
                shape.strokeBorder(stroke, lineWidth: lineWidth)
            )
    }
}

extension View {
    func themedCard(
        _ theme: ThemeManager,
        strokeColor: Color? = nil,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(ThemedCardModifier(theme: theme, strokeColor: strokeColor, lineWidth: lineWidth))
    }
}