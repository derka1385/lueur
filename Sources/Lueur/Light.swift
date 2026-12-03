import SwiftUI

/// Where the light is. Kept apart from AppState so a keystroke only redraws the light.
@Observable final class Light {
    var x: CGFloat = 0
    /// True when the next move of `x` is a carriage return or a jump (animate it with the page); false while typing.
    var glide = false
    var highlights: [Glow] = []
    /// Words to check (spelling): a small red neon around each, in overlay coordinates.
    var faults: [CGRect] = []
}

/// The carriage return: the page scroll (AppKit) and the lamp's glide (SwiftUI) share this exact curve and duration.
enum Carriage {
    static let duration = 0.22
    static let animation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: duration)
}

/// The rail sits a little below the middle, where the eye rests on a laptop screen.
func railY(_ height: CGFloat) -> CGFloat { (height * 0.62).rounded() }
/// Distance between the bottom of the caret line and the rail.
let caretGap: CGFloat = 16
/// Top of the lamp's stem, relative to the rail: where the beam starts.
let apexLift: CGFloat = 14

extension Color {
    static let paper = Color(red: 0.90, green: 0.91, blue: 0.93)
    static let lamp = Color(red: 0.69, green: 0.78, blue: 0.96)
    static let neonRed = Color(red: 1, green: 0.27, blue: 0.33)
    static let lampHi = Color(red: 0.80, green: 0.86, blue: 0.99)
    static let glow = Color(red: 0.60, green: 0.73, blue: 1.0)
    static let panel = Color(red: 0.035, green: 0.039, blue: 0.047)
    static let hairline = Color.white.opacity(0.075)
    static let dim = Color.white.opacity(0.34)
    static let ember = Color(red: 0.93, green: 0.58, blue: 0.50)
}

extension Font {
    static func type(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "Courier-Bold" : "Courier", size: size) }
}

/// A fan of light opening upward from its bottom-centre apex.
struct BeamShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX - 2, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.22))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.22), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.18))
        p.addLine(to: CGPoint(x: r.midX + 2, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Beam: View {
    var color: Color
    var intensity: Double
    var size = CGSize(width: 330, height: 240)
    var blur: CGFloat = 14

    var body: some View {
        // The blur is baked once into a bitmap: moving a picture costs nothing, re-blurring every frame does.
        Baked.image("beam\(color)\(intensity)\(size)\(blur)", pad: blur * 3) {
            BeamShape()
                .fill(RadialGradient(stops: [
                    .init(color: color.opacity(intensity), location: 0),
                    .init(color: color.opacity(intensity * 0.85), location: 0.28),
                    .init(color: color.opacity(intensity * 0.3), location: 0.68),
                    .init(color: color.opacity(0), location: 1),
                ], center: .bottom, startRadius: 0, endRadius: size.height))
                .frame(width: size.width, height: size.height)
                .blur(radius: blur)
        }
    }
}

/// Soft shapes rendered once and reused as images.
enum Baked {
    private static var cache: [String: (Image, CGSize)] = [:]
    /// The view, padded so its blur isn't clipped, as an image drawn at the padded size (centre unchanged).
    static func image(_ key: String, pad: CGFloat, scale: CGFloat? = nil, _ content: () -> some View) -> some View {
        let (img, size) = cache[key] ?? {
            let r = ImageRenderer(content: content().padding(pad))
            r.scale = scale ?? NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
            let ns = r.nsImage ?? NSImage()
            let v = (Image(nsImage: ns), ns.size)
            cache[key] = v
            return v
        }()
        return img.resizable().frame(width: size.width, height: size.height)
    }
}

/// The lamp: a pale pill riding the rail, a small stem on top.
struct LampHead: View {
    var body: some View {
        VStack(spacing: 0) {
            Capsule().frame(width: 7, height: 1.6)
            Rectangle().frame(width: 1.6, height: 7)
            Capsule()
                .fill(LinearGradient(colors: [.lampHi, .lamp], startPoint: .top, endPoint: .bottom))
                .frame(width: 30, height: 11)
                .overlay(Circle().fill(Color(red: 0.22, green: 0.28, blue: 0.42)).frame(width: 2.6, height: 2.6))
                .shadow(color: .glow.opacity(0.6), radius: 9)
        }
        .foregroundStyle(Color.lamp)
    }
    /// The pill's centre sits on the rail; this is the VStack's centre offset from it.
    static let railOffset: CGFloat = 4.3
}

struct Rail: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: .white.opacity(0), location: 0),
            .init(color: .white.opacity(0.2), location: 0.1),
            .init(color: .white.opacity(0.2), location: 0.9),
            .init(color: .white.opacity(0), location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }
}

/// ⌘L cycles: the lamp, a bigger lamp (same night, more lines visible above), full daylight.
enum LightLevel: Int {
    case lampe, grande, jour
    var next: LightLevel { LightLevel(rawValue: (rawValue + 1) % 3) ?? .lampe }
    var label: String? {
        switch self {
        case .lampe: nil
        case .grande: "grande lampe"
        case .jour: "plein jour"
        }
    }
    /// How much the beam grows from its apex.
    var reach: CGFloat { self == .grande ? 2.7 : 1 }
    /// The night outside the beam. Compositing is linear: 0.965 reads like the reference's near-black;
    /// the bigger lamp lets the rest of the page show faintly.
    var darkness: Double {
        switch self {
        case .lampe: 0.965
        case .grande: 0.9
        case .jour: 0
        }
    }
}

/// A highlighted band on screen, in overlay coordinates, with its neon.
struct Glow: Equatable {
    var rect: CGRect
    var color: Color
}

/// Darkness everywhere except the beam and the highlighted passages, plus the beam's blue haze.
struct LightOverlay: View {
    let light: Light
    let level: LightLevel
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geo in
            let rail = railY(geo.size.height)
            let beam = CGSize(width: 330, height: 240)
            let beamCenter = CGPoint(x: light.x, y: rail - apexLift - beam.height / 2 + 4)
            // Glued to the caret while typing; a shared glide on new lines and jumps.
            let carriage: Animation? = light.glide && !reduceMotion ? Carriage.animation : nil
            let day = level == .jour

            ZStack(alignment: .topLeading) {
                // The night is one picture with the beam already cut out, slid under the caret.
                // No full-window mask to recomposite each frame: that ran the lamp at ~24 fps.
                let night = Night(level: level, beam: beam, spillDY: rail - caretGap - 12 - beamCenter.y)
                    .position(beamCenter)
                    .animation(carriage, value: light.x)
                // A mask makes the window server re-render the whole night every scrolled frame:
                // only pay for it while neon passages are on screen.
                if light.highlights.isEmpty {
                    night
                } else {
                    night.mask {
                        ZStack(alignment: .topLeading) {
                            Rectangle()
                            ForEach(Array(light.highlights.enumerated()), id: \.offset) { _, g in
                                RoundedRectangle(cornerRadius: 6)
                                    .frame(width: g.rect.width + 6, height: g.rect.height + 6)
                                    .position(x: g.rect.midX, y: g.rect.midY)
                                    .blur(radius: 6)
                                    .opacity(0.82)
                                    .blendMode(.destinationOut)
                            }
                        }
                        .compositingGroup()
                    }
                }

                Beam(color: .glow, intensity: 0.27, size: beam, blur: 22)
                    .scaleEffect(level.reach, anchor: .bottom)
                    .position(beamCenter)
                    .animation(carriage, value: light.x)
                    .blendMode(.normal)
                    .opacity(day ? 0 : 1)

                // Neon: a tight tube of colour on the glyphs, and a wider halo around it.
                ForEach(Array(light.highlights.enumerated()), id: \.offset) { _, g in
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(g.color.opacity(0.13))
                            .frame(width: g.rect.width + 26, height: g.rect.height + 18)
                            .blur(radius: 14)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(g.color.opacity(0.17))
                            .frame(width: g.rect.width + 8, height: g.rect.height + 4)
                            .blur(radius: 6)
                    }
                    .position(x: g.rect.midX, y: g.rect.midY)
                    .blendMode(.plusLighter)
                }

                // Spelling: a thin red tube around the word and a soft glow, not a fill: the word stays readable.
                ForEach(Array(light.faults.enumerated()), id: \.offset) { _, r in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.neonRed.opacity(0.9), lineWidth: 1)
                        .frame(width: r.width, height: r.height)
                        .shadow(color: Color.neonRed.opacity(0.9), radius: 3)
                        .shadow(color: Color.neonRed.opacity(0.45), radius: 9)
                        .position(x: r.midX, y: r.midY)
                        .blendMode(.plusLighter)
                }

                Rail()
                    .frame(width: geo.size.width, height: 1)
                    .position(x: geo.size.width / 2, y: rail)
                    .opacity(day ? 0 : 1)

                LampHead()
                    .position(x: light.x, y: rail - LampHead.railOffset)
                    .animation(carriage, value: light.x)
                    .offset(y: day ? 12 : 0)
                    .opacity(day ? 0 : 1)
            }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 1), value: level)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The app icon, drawn with the same lamp, beam and rail as the app. `Lueur --icon out.png`.
struct IconArt: View {
    var body: some View {
        let lines: [(CGFloat, CGFloat)] = [(0.0, 0.92), (0.0, 0.78), (0.0, 0.86), (0.0, 0.44)]
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.075), Color(white: 0.012)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.09), lineWidth: 2))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 14)

            ZStack(alignment: .topLeading) {
                // Typed lines: short bars, the last one stopping at the lamp.
                ForEach(lines.indices, id: \.self) { i in
                    Capsule()
                        .fill(Color.paper)
                        .frame(width: 560 * lines[i].1, height: 22)
                        .position(x: 112 + 560 * lines[i].1 / 2, y: 286 + CGFloat(i) * 70)
                }
                Color.black.opacity(0.9)
                    .mask {
                        ZStack {
                            Rectangle()
                            Beam(color: .white, intensity: 1, size: CGSize(width: 600, height: 460), blur: 30)
                                .position(x: 358, y: 556 - 230)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                Beam(color: .glow, intensity: 0.5, size: CGSize(width: 600, height: 460), blur: 40)
                    .position(x: 358, y: 556 - 230)
                    .blendMode(.plusLighter)
                Rail().frame(width: 784, height: 4).position(x: 392, y: 590)
                LampHead().scaleEffect(4.2).position(x: 358, y: 590 - LampHead.railOffset * 4.2)
            }
            .frame(width: 784, height: 784)
            .clipShape(RoundedRectangle(cornerRadius: 165, style: .continuous))
        }
        .frame(width: 1024, height: 1024)
    }

    static func render(to path: String) {
        let renderer = ImageRenderer(content: IconArt())
        renderer.scale = 1
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("icon render failed"); return
        }
        try? png.write(to: URL(fileURLWithPath: path))
        print("icon -> \(path)")
    }
}

/// Darkness with the beam and its sideways spill cut out, baked once per lamp level.
/// Big enough to cover any window wherever the lamp is; rendered at half resolution, which the soft edges hide.
struct Night: View {
    static let size = CGSize(width: 4400, height: 2600)
    let level: LightLevel
    let beam: CGSize
    let spillDY: CGFloat

    var body: some View {
        Baked.image("night\(level)\(spillDY.rounded())", pad: 0, scale: 0.5) {
            ZStack {
                Rectangle().fill(.black)
                Beam(color: .white, intensity: 1, size: beam)
                    .scaleEffect(level.reach, anchor: .bottom)
                    .blendMode(.destinationOut)
                Ellipse().frame(width: 170, height: 34).blur(radius: 12)
                    .scaleEffect(x: level.reach, y: 1)
                    .offset(y: spillDY)
                    .opacity(0.9)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .frame(width: Self.size.width, height: Self.size.height)
        }
        .opacity(level.darkness)
    }
}
