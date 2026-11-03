import AppKit
import SiftCore
import SwiftUI

/// Sift's immersive backdrop: deep Riverbed teal with a faint scatter of sand and a few gold
/// grains, like the bottom of a sieve. Used behind home, scanning and the results band.
struct BrandBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(rgb: 0x16848F), Color(rgb: 0x0C5A62), Color(rgb: 0x07393F)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(colors: [.white.opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
            SandGrains()
        }
    }
}

/// Seeded so the grains sit in the same places every time instead of jumping on each redraw.
private struct SandGrains: View {
    var body: some View {
        Canvas { context, size in
            var random = SeededRandom(seed: 7)
            let count = Int(size.width * size.height / 2600)
            for index in 0..<count {
                let x = random.next() * size.width
                let y = random.next() * size.height
                let isGold = index % 23 == 0
                let radius = isGold ? 1.6 + random.next() * 1.4 : 0.6 + random.next() * 1.1
                let color = isGold ? Color(rgb: 0xEDBB55).opacity(0.55) : Color(rgb: 0xF1E9DC).opacity(0.10 + random.next() * 0.12)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

/// A white button for use on the teal backdrop.
struct OnBrandButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(large ? .title3.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(Color(rgb: 0x0B5961))
            .padding(.horizontal, large ? 24 : 18)
            .padding(.vertical, large ? 12 : 9)
            .background(.white, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Home

/// Before the first scan: one thing to do, and a big button to do it.
struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @State private var floating = false
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            BrandBackground().ignoresSafeArea()
            VStack(spacing: 26) {
                Spacer(minLength: 20)
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 168, height: 168)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
                    .offset(y: floating ? -6 : 4)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Text("Keep what matters.")
                        .font(.system(size: 40, weight: .bold))
                    Text("Sift finds the dependencies, caches and leftovers piling up on your Mac, explains each one, and clears what can be rebuilt.")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 560)
                }
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.35), lineWidth: 2)
                        .frame(width: 150, height: 150)
                        .scaleEffect(pulsing ? 1.18 : 1)
                        .opacity(pulsing ? 0 : 1)
                    Button {
                        Task { await model.scan() }
                    } label: {
                        Text("Scan")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(Color(rgb: 0x0B5961))
                            .frame(width: 132, height: 132)
                            .background(.white, in: Circle())
                            .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Scan this Mac")
                }
                .padding(.top, 6)
                HStack(spacing: 28) {
                    Promise(symbol: "eye", text: "Only reads while scanning")
                    Promise(symbol: "arrow.uturn.backward", text: "Everything can be undone")
                    Promise(symbol: "clock", text: "About a minute")
                }
                Spacer(minLength: 20)
            }
            .foregroundStyle(.white)
            .padding(32)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { floating = true }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulsing = true }
        }
    }
}

private struct Promise: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .foregroundStyle(.white.opacity(0.75))
    }
}

// MARK: - Scanning

/// The whole window while a scan runs: what's being measured, how much is found so far, and
/// each category lighting up as it finishes.
struct ScanningScreen: View {
    @Environment(AppModel.self) private var model
    @State private var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = FindingCategory.allCases.count
        let done = model.finishedCategories.count
        let current = FindingCategory.allCases.first { !model.finishedCategories.contains($0) }
        ZStack {
            BrandBackground().ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer(minLength: 16)
                ZStack {
                    Circle().stroke(.white.opacity(0.14), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: Double(done) / Double(total))
                        .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.smooth(duration: 0.6), value: done)
                    // A light sweep keeps moving between steps, so the screen never looks stuck.
                    Circle()
                        .trim(from: 0, to: 0.12)
                        .stroke(.white.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .padding(14)
                        .rotationEffect(.degrees(spinning ? 360 : 0))
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 140, height: 140)
                        .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
                }
                .frame(width: 220, height: 220)
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("Scanning your Mac").font(.system(size: 32, weight: .bold))
                    Text(current.map { "Measuring \($0.title.lowercased())…" } ?? "Putting it together…")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.75))
                        .contentTransition(.opacity)
                        .animation(.smooth, value: current)
                }

                VStack(spacing: 2) {
                    AnimatedBytes(bytes: model.scanFoundBytes)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("found so far").font(.callout).foregroundStyle(.white.opacity(0.7))
                }

                HStack(spacing: 10) {
                    ForEach(FindingCategory.allCases) { category in
                        let finished = model.finishedCategories.contains(category)
                        HStack(spacing: 6) {
                            Image(systemName: finished ? "checkmark.circle.fill" : category.symbol)
                                .contentTransition(.symbolEffect(.replace))
                            Text(shortName(category))
                        }
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(finished ? Theme.color(for: category).opacity(0.9) : .white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white.opacity(finished ? 1 : 0.7))
                        .animation(.bouncy, value: finished)
                    }
                }
                ElapsedLabel().font(.callout).foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 16)
            }
            .foregroundStyle(.white)
            .padding(32)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { spinning = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Scanning, \(done) of \(total) done")
    }

    private func shortName(_ category: FindingCategory) -> String {
        switch category {
        case .projectClutter: "Projects"
        case .packageCaches: "Caches"
        case .appLeftovers: "Leftovers"
        case .toolchain: "Toolchains"
        case .downloads: "Downloads"
        }
    }
}

private struct ElapsedLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text("\(Int(context.date.timeIntervalSince(model.scanStartedAt ?? context.date))) s · usually about a minute")
                .monospacedDigit()
        }
    }
}
