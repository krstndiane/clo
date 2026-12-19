import SwiftData
import SwiftUI

@main
struct CLOApp: App {
    init() { Theme.setup() }
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [Item.self, Look.self, Plan.self])
    }
}

@Observable
final class AppModel {
    enum Screen: Hashable { case today, closet, add, community, you }
    var screen = Screen.today
    /// Set when another screen sends the person to Add for a missing piece.
    var addCategory: Category?

    func add(_ category: Category? = nil) {
        addCategory = category
        screen = .add
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("sampleArt") private var sampleArt = 1
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var app = AppModel()
    @State private var weather = WeatherStore()
    @State private var cloud = Cloud()
    @State private var store = Store()

    var body: some View {
        Group {
            if onboarded { MainTabs() } else { WelcomeView() }
        }
        .environment(app)
        .environment(weather)
        .environment(cloud)
        .environment(store)
        .font(.dm(16))
        .foregroundStyle(Color.ink)
        .tint(.walnut)
        .task { await cloud.listen() }
        .onChange(of: phase) {
            if phase == .background, cloud.isSignedIn { Task { try? await cloud.backup(context) } }
        }
        .task { await store.listen() }
        .task { await store.refresh() }
        .task {
            // 3: white sticker outlines and gaps removed from sample art.
            if sampleArt < 3 {
                Sample.refreshImages(in: context)
                sampleArt = 3
            }
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.screen) {
            Tab("Today", image: "icon-today", value: .today) { TodayView() }
            Tab("Closet", image: "icon-closet", value: .closet) { ClosetView() }
            Tab("Add", image: "icon-add", value: .add) { AddView() }
            Tab("Community", image: "icon-community", value: .community) { CommunityView() }
            Tab("You", image: "icon-profile", value: .you) { YouView() }
        }
    }
}
