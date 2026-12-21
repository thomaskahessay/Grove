import SwiftUI

/// A painted acorn tumbles into the grass and settles after a short bounce.
struct SeedTapAnimation: View {
    let onComplete: () -> Void
    @State private var start = Date()

    @Environment(\.groveTheme) private var theme

    var body: some View {
        TimelineView(.animation) { clock in
            let time = max(0, clock.date.timeIntervalSince(start))
            GeometryReader { proxy in
                let fall = min(time / 0.68, 1)
                let bounce = min(max((time - 0.68) / 0.32, 0), 1)
                let altitude = (1 - fall * fall) * 0.85 + 0.24 * bounce * (1 - bounce)
                let x = proxy.size.width * (0.82 - 0.10 * fall - 0.045 * bounce)
                let ground = proxy.size.height * 0.80
                let settle = min(max((time - 1) / 0.65, 0), 1)
                ZStack {
                    Ellipse()
                        .fill(.black.opacity(0.48 * max(0, 1 - altitude * 5)))
                        .frame(width: 34, height: 7)
                        .blur(radius: 3 + 9 * altitude)
                        .position(x: x, y: ground)
                    Group {
                        if theme == .classic {
                            Image(systemName: "leaf.fill").font(.title2).foregroundStyle(Color.groveSage)
                        } else {
                            GroveSpecimen(stage: .seed)
                        }
                    }
                        .frame(width: 32, height: 39)
                        .rotationEffect(.degrees(140 - 200 * fall - 56 * bounce))
                        .blur(radius: 0.85 * altitude)
                        .position(x: x, y: ground - 12 - proxy.size.height * altitude + 20 * settle)
                }
                .opacity(1 - settle * settle)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.78),
                                           .init(color: .clear, location: 0.82)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .task {
            do { try await Task.sleep(for: .seconds(1.65)) }
            catch { return }
            onComplete()
        }
        .accessibilityHidden(true)
    }
}
