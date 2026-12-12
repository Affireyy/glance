import SwiftUI

/// Shared animation curves. All of them turn off when Reduce Motion is enabled.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var smooth: Animation? { reduce ? nil : .smooth(duration: 0.28) }
    static var quick: Animation? { reduce ? nil : .easeOut(duration: 0.14) }
}

/// Three dots that take turns lighting up: a quiet "working on it" signal.
struct ThinkingDots: View {
    var body: some View {
        if Motion.reduce {
            dots(active: 1)
        } else {
            PhaseAnimator([0, 1, 2]) { phase in
                dots(active: phase)
            } animation: { _ in
                .easeInOut(duration: 0.32)
            }
        }
    }

    private func dots(active: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(.secondary)
                    .frame(width: 5, height: 5)
                    .opacity(i == active ? 1 : 0.3)
                    .scaleEffect(i == active ? 1.15 : 0.85)
            }
        }
    }
}

/// Text-style button with a little press feedback.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}
