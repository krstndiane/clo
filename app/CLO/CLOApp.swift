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
    /// The day on the Today rack. Later days are for planning.
    var rackDay = Date.now.startOfDay

    func showToday() {
        rackDay = Date.now.startOfDay
        screen = .today
    }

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
    @State private var typing = false
    var body: some View {
        @Bindable var app = app
        // The bar overlays instead of stacking so the keyboard can cover it.
        ZStack(alignment: .bottom) {
            TabView(selection: $app.screen) {
                Tab(value: .today) { TodayView().toolbarVisibility(.hidden, for: .tabBar) }
                Tab(value: .closet) { ClosetView().toolbarVisibility(.hidden, for: .tabBar) }
                Tab(value: .add) { AddView().toolbarVisibility(.hidden, for: .tabBar) }
                Tab(value: .community) { CommunityView().toolbarVisibility(.hidden, for: .tabBar) }
                Tab(value: .you) { YouView().toolbarVisibility(.hidden, for: .tabBar) }
            }
            .padding(.bottom, typing ? 0 : 66)
            TagBar(entries: [
                .init(id: .today, title: "Today", icon: "icon-today"),
                .init(id: .closet, title: "Closet", icon: "icon-closet"),
                .init(id: .add, title: "Add", icon: "icon-add"),
                .init(id: .community, title: "Community", icon: "icon-community"),
                .init(id: .you, title: "You", icon: "icon-profile"),
            ], selection: $app.screen)
            .ignoresSafeArea(.keyboard)
        }
        .background(Color.cream.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
}
