import SwiftData
import SwiftUI

/// Welcome, then three short steps: pieces like yours, campus week, weather.
struct WelcomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Cloud.self) private var cloud
    @Environment(WeatherStore.self) private var weather
    @AppStorage("onboarded") private var onboarded = false
    @State private var step = 0
    @State private var picked: Set<String> = []
    @State private var signingIn = false
    /// So Back then Next doesn't add the starter pieces twice.
    @State private var seeded: [Item] = []

    var body: some View {
        Group {
            switch step {
            case 0: welcome
            case 1: pickPieces
            case 2: campusWeek
            default: weatherPrimer
            }
        }
        .animation(.smooth, value: step)
        .sheet(isPresented: $signingIn) {
            SignInView { restored in
                if restored > 0 { finish() }
            }
        }
    }

    // MARK: Welcome

    private var welcome: some View {
        GeometryReader { geometry in
            ScrollView {
                let width = min(geometry.size.width - 36, 420)
                let heroHeight = min(width * 1.25, geometry.size.height * 0.58)

                VStack(spacing: 0) {
                    Text("CLO")
                        .font(.dm(27, .light))
                        .tracking(10)
                        .padding(.leading, 10)
                        .foregroundStyle(Color.walnut)
                        .padding(.vertical, 14)

                    Color.walnut
                        .frame(height: heroHeight)
                        .overlay(alignment: .top) {
                            Image("welcome-wardrobe")
                                .resizable()
                                .scaledToFill()
                        }
                        .clipShape(.rect(cornerRadius: 22))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Open your closet.\nKnow what to wear.")
                            .font(.dm(34, .semibold, relativeTo: .largeTitle))
                            .foregroundStyle(Color.walnut)
                            .accessibilityAddTraits(.isHeader)
                        Text("Outfit ideas from clothes you own.")
                            .font(.dm(16))
                            .foregroundStyle(Color.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                    .padding(.top, 18)

                    Spacer(minLength: 18)

                    VStack(spacing: 6) {
                        Button("Get started") { step = 1 }
                            .buttonStyle(.filled)
                        if cloud.isConfigured {
                            Button("I have an account") { signingIn = true }
                                .font(.dm(15, .medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .padding(.bottom, 10)
                }
                .frame(width: width)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.cream.ignoresSafeArea())
    }

    // MARK: Step 1

    private var pickPieces: some View {
        let missing = Category.allCases.filter { c in !Sample.pieces.contains { $0.category == c && picked.contains($0.asset) } }
        return StepFrame(
            step: 1,
            title: "Pick pieces like yours",
            subtitle: "Pick a top, a bottom, and shoes for your first outfit. Add your own photos anytime.",
            back: { step = 0 }
        ) {
            Cabinet(radius: 22) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                    ForEach(Sample.pieces, id: \.asset) { piece in
                        let selected = picked.contains(piece.asset)
                        Button {
                            if selected { picked.remove(piece.asset) } else { picked.insert(piece.asset) }
                        } label: {
                            Image(piece.asset)
                                .resizable()
                                .scaledToFit()
                                .shadow(color: .black.opacity(0.35), radius: 5, y: 5)
                                .padding(10)
                                .frame(height: 106)
                                .frame(maxWidth: .infinity)
                                .background(selected ? Color.warmLight.opacity(0.18) : .clear, in: .rect(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(selected ? Color.warmLight : .clear, lineWidth: 2)
                                }
                                .overlay(alignment: .topTrailing) {
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.walnut, Color.cream)
                                            .font(.system(size: 20))
                                            .padding(6)
                                    }
                                }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(piece.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(14)
                .padding(.top, 10)
            }
            Text(missing.isEmpty ? "\(picked.count) pieces picked" : "Still need: " + missing.map { $0.singular.lowercased() }.joined(separator: ", "))
                .font(.dm(14, .medium))
                .foregroundStyle(Color.walnut)
        } actions: {
            Button("Next") {
                seeded.forEach(context.delete)
                seeded = Sample.pieces.filter { picked.contains($0.asset) }.compactMap { piece in
                    guard let data = UIImage(named: piece.asset)?.pngData() else { return nil }
                    let item = Item(name: piece.name, category: piece.category, color: piece.color, warmth: piece.warmth, imageData: data)
                    context.insert(item)
                    return item
                }
                step = 2
            }
            .buttonStyle(.filled)
            .disabled(!missing.isEmpty)
            .opacity(missing.isEmpty ? 1 : 0.5)

            Button("Skip, I'll add my own") {
                seeded.forEach(context.delete)
                seeded = []
                picked = []
                app.screen = .add
                step = 2
            }
            .buttonStyle(.plain)
            .font(.dm(15, .medium))
            .foregroundStyle(Color.walnut)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
    }

    private var campusWeek: some View {
        StepFrame(
            step: 2,
            title: "Your campus week",
            subtitle: "Set your dress code for each day. You can change it later in You.",
            back: { step = 1 }
        ) {
            DressCodeEditor()
                .padding(14)
                .background(Color.beige.opacity(0.42), in: .rect(cornerRadius: 22))
        } actions: {
            Button("Next") { step = 3 }
                .buttonStyle(.filled)
        }
    }

    private var weatherPrimer: some View {
        StepFrame(
            step: 3,
            title: "Dress for the weather",
            subtitle: "CLO uses your approximate location to suggest outfits that fit the forecast.",
            back: { step = 2 }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                Color.walnut
                    .aspectRatio(1.16, contentMode: .fit)
                    .overlay {
                        Image("onboarding-rain")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .accessibilityHidden(true)

                Label("Rain later? Try closed shoes.", image: "icon-rain")
                    .font(.dm(17, .medium))
                    .foregroundStyle(Color.walnut)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(Color.beige.opacity(0.42))
            .clipShape(.rect(cornerRadius: 22))
        } actions: {
            Button {
                Task { await weather.refresh(askForLocation: true); finish() }
            } label: {
                Label("Use my location", image: "icon-location")
            }
            .buttonStyle(.filled)

            Button("Use Manila") { finish() }
                .buttonStyle(.outline)
        }
    }

    private func finish() {
        if app.screen != .add { app.screen = .today }
        withAnimation(.smooth) { onboarded = true }
    }
}

private struct StepFrame<Content: View, Actions: View>: View {
    let step: Int
    let title: String
    let subtitle: String
    let back: () -> Void
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Color.beige.opacity(0.55), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                Text("\(step) of 3")
                    .font(.dm(13, .medium))
            }
            .overlay {
                Text("CLO")
                    .font(.dm(23, .light))
                    .tracking(9)
                    .padding(.leading, 9)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .foregroundStyle(Color.walnut)
            ProgressView(value: Double(step), total: 3)
                .tint(.walnut)
                .accessibilityHidden(true)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title)
                            .font(.dm(34, .semibold, relativeTo: .largeTitle))
                            .foregroundStyle(Color.walnut)
                            .accessibilityAddTraits(.isHeader)
                        Text(subtitle)
                            .font(.dm(16))
                            .foregroundStyle(Color.ink)
                    }
                    .padding(.horizontal, 6)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: 8) {
                actions
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: 420)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.cream.ignoresSafeArea())
        .transition(.push(from: .trailing))
    }
}

/// Seven rows, Mon first, plus two quick presets.
struct DressCodeEditor: View {
    @AppStorage(DressCode.key) private var raw = DressCode.standard
    private let order = [1, 2, 3, 4, 5, 6, 0]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Chip(title: "Mon–Fri campus rules", selected: false) {
                    for i in 1...5 { raw = DressCode.set(.campus, weekday: i, in: raw) }
                }
                Chip(title: "All free dress", selected: false) { raw = DressCode.standard }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
            ForEach(order, id: \.self) { i in
                let name = Calendar.current.weekdaySymbols[i]
                let code = DressCode(rawValue: String(Array(raw.count == 7 ? raw : DressCode.standard)[i])) ?? .free
                HStack {
                    Text(name).font(.dm(16))
                    Spacer()
                    Menu {
                        Picker(name, selection: Binding { code } set: { raw = DressCode.set($0, weekday: i, in: raw) }) {
                            ForEach(DressCode.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(code.title)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11))
                        }
                        .font(.dm(15, .medium))
                        .foregroundStyle(code == .free ? Color.oak : Color.walnut)
                    }
                }
                .frame(minHeight: 50)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.tan.opacity(0.5)).frame(height: 1) }
            }
            Text(DressCode.campus.title + ": " + DressCode.campus.detail)
                .font(.dm(13)).foregroundStyle(Color.oak)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
        }
    }
}
