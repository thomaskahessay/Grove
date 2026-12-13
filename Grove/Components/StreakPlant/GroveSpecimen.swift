import SwiftUI

/// Visible bounds in the transparent, 1983 × 793 botanical atlas, in stage order.
struct GroveSpecimen: View {
    let stage: PlantStage

    private static let bounds: [CGRect] = [
        CGRect(x: 110, y: 50, width: 190, height: 294),
        CGRect(x: 470, y: 70, width: 228, height: 210),
        CGRect(x: 848, y: 48, width: 240, height: 240),
        CGRect(x: 1208, y: 6, width: 295, height: 302),
        CGRect(x: 1556, y: 27, width: 398, height: 339),
        CGRect(x: 0, y: 409, width: 400, height: 365),
        CGRect(x: 425, y: 397, width: 248, height: 378),
        CGRect(x: 712, y: 406, width: 340, height: 370),
        CGRect(x: 1056, y: 403, width: 466, height: 368),
        CGRect(x: 1525, y: 400, width: 458, height: 375)
    ]

    var body: some View {
        let rect = Self.bounds[stage.rawValue]
        GeometryReader { proxy in
            let scale = min(proxy.size.width / rect.width, proxy.size.height / rect.height)
            Image("BotanicalAtlas")
                .resizable()
                .frame(width: 1983 * scale, height: 793 * scale)
                .offset(x: -rect.minX * scale, y: -rect.minY * scale)
                .frame(width: rect.width * scale, height: rect.height * scale, alignment: .topLeading)
                .clipped()
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
    }
}
