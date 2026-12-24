import SwiftUI
import UIKit

struct AvatarCropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct AvatarCropperView: View {
    let onSave: (Data) -> Void

    @Environment(\.dismiss) private var dismiss

    private let normalizedImage: UIImage

    @State private var zoom: CGFloat = 1.0
    @State private var lastZoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var isInteracting: Bool = false

    init(image: UIImage, onSave: @escaping (Data) -> Void) {
        self.normalizedImage = image.normalizedUp(maxDimension: 1600)
        self.onSave = onSave
    }

    var body: some View {
        GeometryReader { geo in
            let cropSize = max(220, min(geo.size.width - 36, geo.size.height - 230, 340))
            let imgSize = normalizedImage.size
            let baseScale = max(cropSize / max(1, imgSize.width), cropSize / max(1, imgSize.height))
            let dispW = imgSize.width * baseScale
            let dispH = imgSize.height * baseScale

            ZStack {
                Color.black.ignoresSafeArea()

                // Картинка с зумом и перетаскиванием
                Image(uiImage: normalizedImage)
                    .resizable()
                    .frame(width: dispW, height: dispH)
                    .scaleEffect(zoom)
                    .offset(offset)

                // Тёмная маска с вырезом под кружок
                CircleCutoutShape(diameter: cropSize)
                    .fill(Color.black.opacity(0.68), style: FillStyle(eoFill: true))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                // Сетка при движении + белая обводка круга
                ZStack {
                    if isInteracting {
                        CircleGridLines()
                            .stroke(Color.white.opacity(0.32), lineWidth: 0.7)
                            .frame(width: cropSize, height: cropSize)
                            .clipShape(Circle())
                            .transition(.opacity)
                    }

                    Circle()
                        .strokeBorder(Color.white.opacity(0.9), lineWidth: 2)
                        .frame(width: cropSize, height: cropSize)
                }
                .animation(.easeOut(duration: 0.16), value: isInteracting)
                .allowsHitTesting(false)

                // Верх и низ (кнопки)
                VStack {
                    HStack {
                        Button("Отмена") {
                            dismiss()
                        }
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.14), in: Capsule())

                        Spacer()

                        Text("Аватарка")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.white)

                        Spacer()

                        Button("Сброс") {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                zoom = 1.0
                                lastZoom = 1.0
                                offset = .zero
                                lastOffset = .zero
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(zoom > 1.01 || offset != .zero ? Color.white : Color.white.opacity(0.4))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .disabled(zoom <= 1.01 && offset == .zero)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)

                    Spacer()

                    VStack(spacing: 14) {
                        Text("Двигай и приближай двумя пальцами")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.65))

                        Button {
                            if let data = exportCroppedData(dispW: dispW, dispH: dispH, cropSize: cropSize) {
                                onSave(data)
                                dismiss()
                            }
                        } label: {
                            Text("Поставить аватарку")
                                .font(.system(.headline, design: .rounded, weight: .bold))
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 22)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        isInteracting = true
                        let proposed = CGSize(
                            width: lastOffset.width + value.translation.width,
                            height: lastOffset.height + value.translation.height
                        )
                        offset = clampedOffset(proposed, zoom: zoom, dispW: dispW, dispH: dispH, cropSize: cropSize)
                    }
                    .onEnded { _ in
                        lastOffset = offset
                        isInteracting = false
                    }
                    .simultaneously(
                        with: MagnifyGesture()
                            .onChanged { value in
                                isInteracting = true
                                let nextZoom = min(4.0, max(1.0, lastZoom * value.magnification))
                                zoom = nextZoom
                                offset = clampedOffset(offset, zoom: nextZoom, dispW: dispW, dispH: dispH, cropSize: cropSize)
                            }
                            .onEnded { _ in
                                lastZoom = zoom
                                lastOffset = offset
                                isInteracting = false
                            }
                    )
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    if zoom > 1.1 {
                        zoom = 1.0
                        lastZoom = 1.0
                        offset = .zero
                        lastOffset = .zero
                    } else {
                        zoom = 2.0
                        lastZoom = 2.0
                    }
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
        .statusBarHidden(true)
    }

    private func clampedOffset(
        _ proposed: CGSize,
        zoom z: CGFloat,
        dispW: CGFloat,
        dispH: CGFloat,
        cropSize: CGFloat
    ) -> CGSize {
        let maxX = max(0, (dispW * z - cropSize) / 2)
        let maxY = max(0, (dispH * z - cropSize) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, proposed.width)),
            height: min(maxY, max(-maxY, proposed.height))
        )
    }

    private func exportCroppedData(dispW: CGFloat, dispH: CGFloat, cropSize: CGFloat) -> Data? {
        let outputSize: CGFloat = 512
        let ratio = outputSize / cropSize
        let drawW = dispW * zoom * ratio
        let drawH = dispH * zoom * ratio
        let originX = (outputSize - drawW) / 2 + offset.width * ratio
        let originY = (outputSize - drawH) / 2 + offset.height * ratio

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: outputSize, height: outputSize),
            format: format
        )
        let result = renderer.image { _ in
            normalizedImage.draw(in: CGRect(x: originX, y: originY, width: drawW, height: drawH))
        }
        return result.jpegData(compressionQuality: 0.88)
    }
}

private struct CircleCutoutShape: Shape {
    let diameter: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        let circleRect = CGRect(
            x: rect.midX - diameter / 2,
            y: rect.midY - diameter / 2,
            width: diameter,
            height: diameter
        )
        path.addEllipse(in: circleRect)
        return path
    }
}

private struct CircleGridLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        for i in 1...2 {
            let x = w * CGFloat(i) / 3
            let y = h * CGFloat(i) / 3
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: h))
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: w, y: y))
        }
        return path
    }
}

private extension UIImage {
    func normalizedUp(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        let scaleFactor = maxSide > maxDimension ? (maxDimension / maxSide) : 1.0
        let targetSize = CGSize(
            width: max(1, (size.width * scaleFactor).rounded()),
            height: max(1, (size.height * scaleFactor).rounded())
        )
        if imageOrientation == .up && scaleFactor == 1.0 {
            return self
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}