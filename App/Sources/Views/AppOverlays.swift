import SwiftUI

// MARK: - New Year Snowfall Overlay

struct SnowfallOverlayView: View {
    @Environment(\.colorScheme) private var colorScheme

    private struct Flake {
        let seedX: Double
        let speed: Double
        let size: Double
        let swayAmp: Double
        let swaySpeed: Double
        let phase: Double
        let alpha: Double
    }

    private let flakes: [Flake] = (0..<42).map { i in
        let d = Double(i)
        let r1 = sin(d * 12.9898 + 1.23) * 43758.5453
        let r2 = sin(d * 78.233 + 4.56) * 43758.5453
        let r3 = sin(d * 45.164 + 7.89) * 43758.5453
        let f1 = r1 - floor(r1)
        let f2 = r2 - floor(r2)
        let f3 = r3 - floor(r3)
        return Flake(
            seedX: f1,
            speed: 28 + f2 * 36,
            size: 3.0 + f3 * 4.5,
            swayAmp: 12 + f1 * 20,
            swaySpeed: 0.7 + f2 * 1.1,
            phase: f3 * .pi * 2,
            alpha: 0.28 + f2 * 0.42
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let baseColor: Color = colorScheme == .dark
                ? Color.white
                : Color(red: 0.42, green: 0.68, blue: 0.96)

            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let totalH = size.height + 30

                for flake in flakes {
                    let y = (t * flake.speed + flake.phase * 140)
                        .truncatingRemainder(dividingBy: totalH) - 15
                    let x = flake.seedX * size.width + sin(t * flake.swaySpeed + flake.phase) * flake.swayAmp
                    let rect = CGRect(
                        x: x - flake.size / 2,
                        y: y - flake.size / 2,
                        width: flake.size,
                        height: flake.size
                    )
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(baseColor.opacity(flake.alpha))
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Welcome Greeting Splash

struct WelcomeGreetingOverlay: View {
    let firstName: String
    let hasRecentTwo: Bool
    let isNewYearMode: Bool
    let onDismiss: () -> Void

    @State private var greetingText: String = ""
    @State private var bottomText: String = ""
    @State private var appear = false

    private static let greetings: [(String) -> String] = [
        { "Приветствую, \($0)" },
        { "Здарова, \($0)" },
        { "О, \($0) зашёл" },
        { "Ну чё, \($0), погнали" },
        { "С возвращением, \($0)" },
        { "Йоу, \($0)" },
        { "Опять грызть гранит, \($0)?" },
        { "Салют, \($0)" },
        { "На месте, \($0)?" }
    ]

    private static let badMarkFooters: [String] = [
        "Тебе пиздец дома...",
        "Советую не открывать оценки при родителях...",
        "Там двойка прилетела, крепись...",
        "Маме лучше сегодня на глаза не попадаться...",
        "Проверь, не сменили ли дома замок...",
        "Ну... зато характер закаляется...",
        "Пахнет лишением компа, брат..."
    ]

    private static let chillFooters: [String] = [
        "Двоек вроде нет, живём...",
        "Пока без проёбов, красава...",
        "Дома сегодня без допроса...",
        "Можно дышать спокойно...",
        "Полёт нормальный..."
    ]

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Spacer()

                Image(systemName: isNewYearMode ? "snowflake" : "sparkles")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(isNewYearMode ? Color.cyan : Color.accentColor)
                    .scaleEffect(appear ? 1.0 : 0.7)

                Text(greetingText)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                Spacer()

                if !bottomText.isEmpty {
                    Text(bottomText)
                        .font(.subheadline)
                        .italic()
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.bottom, 54)
                }
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 12)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onDismiss()
        }
        .onAppear {
            let pick = Self.greetings.randomElement() ?? Self.greetings[0]
            greetingText = pick(firstName)
            if hasRecentTwo {
                bottomText = Self.badMarkFooters.randomElement() ?? "Тебе пиздец дома..."
            } else {
                bottomText = Self.chillFooters.randomElement() ?? ""
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                appear = true
            }
        }
    }
}

// MARK: - Lock Screen (Passcode + Face ID)

struct AppLockOverlayView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore

    @State private var enteredPin: String = ""
    @State private var wrongAttempt = false

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            if store.isPasscodeEnabled {
                VStack(spacing: 28) {
                    Spacer()

                    VStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(Color.accentColor)

                        Text("Введи код-пароль")
                            .font(.system(.title3, design: .rounded, weight: .bold))
                    }

                    PinDotsRow(count: enteredPin.count, isError: wrongAttempt)

                    Spacer()

                    PinKeypadView(
                        showBiometrics: viewModel.faceIDEnabled,
                        biometryIcon: BiometricAuthManager.shared.biometryDisplayName == "Face ID" ? "faceid" : "touchid",
                        onDigit: appendDigit,
                        onDelete: deleteDigit,
                        onBiometrics: {
                            Task { await viewModel.unlockWithBiometrics() }
                        }
                    )
                    .padding(.bottom, 36)
                }
                .padding(.horizontal, 24)
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Color.accentColor)

                    Text("holy diary заблокирован")
                        .font(.system(.title2, design: .rounded, weight: .bold))

                    Button("Разблокировать") {
                        Task { await viewModel.unlockWithBiometrics() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
    }

    private func appendDigit(_ digit: String) {
        guard enteredPin.count < 4 else { return }
        wrongAttempt = false
        enteredPin.append(digit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if enteredPin.count == 4 {
            if store.verifyPasscode(enteredPin) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(.easeOut(duration: 0.2)) {
                    viewModel.isLocked = false
                }
                enteredPin = ""
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                withAnimation(.default) {
                    wrongAttempt = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    enteredPin = ""
                    wrongAttempt = false
                }
            }
        }
    }

    private func deleteDigit() {
        guard !enteredPin.isEmpty else { return }
        enteredPin.removeLast()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// MARK: - Passcode Setup Sheet

struct PasscodeSetupSheet: View {
    @ObservedObject var store: LocalUserStore
    @Environment(\.dismiss) private var dismiss

    @State private var firstPin: String = ""
    @State private var currentPin: String = ""
    @State private var isConfirmStep = false
    @State private var mismatchError = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(Color.accentColor)

                    Text(isConfirmStep ? "Повтори код-пароль" : "Придумай код-пароль")
                        .font(.system(.title3, design: .rounded, weight: .bold))

                    if mismatchError {
                        Text("Коды не совпали, попробуй снова")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else {
                        Text("4 цифры для входа в holy diary")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                PinDotsRow(count: currentPin.count, isError: mismatchError)

                Spacer()

                PinKeypadView(
                    showBiometrics: false,
                    biometryIcon: "faceid",
                    onDigit: handleDigit,
                    onDelete: {
                        if !currentPin.isEmpty { currentPin.removeLast() }
                    },
                    onBiometrics: {}
                )
                .padding(.bottom, 28)
            }
            .padding(.horizontal, 24)
            .navigationTitle("Код-пароль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
    }

    private func handleDigit(_ digit: String) {
        guard currentPin.count < 4 else { return }
        mismatchError = false
        currentPin.append(digit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if currentPin.count == 4 {
            if !isConfirmStep {
                firstPin = currentPin
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    currentPin = ""
                    isConfirmStep = true
                }
            } else {
                if currentPin == firstPin {
                    store.setPasscode(currentPin)
                    dismiss()
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    mismatchError = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        currentPin = ""
                        firstPin = ""
                        isConfirmStep = false
                    }
                }
            }
        }
    }
}

// MARK: - Shared PIN Components

private struct PinDotsRow: View {
    let count: Int
    let isError: Bool

    var body: some View {
        HStack(spacing: 18) {
            ForEach(0..<4, id: \.self) { idx in
                Circle()
                    .fill(idx < count ? (isError ? Color.red : Color.accentColor) : Color.clear)
                    .frame(width: 14, height: 14)
                    .overlay(
                        Circle()
                            .strokeBorder(isError ? Color.red : Color.primary.opacity(0.35), lineWidth: 1.5)
                    )
            }
        }
        .offset(x: isError ? -6 : 0)
        .animation(.default, value: isError)
    }
}

private struct PinKeypadView: View {
    let showBiometrics: Bool
    let biometryIcon: String
    let onDigit: (String) -> Void
    let onDelete: () -> Void
    let onBiometrics: () -> Void

    private let rows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"]
    ]

    var body: some View {
        VStack(spacing: 16) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 24) {
                    ForEach(row, id: \.self) { digit in
                        PinKeyButton(label: digit) {
                            onDigit(digit)
                        }
                    }
                }
            }

            HStack(spacing: 24) {
                if showBiometrics {
                    Button(action: onBiometrics) {
                        Image(systemName: biometryIcon)
                            .font(.title2)
                            .frame(width: 72, height: 72)
                    }
                    .foregroundStyle(Color.accentColor)
                } else {
                    Color.clear.frame(width: 72, height: 72)
                }

                PinKeyButton(label: "0") {
                    onDigit("0")
                }

                Button(action: onDelete) {
                    Image(systemName: "delete.left.fill")
                        .font(.title3)
                        .frame(width: 72, height: 72)
                }
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct PinKeyButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .frame(width: 72, height: 72)
                .background(
                    Circle()
                        .fill(Color(.secondarySystemGroupedBackground))
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}