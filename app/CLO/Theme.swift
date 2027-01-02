import SwiftUI

enum Theme {
    static func setup() {
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundColor = UIColor(Color.cream)
        nav.titleTextAttributes = [.font: UIFont(name: "DMSans-SemiBold", size: 17) ?? .systemFont(ofSize: 17), .foregroundColor: UIColor(Color.walnut)]
        nav.largeTitleTextAttributes = [.font: UIFont(name: "DMSans-Bold", size: 32) ?? .systemFont(ofSize: 32), .foregroundColor: UIColor(Color.walnut)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        let segments = UISegmentedControl.appearance()
        segments.backgroundColor = UIColor(Color.beige)
        segments.selectedSegmentTintColor = UIColor(Color.cream)
        segments.setTitleTextAttributes([.font: UIFont(name: "DMSans-SemiBold", size: 14) ?? .systemFont(ofSize: 14), .foregroundColor: UIColor(Color.walnut)], for: .normal)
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
                let amp = rng.next(in: 0.3...2), freq = rng.next(in: 0.004...0.015), phase = rng.next(in: 0...6.28)
                var p = Path()
                p.move(to: CGPoint(x: x0, y: 0))
                for y in stride(from: 0, through: size.height + 8, by: 8) {
                    p.addLine(to: CGPoint(x: x0 + amp * sin(y * freq + phase), y: y))
                }
                let tone = rng.next(in: 0...1) > 0.5 ? Color.black : WoodTone.grainLight
                ctx.stroke(p, with: .color(tone.opacity(rng.next(in: 0.02...0.08))), lineWidth: rng.next(in: 0.5...2.2))
            }
        }
        .drawingGroup()
    }
}

struct LightStrip: View {
    var inset: CGFloat = 18
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color.warmLight.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom)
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
    /// Off when the content draws its own light strips.
    var lit = true
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Wood().overlay(alignment: .top) { if lit { LightStrip() } }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(LinearGradient(colors: WoodTone.frame, startPoint: .top, endPoint: .bottom), lineWidth: radius < Radius.cabinet ? 3 : 5)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .shadow(color: Color.walnut.opacity(0.22), radius: 10, y: 6)
    }
}

struct Rail: View {
    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: WoodTone.rail, startPoint: .top, endPoint: .bottom))
            .frame(height: Height.rail)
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

/// Where a hanger and its garment go, in points. The top of the view is the top of the rail.
nonisolated struct HangerFit: Equatable {
    enum Style { case behind, inside, clips }
    /// The whole fitted picture, clear margins too.
    let garment: CGRect
    /// Where the hook meets the wood.
    let hook: CGPoint
    /// The ends of the arms, or where the clips hold on.
    let left: CGPoint, right: CGPoint
    let style: Style
    /// The open neck, where the hanger shows in front of the garment. Only with `inside`.
    let neck: [CGPoint]
    let rail: CGFloat

    /// The garment stays put when `geometry` arrives: only the hanger depends on it.
    init(_ image: CGSize, in size: CGSize, category: Category, geometry g: HangGeometry?, rail: CGFloat) {
        let drop = max(rail * 2, size.width * 0.11), loop = rail * 1.75
        let scale = max(0, min(size.width / image.width, (size.height - drop) / image.height))
        let box = CGRect(x: (size.width - image.width * scale) / 2, y: drop, width: image.width * scale, height: image.height * scale)
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: box.minX + p.x * box.width, y: box.minY + p.y * box.height) }
        (garment, self.rail) = (box, rail)

        let edge = category == .bottom ? g?.waist : g?.shoulders, top = at(g?.top ?? CGPoint(x: 0.5, y: 0))
        let sure = edge.flatMap { $0.isSure ? (at($0.left), at($0.right)) : nil }
        // Half the picture's width lands close to most waists and inside most shoulders.
        let (l, r) = sure ?? (CGPoint(x: top.x - box.width / 4, y: top.y), CGPoint(x: top.x + box.width / 4, y: top.y))
        let span = r.x - l.x
        if category == .bottom {
            left = CGPoint(x: l.x + span * 0.12, y: l.y)
            right = CGPoint(x: r.x - span * 0.12, y: r.y)
            hook = CGPoint(x: (l.x + r.x) / 2, y: max(loop, min(l.y, r.y) - span * 0.05))
            (style, neck) = (.clips, [])
            return
        }
        // A guess starts at the top edge, so its arms go further down to stay behind the fabric.
        let rise = span * 0.24, down = sure == nil ? rise + rail / 2 : span * 0.06
        left = CGPoint(x: l.x + span * 0.05, y: l.y + down)
        right = CGPoint(x: r.x - span * 0.05, y: r.y + down)
        let natural = (left.y + right.y) / 2 - rise
        if sure != nil, let n = g?.neck, n.isSure {
            hook = CGPoint(x: (l.x + r.x) / 2, y: max(loop, natural))
            (style, neck) = (.inside, [at(n.left), at(n.right), at(n.bottom)])
        } else {
            hook = CGPoint(x: top.x, y: max(top.y + rail / 2, natural))
            (style, neck) = (.behind, [])
        }
    }
}

/// Wooden shoulders, or a bar with two clips, on a hook that sits over the rail. Dark, so the hook shows on brass.
struct Hanger: View {
    let fit: HangerFit
    private var line: CGFloat { fit.rail * 0.36 }

    var body: some View {
        ZStack {
            hook.stroke(WoodTone.hanger[0], style: StrokeStyle(lineWidth: line, lineCap: .round))
            if fit.style == .clips {
                bar.stroke(wood, style: StrokeStyle(lineWidth: line * 1.4, lineCap: .round))
                clips.fill(LinearGradient(colors: WoodTone.rail, startPoint: .top, endPoint: .bottom))
                clips.stroke(WoodTone.hanger[1], lineWidth: line * 0.25)
            } else {
                arms.fill(wood)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 2, y: 2)
    }

    private var wood: LinearGradient { LinearGradient(colors: WoodTone.hanger, startPoint: .top, endPoint: .bottom) }

    private var hook: Path {
        let x = fit.hook.x, r = fit.rail * 0.6, y = r + line / 2
        return Path { p in
            p.move(to: fit.hook)
            p.addLine(to: CGPoint(x: x, y: y + r * 1.5))
            p.addCurve(to: CGPoint(x: x + r, y: y), control1: CGPoint(x: x, y: y + r * 0.8), control2: CGPoint(x: x + r, y: y + r * 0.8))
            p.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: .zero, endAngle: .degrees(170), clockwise: true)
        }
    }

    private var arms: Path {
        let (top, l, r) = (fit.hook, fit.left, fit.right), span = r.x - l.x, thick = span * 0.06
        return Path { p in
            p.move(to: top)
            for (tip, side) in [(l, -1.0), (r, 1.0)] {
                let rise = tip.y - top.y
                p.move(to: top)
                p.addCurve(to: tip, control1: CGPoint(x: top.x + side * span * 0.1, y: top.y + rise * 0.1), control2: CGPoint(x: tip.x - side * span * 0.12, y: tip.y - rise * 0.5))
                p.addQuadCurve(to: CGPoint(x: tip.x - side * thick, y: tip.y + thick), control: CGPoint(x: tip.x, y: tip.y + thick))
                p.addCurve(to: CGPoint(x: top.x, y: top.y + thick * 1.8), control1: CGPoint(x: tip.x - side * span * 0.16, y: tip.y - rise * 0.3 + thick), control2: CGPoint(x: top.x + side * span * 0.1, y: top.y + thick * 1.8))
                p.closeSubpath()
            }
        }
    }

    private var bar: Path {
        Path { p in
            p.move(to: CGPoint(x: fit.left.x, y: fit.hook.y))
            p.addLine(to: CGPoint(x: fit.right.x, y: fit.hook.y))
        }
    }

    private var clips: Path {
        let wide = max(fit.rail * 0.6, (fit.right.x - fit.left.x) * 0.1)
        return Path { p in
            for c in [fit.left, fit.right] {
                let top = fit.hook.y - line / 2
                p.addRoundedRect(in: CGRect(x: c.x - wide / 2, y: top, width: wide, height: c.y + wide * 0.9 - top), cornerSize: CGSize(width: wide / 4, height: wide / 4))
            }
        }
    }
}

/// A garment with its hanger inside it. Put the top of this view on the top of a rail.
/// Back to front: garment, hanger, then the garment again without its open neck.
struct Hung: View {
    let image: UIImage
    let category: Category
    /// Nil hangs it on a default hanger.
    var geometry: HangGeometry?
    var rail = Height.rail
    var shadow: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            let fit = HangerFit(image.size, in: g.size, category: category, geometry: geometry, rail: rail)
            ZStack(alignment: .topLeading) {
                if fit.style == .behind { hanger(fit) }
                picture(fit).shadow(color: .black.opacity(0.35), radius: shadow, y: shadow)
                if fit.style != .behind { hanger(fit) }
                if fit.style == .inside { picture(fit).clipShape(Without(points: fit.neck, garment: fit.garment), style: FillStyle(eoFill: true)) }
            }
        }
    }

    private func hanger(_ fit: HangerFit) -> some View {
        Hanger(fit: fit).id(geometry == nil).transition(.opacity)
    }

    private func picture(_ fit: HangerFit) -> some View {
        Image(uiImage: image).resizable()
            .frame(width: fit.garment.width, height: fit.garment.height)
            .offset(x: fit.garment.minX, y: fit.garment.minY)
    }

    nonisolated private struct Without: SwiftUI.Shape {
        let points: [CGPoint], garment: CGRect
        func path(in _: CGRect) -> Path {
            Path { p in
                p.addRect(garment)
                p.addLines(points)
                p.closeSubpath()
            }
        }
    }
}

/// A piece from the closet, hung. It hangs on a default hanger until it has been measured.
struct HungItem: View {
    let item: Item
    /// Kept here too: the cache can let go of it.
    @State private var geometry: HangGeometry?

    var body: some View {
        if let ui = ItemImages.image(for: item) {
            Hung(image: ui, category: item.category, geometry: HangGeometries.ready(for: item.id, data: item.imageData) ?? geometry)
                .task(id: item.imageData.count) {
                    let found = await HangGeometries.measure(item.id, data: item.imageData)
                    withAnimation(.easeOut(duration: 0.2)) { geometry = found }
                }
        }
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
            .modifier(DimWhenDisabled())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct OutlineButton: ButtonStyle {
    var onWood = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.cloButton)
            .frame(maxWidth: .infinity, minHeight: Height.button)
            .foregroundStyle(Color.walnut)
            .background(onWood ? Color.clear : Color.cream, in: RoundedRectangle(cornerRadius: Radius.button))
            .overlay(RoundedRectangle(cornerRadius: Radius.button).strokeBorder(onWood ? Color.walnut.opacity(0.6) : Color.tan, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .modifier(DimWhenDisabled())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct DimWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.45) }
}

extension ButtonStyle where Self == FilledButton {
    static var filled: FilledButton { FilledButton() }
    static var filledLight: FilledButton { FilledButton(light: true) }
}
extension ButtonStyle where Self == OutlineButton {
    static var outline: OutlineButton { OutlineButton() }
    static var outlineOnWood: OutlineButton { OutlineButton(onWood: true) }
}

/// Small header action: Sign in, Done, Post a look.
struct PillButton: ButtonStyle {
    var dark = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.dm(14, .semibold))
            .lineLimit(1)
            .padding(.horizontal, 15)
            .frame(minHeight: Height.tap)
            .foregroundStyle(dark ? Color.cream : Color.walnut)
            .background(dark ? Color.walnut : Color.beige, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

extension ButtonStyle where Self == PillButton {
    static var pill: PillButton { PillButton() }
    static var pillDark: PillButton { PillButton(dark: true) }
}

/// An icon close to its word, for small pills.
struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.icon; configuration.title }
    }
}
extension LabelStyle where Self == TightLabel { static var tight: TightLabel { TightLabel() } }

/// Dashed "add" slot. Fills the space it is given.
struct AddSlot: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text(title).multilineTextAlignment(.center)
                }
                Label(title, systemImage: "plus")
            }
            .font(.dm(14, .semibold))
            .foregroundStyle(Color.ink)
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Radius.button).strokeBorder(Color.walnut.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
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
        Button(action: action) { Self.face(image) }.accessibilityLabel(label)
    }

    /// Alone, for a link that looks the same.
    static func face(_ image: Image) -> some View {
        image
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.walnut)
            .frame(width: Height.tap, height: Height.tap)
            .background(Color.beige.opacity(0.6), in: Circle())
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

// MARK: - Tag bar

/// A spring moves the hook along the rail; the tag is a damped pendulum dragged by it.
nonisolated struct TagSwing: Equatable {
    static let tab = 77.0
    var x: Double
    var angle = 0.0
    private var v = 0.0, spin = 0.0

    init(tab index: Int) { x = Double(index) * Self.tab }

    mutating func step(toward index: Int, dt: Double) {
        let goal = Double(index) * Self.tab
        for _ in 0..<8 {
            let h = dt / 8
            let push = 230 * (goal - x) - 27 * v
            v += push * h
            x += v * h
            spin += (-150 * sin(angle) - 6.5 * spin + push * 0.0105 * cos(angle)) * h
            angle = min(0.5, max(-0.5, angle + spin * h))
        }
        if abs(goal - x) < 0.1, abs(v) < 1, abs(angle) < 0.002, abs(spin) < 0.01 { self = TagSwing(tab: index) }
    }
}

/// Bottom navigation: the open tab hangs from a brass rail like a clothes tag. The + between the tabs is a button, so the tag never stops on it.
struct TagBar<ID: Hashable>: View {
    struct Entry: Identifiable {
        let id: ID
        let title: String
        let icon: String
    }

    let entries: [Entry]
    @Binding var selection: ID
    let onAdd: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swing: TagSwing
    @State private var moving = false

    init(entries: [Entry], selection: Binding<ID>, onAdd: @escaping () -> Void) {
        self.entries = entries
        self.onAdd = onAdd
        _selection = selection
        _swing = State(initialValue: TagSwing(tab: Self.place(of: selection.wrappedValue, in: entries)))
    }

    /// Tabs after the + stand one place further.
    private static func place(_ i: Int, of count: Int) -> Int { i < count / 2 ? i : i + 1 }
    private static func place(of id: ID, in entries: [Entry]) -> Int { place(entries.firstIndex { $0.id == id } ?? 0, of: entries.count) }
    private var goal: Int { Self.place(of: selection, in: entries) }
    /// 1 when the tag covers this tab, 0 when it is clear of it.
    private func cover(_ i: Int) -> Double { max(0, 1 - abs(swing.x - Double(Self.place(i, of: entries.count)) * TagSwing.tab) / (TagSwing.tab / 2)) }

    var body: some View {
        TimelineView(.animation(paused: !moving)) { timeline in
            GeometryReader { g in
                let width = g.size.width / CGFloat(entries.count + 1)
                HStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                        if i == entries.count / 2 { add.frame(width: width, height: g.size.height) }
                        Button { selection = entry.id } label: {
                            face(entry).foregroundStyle(Color.oak).opacity(1 - cover(i))
                                .padding(.top, 12)
                                .frame(width: width, height: g.size.height)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.title)
                        .accessibilityAddTraits(entry.id == selection ? .isSelected : [])
                        .accessibilityShowsLargeContentViewer { Label(entry.title, image: entry.icon) }
                    }
                }
                tag
                    .frame(width: min(74, width), height: g.size.height + 1)
                    .rotationEffect(.radians(swing.angle), anchor: UnitPoint(x: 0.5, y: 0.1))
                    .position(x: width * (swing.x / TagSwing.tab + 0.5), y: g.size.height / 2 - 2.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: timeline.date) { old, now in
                swing.step(toward: goal, dt: min(1 / 30, now.timeIntervalSince(old)))
                if swing == TagSwing(tab: goal) { moving = false }
            }
        }
        .frame(height: 66)
        .padding(.horizontal, 8)
        .background(alignment: .top) {
            Rectangle()
                .fill(LinearGradient(colors: WoodTone.rail, startPoint: .top, endPoint: .bottom))
                .frame(height: 7)
                .shadow(color: .walnut.opacity(0.25), radius: 2, y: 2)
        }
        .background(Color.beige.mix(with: .cream, by: 0.45).ignoresSafeArea(edges: .bottom))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: selection) {
            if reduceMotion { swing = TagSwing(tab: goal) } else { moving = true }
        }
    }

    private var add: some View {
        Button(action: onAdd) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.walnut)
                .frame(width: 48, height: 46)
                .background(Color.tan.opacity(0.5), in: .rect(cornerRadius: Radius.button))
                .padding(.top, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add pieces")
        .accessibilityShowsLargeContentViewer { Label("Add pieces", systemImage: "plus") }
    }

    private var tag: some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .stroke(WoodTone.rail[2], lineWidth: 2.5)
                .frame(width: 11, height: 24)
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.walnut)
                .shadow(color: .walnut.opacity(0.35), radius: 5, y: 4)
                .overlay {
                    ZStack {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                            face(entry).foregroundStyle(Color.cream).opacity(cover(i))
                        }
                    }
                }
                .padding(.top, 17)
        }
    }

    private func face(_ entry: Entry) -> some View {
        VStack(spacing: 2) {
            Image(entry.icon).resizable().frame(width: 25, height: 25)
            Text(entry.title).font(.dm(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 3)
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
            .padding(.bottom, 12)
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
    @Previewable @State var tab = 0
    ScrollView {
        VStack(alignment: .leading, spacing: Space.l) {
            ScreenHeader(title: "Today", subtitle: "Rain later. Closed shoes may help.")
            HStack { ForEach([Color.walnut, .ink, .oak, .tan, .beige, .sage, .warmLight], id: \.self) { Circle().fill($0).frame(width: 32) } }
            Cabinet {
                ZStack(alignment: .top) {
                    Rail()
                    HStack {
                        ForEach(Sample.pieces.filter { ["sample-knit", "sample-dress", "sample-jeans"].contains($0.asset) }, id: \.asset) { p in
                            if let ui = UIImage(named: p.asset) { Hung(image: ui, category: p.category, geometry: ui.cgImage.flatMap(HangGeometry.init)) }
                        }
                    }
                    .padding(.horizontal, Space.m)
                }
                .padding(.top, 30)
                .overlay(alignment: .bottom) { Shelf() }
            }
            .frame(height: 260)
            Button("Wear this") {}.buttonStyle(.filled)
            Button("Shuffle") {}.buttonStyle(.outline)
            HStack { Chip(title: "Tops", selected: picked) { picked.toggle() }; Chip(title: "Shoes", selected: !picked) { picked.toggle() } }
            HStack { RoundIcon(systemName: "shuffle", label: "Shuffle") {}; Button("Done") {}.buttonStyle(.pill); Button("Sign in") {}.buttonStyle(.pillDark) }
            AddSlot(title: "Add shoes") {}.frame(height: 90)
            TagBar(entries: [.init(id: 0, title: "Today", icon: "icon-today"), .init(id: 1, title: "Closet", icon: "icon-closet"), .init(id: 2, title: "You", icon: "icon-profile")], selection: $tab) {}
        }
        .padding(Space.screen)
    }
    .background(Color.cream)
}
