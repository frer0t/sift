import AppKit
import SiftCore
import SwiftUI

/// First-launch welcome: what Sift does, what it looks at, and Full Disk Access.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    private let steps = 3

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch model.onboardingStep {
                case 0: WelcomeStep()
                case 1: WhatSiftReadsStep()
                default: FullDiskAccessStep()
                }
            }
            .id(model.onboardingStep)
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 48)
            .padding(.top, 36)

            Footer(steps: steps)
        }
        .frame(width: 640, height: 560)
        .background(Theme.canvas)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .clipped()
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    @State private var floating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 24) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .offset(y: floating ? -5 : 3)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { floating = true }
                }
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Welcome to Sift").font(.system(size: 32, weight: .bold))
                Text("Keep what matters.").font(.title3.weight(.medium)).foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 16) {
                Feature(symbol: "sparkle.magnifyingglass", title: "See what fills your disk",
                        text: "Project dependencies, package caches, leftovers from removed apps and big downloads, measured in about a minute.")
                    .appearIn(delay: 0.1)
                Feature(symbol: "lightbulb", title: "Know what each item is",
                        text: "Every finding says what it is, whether it's safe to clear, and how to get it back.")
                    .appearIn(delay: 0.18)
                Feature(symbol: "hand.raised", title: "You stay in control",
                        text: "Scanning only reads. Nothing is deleted unless you choose to.")
                    .appearIn(delay: 0.26)
            }
            .frame(maxWidth: 470)
        }
    }
}

private struct WhatSiftReadsStep: View {
    var body: some View {
        VStack(spacing: 22) {
            StepTitle(title: "What Sift looks at", subtitle: "Only the places developer clutter collects.")
            Card(padding: 8) {
                VStack(spacing: 0) {
                    Place(symbol: FindingCategory.projectClutter.symbol, title: "Your projects",
                          text: "node_modules, build output and virtual environments in ~/Documents")
                    Place(symbol: FindingCategory.packageCaches.symbol, title: "Package and build caches",
                          text: "pnpm, npm, Yarn, Gradle, CocoaPods, Homebrew, Xcode")
                    Place(symbol: FindingCategory.appLeftovers.symbol, title: "Library",
                          text: "Settings and data left behind by apps you've removed")
                    Place(symbol: FindingCategory.downloads.symbol, title: "Downloads",
                          text: "Disk images, installers and large videos")
                }
            }
            .appearIn(delay: 0.08)
            HStack(alignment: .top, spacing: 12) {
                IconBadge(symbol: "lock", color: Theme.safe, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nothing leaves your Mac").font(.headline)
                    Text("Sift never connects to the internet. Scan history stays in ~/Library/Application Support/Sift.")
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .appearIn(delay: 0.16)
        }
    }
}

private struct FullDiskAccessStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let granted = model.hasFullDiskAccess
        VStack(spacing: 22) {
            ZStack {
                IconBadge(symbol: granted ? "checkmark.shield.fill" : "lock.shield", color: granted ? Theme.safe : Theme.review, size: 64)
                    .contentTransition(.symbolEffect(.replace))
            }
            .animation(.bouncy, value: granted)
            StepTitle(title: granted ? "Full Disk Access is on" : "Allow Full Disk Access",
                      subtitle: "macOS hides parts of Library until you allow it. Without it, Sift can't measure every leftover or cache.")

            if granted {
                Pill(text: "Access granted", symbol: "checkmark", color: Theme.safe)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Card(padding: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Instruction(number: 1, text: "Click Open System Settings.")
                        Instruction(number: 2, text: "Turn on Sift in the list. If it isn't there, add it with the + button.")
                        Instruction(number: 3, text: "Come back here. This page updates by itself; macOS may ask to reopen Sift.")
                    }
                }
                .frame(maxWidth: 470)
                HStack(spacing: 10) {
                    Button("Open System Settings") { model.openFullDiskAccessSettings() }
                        .controlSize(.large)
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for access…").font(.callout).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
        .animation(.smooth, value: granted)
        // Check about once a second while this page is open, so it flips the moment access is granted.
        .task {
            while !Task.isCancelled {
                model.refreshAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

// MARK: - Footer

private struct Footer: View {
    @Environment(AppModel.self) private var model
    let steps: Int

    var body: some View {
        let step = model.onboardingStep
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                ForEach(0..<steps, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Theme.accent : Theme.separator)
                        .frame(width: index == step ? 22 : 8, height: 8)
                }
            }
            .animation(.snappy, value: step)
            .accessibilityElement()
            .accessibilityLabel("Step \(step + 1) of \(steps)")

            Spacer()

            if step == steps - 1 {
                Button("Scan Later") { model.finishOnboarding(startScan: false) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.trailing, 6)
            } else if step > 0 {
                Button("Back") { go(to: step - 1) }
                    .controlSize(.large)
            }
            Button(step == steps - 1 ? "Start Scan" : "Continue") {
                if step == steps - 1 { model.finishOnboarding(startScan: true) } else { go(to: step + 1) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: 1) }
    }

    private func go(to step: Int) {
        withAnimation(.smooth(duration: 0.35)) { model.onboardingStep = step }
    }
}

// MARK: - Pieces

private struct StepTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 28, weight: .bold))
            Text(subtitle)
                .font(.title3)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Feature: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct Place: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(symbol: symbol, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

/// One numbered step. The numbers matter: the person does these in order.
private struct Instruction: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.callout.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Theme.selection, in: Circle())
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
