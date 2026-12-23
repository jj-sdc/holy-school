import SwiftUI

@main
struct HolyDiaryApp: App {
    var body: some Scene {
        WindowGroup {
            ContentPlaceholderView()
        }
    }
}

private struct ContentPlaceholderView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            Text("holy diary")
                .font(.largeTitle.bold())
            Text("Тестовая сборка работает")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}