import SwiftUI

// MARK: - Detailed 120Hz Snowfall

struct SnowfallOverlayView: View {
    let density: Int
    let seedOffset: Int

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    private struct Flake {
        let seedX: Double
        let speed: Double
        let radius: Double
        let swayAmp: Double
        let swaySpeed: Double
        let phase: Double
        let rotSpeed: Double
        let alpha: Double
        let detailed: Bool
    }

    private let flakes: [Flake]

    init(density: Int = 26, seedOffset: Int = 0) {
        self.density = density
        self.seedOffset = seedOffset
        self.flakes = (0..<density).map { i in
            let d = Double(i + seedOffset * 97)
            let r1 = sin(d * 12.9898 + 1.23) * 43758.5453
            let r2 = sin(d * 78.233 + 4.56) * 43758.5453
            let r3 = sin(d * 45.164 + 7.89) * 43758.5453
            let f1 = r1 - floor(r1)
            let f2 = r2 - floor(r2)
            let f3 = r3 - floor(r3)
            let radius = 3.2 + f3 * 5.2
            return Flake(
                seedX: f1,
                speed: 22 + f2 * 30,
                radius: radius,
                swayAmp: 10 + f1 * 18,
                swaySpeed: 0.6 + f2 * 0.9,
                phase: f3 * .pi * 2,
                rotSpeed: (f2 - 0.5) * 1.4,
                alpha: 0.25 + f2 * 0.45,
                detailed: radius > 5.0
            )
        }
    }

    var body: some View {
        TimelineView(.animation(paused: scenePhase != .active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let baseColor: Color = colorScheme == .dark
                ? Color.white
                : Color(red: 0.36, green: 0.64, blue: 0.95)

            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let totalH = size.height + 32

                for flake in flakes {
                    let y = (t * flake.speed + flake.phase * 150)
                        .truncatingRemainder(dividingBy: totalH) - 16
                    let x = flake.seedX * size.width + sin(t * flake.swaySpeed + flake.phase) * flake.swayAmp
                    let angle = flake.phase + t * flake.rotSpeed

                    let crystal = snowflakePath(
                        cx: x,
                        cy: y,
                        radius: flake.radius,
                        rotation: angle,
                        withBarbs: flake.detailed
                    )
                    context.stroke(
                        crystal,
                        with: .color(baseColor.opacity(flake.alpha)),
                        style: StrokeStyle(lineWidth: flake.detailed ? 1.05 : 0.9, lineCap: .round)
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func snowflakePath(
        cx: Double,
        cy: Double,
        radius r: Double,
        rotation: Double,
        withBarbs: Bool
    ) -> Path {
        var path = Path()
        for arm in 0..<6 {
            let a = rotation + Double(arm) * (.pi / 3.0)
            let ca = cos(a)
            let sa = sin(a)
            let ex = cx + ca * r
            let ey = cy + sa * r

            path.move(to: CGPoint(x: cx, y: cy))
            path.addLine(to: CGPoint(x: ex, y: ey))

            if withBarbs {
                let bx = cx + ca * (r * 0.58)
                let by = cy + sa * (r * 0.58)
                let barbLen = r * 0.36

                let a1 = a + 0.62
                let a2 = a - 0.62
                path.move(to: CGPoint(x: bx, y: by))
                path.addLine(to: CGPoint(x: bx + cos(a1) * barbLen, y: by + sin(a1) * barbLen))
                path.move(to: CGPoint(x: bx, y: by))
                path.addLine(to: CGPoint(x: bx + cos(a2) * barbLen, y: by + sin(a2) * barbLen))
            }
        }
        return path
    }
}

// MARK: - Welcome Greeting Splash

struct WelcomeGreetingOverlay: View {
    let firstName: String
    let hasRecentTwo: Bool
    let isNewYearMode: Bool
    var isUncensored: Bool = false
    let onDismiss: () -> Void

    @State private var greetingText: String = ""
    @State private var bottomText: String = ""
    @State private var appear = false

    private static let greetings: [(String) -> String] = [
        { "Приветствую, \($0)" },
        { "Здарова, \($0)" },
        { "О, \($0) зашёл" },
        { "С возвращением, \($0)" },
        { "Салют, \($0)" },
        { "На месте, \($0)?" }
    ]

    private static let badMarkFootersClean: [String] = [
        "Сегодня прилетела двойка, крепись...",
        "Советую не открывать оценки при родителях...",
        "Зато характер закаляется...",
        "Пахнет серьёзным разговором дома..."
    ]

    private static let badMarkFootersSpicy: [String] = [
        "Тебе пиздец дома...",
        "Там двойка прилетела, крепись...",
        "Проверь, не сменили ли дома замок...",
        "Пахнет лишением компа, брат..."
    ]

    private static let chillFootersClean: [String] = [
        "Двоек сегодня нет, живём...",
        "Дома сегодня без допроса...",
        "Можно дышать спокойно...",
        "Полёт нормальный..."
    ]

    private static let chillFootersSpicy: [String] = [
        "Пока без проёбов, красава...",
        "Двоек вроде нет, живём...",
        "Дома сегодня без допроса..."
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
                    .scaleEffect(appear ? 1.0 : 0.72)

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
                        .padding(.bottom, 56)
                }
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 10)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onDismiss()
        }
        .onAppear {
            let pick = Self.greetings.randomElement() ?? Self.greetings[0]
            greetingText = pick(firstName)
            if hasRecentTwo {
                let pool = isUncensored ? Self.badMarkFootersSpicy : Self.badMarkFootersClean
                bottomText = pool.randomElement() ?? ""
            } else {
                let pool = isUncensored ? Self.chillFootersSpicy : Self.chillFootersClean
                bottomText = pool.randomElement() ?? ""
            }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                appear = true
            }
        }
    }
}

// MARK: - Lock Screen (Seamless Face ID + Custom Glass Passcode + Brute-Force Lockout)

struct AppLockOverlayView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var store: LocalUserStore

    @State private var enteredPin: String = ""
    @State private var wrongAttempt = false

    var body: some View {
        ZStack {
            if store.isPasscodeEnabled {
                CustomPasscodeBackdrop()

                TimelineView(.periodic(from: .now, by: 1.0)) { _ in
                    let lockoutSec = store.passcodeLockoutRemainingSeconds
                    let isLockedOut = lockoutSec > 0

                    VStack(spacing: 24) {
                        Spacer()

                        VStack(spacing: 14) {
                            if let img = store.avatarImage {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 68, height: 68)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 2)
                                    )
                                    .shadow(color: Color.accentColor.opacity(0.22), radius: 14)
                            } else {
                                ZStack {
                                    Circle()
                                        .fill(Color.accentColor.opacity(0.16))
                                        .frame(width: 68, height: 68)
                                    Image(systemName: "lock.fill")
                                        .font(.title2.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }

                            VStack(spacing: 4) {
                                Text("holy diary")
                                    .font(.system(.title3, design: .rounded, weight: .bold))
                                if isLockedOut {
                                    Text("Слишком много попыток · подожди \(lockoutSec) сек")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.red)
                                } else {
                                    Text("Введи код-пароль")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        CustomPinIndicators(count: enteredPin.count, isError: wrongAttempt || isLockedOut)
                            .padding(.top, 4)

                        Spacer()

                        CustomGlassKeypad(
                            showBiometrics: viewModel.faceIDEnabled,
                            biometryIcon: BiometricAuthManager.shared.biometryDisplayName == "Face ID" ? "faceid" : "touchid",
                            onDigit: { digit in
                                guard !isLockedOut else { return }
                                appendDigit(digit)
                            },
                            onDelete: deleteDigit,
                            onBiometrics: {
                                Task { await viewModel.unlockWithBiometrics() }
                            }
                        )
                        .opacity(isLockedOut ? 0.45 : 1.0)
                        .padding(.bottom, 34)
                    }
                    .padding(.horizontal, 24)
                }
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()

                if viewModel.faceIDNeedsRetry {
                    Button {
                        Task { await viewModel.unlockWithBiometrics() }
                    } label: {
                        Image(systemName: BiometricAuthManager.shared.biometryDisplayName == "Face ID" ? "faceid" : "touchid")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 84, height: 84)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                            )
                    }
                    .buttonStyle(KeypadPressStyle())
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    private func appendDigit(_ digit: String) {
        guard enteredPin.count < 4, store.passcodeLockoutRemainingSeconds == 0 else { return }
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
                withAnimation(.spring(response: 0.2, dampingFraction: 0.3)) {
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
            ZStack {
                CustomPasscodeBackdrop()

                VStack(spacing: 24) {
                    Spacer()

                    VStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.accentColor.opacity(0.16))
                                .frame(width: 58, height: 58)
                            Image(systemName: isConfirmStep ? "checkmark.shield.fill" : "key.fill")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }

                        Text(isConfirmStep ? "Повтори код-пароль" : "Новый код-пароль")
                            .font(.system(.title3, design: .rounded, weight: .bold))

                        Text(mismatchError ? "Коды не совпали, давай ещё раз" : "Придумай 4 цифры для holy diary")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(mismatchError ? Color.red : Color.secondary)
                    }

                    CustomPinIndicators(count: currentPin.count, isError: mismatchError)

                    Spacer()

                    CustomGlassKeypad(
                        showBiometrics: false,
                        biometryIcon: "faceid",
                        onDigit: handleDigit,
                        onDelete: {
                            if !currentPin.isEmpty { currentPin.removeLast() }
                        },
                        onBiometrics: {}
                    )
                    .padding(.bottom, 26)
                }
                .padding(.horizontal, 24)
            }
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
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

// MARK: - Custom Glass Passcode Components

private struct CustomPasscodeBackdrop: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            Circle()
                .fill(Color.accentColor.opacity(0.14))
                .frame(width: 320, height: 320)
                .blur(radius: 70)
                .offset(x: -110, y: -240)

            Circle()
                .fill(Color.cyan.opacity(0.12))
                .frame(width: 280, height: 280)
                .blur(radius: 70)
                .offset(x: 130, y: 240)
        }
        .ignoresSafeArea()
    }
}

private struct CustomPinIndicators: View {
    let count: Int
    let isError: Bool

    var body: some View {
        HStack(spacing: 14) {
            ForEach(0..<4, id: \.self) { idx in
                let filled = idx < count
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(filled ? (isError ? Color.red : Color.accentColor) : Color(.secondarySystemGroupedBackground))
                    .frame(width: 22, height: 22)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isError ? Color.red : (filled ? Color.accentColor : Color.primary.opacity(0.14)),
                                lineWidth: 1.5
                            )
                    )
                    .scaleEffect(filled ? 1.12 : 1.0)
                    .shadow(color: filled ? (isError ? Color.red : Color.accentColor).opacity(0.35) : Color.clear, radius: 6)
                    .animation(.spring(response: 0.22, dampingFraction: 0.65), value: count)
            }
        }
        .offset(x: isError ? -8 : 0)
        .animation(.spring(response: 0.18, dampingFraction: 0.35), value: isError)
    }
}

private struct CustomGlassKeypad: View {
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
        VStack(spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 14) {
                    ForEach(row, id: \.self) { digit in
                        GlassKeyButton(label: digit) {
                            onDigit(digit)
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                if showBiometrics {
                    Button(action: onBiometrics) {
                        Image(systemName: biometryIcon)
                            .font(.title2.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity)
                            .frame(height: 64)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.12))
                            )
                    }
                    .buttonStyle(KeypadPressStyle())
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                }

                GlassKeyButton(label: "0") {
                    onDigit("0")
                }

                Button(action: onDelete) {
                    Image(systemName: "delete.left.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color(.secondarySystemGroupedBackground).opacity(0.7))
                        )
                }
                .buttonStyle(KeypadPressStyle())
            }
        }
        .frame(maxWidth: 310)
    }
}

private struct GlassKeyButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground).opacity(0.88))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(KeypadPressStyle())
    }
}

private struct KeypadPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: configuration.isPressed)
    }
}