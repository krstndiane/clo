import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    static func dm(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: TextStyle = .body) -> Font {
        .custom("DM Sans", size: size, relativeTo: style).weight(weight)
    }
}

enum Theme {
    static func setup() {
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundColor = UIColor(Color.cream)
        nav.titleTextAttributes = [.font: UIFont(name: "DMSans-SemiBold", size: 17) ?? .systemFont(ofSize: 17), .foregroundColor: UIColor(Color.walnut)]
        nav.largeTitleTextAttributes = [.font: UIFont(name: "DMSans-Bold", size: 32) ?? .systemFont(ofSize: 32), .foregroundColor: UIColor(Color.walnut)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }
}

// MARK: - Wardrobe pieces

/// Seeded so the grain is identical on every redraw.
struct Wood: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: WoodTone.grain), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            var rng = SplitMix(seed: 7)
            for i in 0..<Int(size.width / 3) {
                let x0 = CGFloat(i) * 3 + rng.next(in: -1...1)
                let amp = rng.next(in: 0.5...4), freq = rng.next(in: 0.004...0.015), phase = rng.next(in: 0...6.28)
                var p = Path()
                p.move(to: CGPoint(x: x0, y: 0))
                for y in stride(from: 0, through: size.height + 8, by: 8) {
                    p.addLine(to: CGPoint(x: x0 + amp * sin(y * freq + phase), y: y))
                }
                let tone = rng.next(in: 0...1) > 0.5 ? Color.black : WoodTone.grainLight
                ctx.stroke(p, with: .color(tone.opacity(rng.next(in: 0.04...0.14))), lineWidth: rng.next(in: 0.5...2.2))
            }
        }
        .drawingGroup()
    }
}

struct LightStrip: View {
    var inset: CGFloat = 18
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color.warmLight.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150)
            Capsule()
                .fill(WoodTone.lightCore)
                .frame(height: 3)
                .padding(.horizontal, inset)
                .padding(.top, 8)
                .shadow(color: .warmLight, radius: 4)
                .shadow(color: .warmLight.opacity(0.8), radius: 12)
        }
        .allowsHitTesting(false)
    }
}

/// Lit wooden frame. Wood only appears where clothes are shown.
struct Cabinet<Content: View>: View {
    var radius: CGFloat = Radius.cabinet
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Wood())
            .overlay(alignment: .top) { LightStrip() }
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(LinearGradient(colors: WoodTone.frame, startPoint: .top, endPoint: .bottom), lineWidth: 5)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .shadow(color: Color.walnut.opacity(0.3), radius: 14, y: 8)
    }
}

struct Rail: View {
    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: WoodTone.rail, startPoint: .top, endPoint: .bottom))
            .frame(height: 7)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 3)
    }
}

struct Shelf: View {
    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: WoodTone.shelf, startPoint: .top, endPoint: .bottom))
            .frame(height: 12)
            .shadow(color: .black.opacity(0.4), radius: 4, y: 3)
    }
}

nonisolated struct HangerShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let cx = r.midX, s = r.height
        let neck = CGPoint(x: cx, y: r.minY + s * 0.45)
        p.move(to: CGPoint(x: cx - s * 0.16, y: r.minY + s * 0.2))
        p.addQuadCurve(to: CGPoint(x: cx, y: r.minY), control: CGPoint(x: cx - s * 0.16, y: r.minY))
        p.addQuadCurve(to: neck, control: CGPoint(x: cx + s * 0.2, y: r.minY + s * 0.08))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Hanger: View {
    var body: some View {
        HangerShape()
            .stroke(LinearGradient(colors: WoodTone.hanger, startPoint: .top, endPoint: .bottom),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 2)
    }
}

struct Garment: View {
    let item: Item
    var alignment: Alignment = .center
    var body: some View {
        if let ui = ItemImages.image(for: item) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFit()
                .shadow(color: .black.opacity(0.35), radius: 8, y: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        }
    }
}

/// Decoding every frame would stutter the shelves.
enum ItemImages {
    private static let cache = NSCache<NSString, UIImage>()
    static func image(for item: Item) -> UIImage? {
        let key = "\(item.id)-\(item.imageData.count)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let ui = UIImage(data: item.imageData) else { return nil }
        cache.setObject(ui, forKey: key)
        return ui
    }
}

// MARK: - Controls

struct FilledButton: ButtonStyle {
    var light = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.cloButton)
            .frame(maxWidth: .infinity, minHeight: Height.button)
            .foregroundStyle(light ? Color.walnut : Color.cream)
            .background(light ? Color.cream : Color.walnut, in: RoundedRectangle(cornerRadius: Radius.button))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct OutlineButton: ButtonStyle {
    var onWood = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.cloButton)
            .frame(maxWidth: .infinity, minHeight: Height.button)
            .foregroundStyle(onWood ? Color.cream : Color.walnut)
            .background(onWood ? Color.clear : Color.cream, in: RoundedRectangle(cornerRadius: Radius.button))
            .overlay(RoundedRectangle(cornerRadius: Radius.button).strokeBorder(onWood ? Color.cream.opacity(0.6) : Color.tan, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

extension ButtonStyle where Self == FilledButton {
    static var filled: FilledButton { FilledButton() }
    static var filledLight: FilledButton { FilledButton(light: true) }
}
extension ButtonStyle where Self == OutlineButton {
    static var outline: OutlineButton { OutlineButton() }
    static var outlineOnWood: OutlineButton { OutlineButton(onWood: true) }
}

struct RoundIcon: View {
    let image: Image
    let label: String
    let action: () -> Void

    init(image: Image, label: String, action: @escaping () -> Void) {
        self.image = image
        self.label = label
        self.action = action
    }

    init(systemName: String, label: String, action: @escaping () -> Void) {
        self.init(image: Image(systemName: systemName), label: label, action: action)
    }

    var body: some View {
        Button(action: action) {
            image
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.walnut)
                .frame(width: Height.tap, height: Height.tap)
                .background(Color.beige.opacity(0.6), in: Circle())
        }
        .accessibilityLabel(label)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.cloLabel)
                .padding(.horizontal, 14)
                .frame(minHeight: Height.chip)
                .foregroundStyle(selected ? Color.cream : Color.ink)
                .background(selected ? Color.walnut : Color.cream, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? Color.clear : Color.tan, lineWidth: 1))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.cloTitle).foregroundStyle(Color.walnut)
                if let subtitle { Text(subtitle).font(.dm(14)).foregroundStyle(Color.oak) }
            }
            Spacer()
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct Toast: Identifiable {
    let id = UUID()
    let text: String
    var undo: (() -> Void)? = nil
}

struct ToastView: View {
    @Binding var toast: Toast?
    var body: some View {
        if let t = toast {
            HStack {
                Text(t.text).font(.dm(15, .medium))
                Spacer()
                if let undo = t.undo {
                    Button("Undo") { undo(); toast = nil }
                        .font(.dm(15, .bold))
                        .foregroundStyle(Color.warmLight)
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: Height.toast)
            .foregroundStyle(Color.cream)
            .background(Color.walnut, in: RoundedRectangle(cornerRadius: Radius.button))
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: t.id) {
                try? await Task.sleep(for: .seconds(4))
                withAnimation { toast = nil }
            }
        }
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

#Preview("Kit") {
    @Previewable @State var picked = true
    ScrollView {
        VStack(alignment: .leading, spacing: Space.l) {
            ScreenHeader(title: "Today", subtitle: "Rain later. Closed shoes may help.")
            HStack { ForEach([Color.walnut, .ink, .oak, .tan, .beige, .sage, .warmLight], id: \.self) { Circle().fill($0).frame(width: 32) } }
            Cabinet {
                VStack(spacing: 60) { Rail(); Hanger().frame(width: 60, height: 40); Shelf() }.padding(.top, 40)
            }
            .frame(height: 260)
            Button("Wear this") {}.buttonStyle(.filled)
            Button("Shuffle") {}.buttonStyle(.outline)
            HStack { Chip(title: "Tops", selected: picked) { picked.toggle() }; Chip(title: "Shoes", selected: !picked) { picked.toggle() } }
            RoundIcon(systemName: "shuffle", label: "Shuffle") {}
        }
        .padding(Space.screen)
    }
    .background(Color.cream)
}
