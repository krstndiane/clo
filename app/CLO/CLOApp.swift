import SwiftData
import SwiftUI
import UserNotifications

@main
struct CLOApp: App {
    let container: ModelContainer
    init() {
        Theme.setup()
        do { container = try Self.closet() } catch { fatalError("Couldn't open the closet: \(error)") }
        ReminderTap.shared.start(container.mainContext)
    }
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(container)
    }

    /// The app group is for the widget's snapshot. Without `.none`, SwiftData would move to it and the closet would look empty.
    static func closet(at url: URL? = nil) throws -> ModelContainer {
        let schema = Schema([Item.self, Look.self, Plan.self, Clash.self, Wear.self])
        let config = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, groupContainer: .none, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: config)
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
    /// The day it was when Today last looked, so midnight can tell a chosen past day from an old today.
    var today = Date.now.startOfDay
    /// What the reminder and the widget show for the next seven days.
    var week = MorningStore.load()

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
            if onboarded { MainTabs().modifier(MorningKeeper()) } else { WelcomeView() }
        }
        .overlay {
            if cloud.isRestoring {
                ProgressView("Getting your closet…")
                    .font(.dm(16)).tint(.walnut).foregroundStyle(Color.walnut)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.cream.opacity(0.94).ignoresSafeArea())
            }
        }
        .environment(app)
        .environment(weather)
        .environment(cloud)
        .environment(store)
        .font(.dm(16))
        .foregroundStyle(Color.ink)
        .tint(.walnut)
        .onOpenURL { _ in app.showToday() }
        .onReceive(NotificationCenter.default.publisher(for: ReminderTap.opened)) { _ in app.showToday() }
        .task { await cloud.listen() }
        .onChange(of: phase, initial: true) {
            guard phase != .inactive, cloud.isSignedIn, onboarded else { return }
            // iOS gives a few more seconds after the app closes. Whatever doesn't fit is sent next time.
            var task = UIBackgroundTaskIdentifier.invalid
            task = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(task) }
            Task {
                await cloud.keepUp(context)
                UIApplication.shared.endBackgroundTask(task)
            }
        }
        .task { await store.listen() }
        .task { await store.refresh() }
        .task {
            // 5: CLO's own pieces are marked.
            if sampleArt < 5, (try? Sample.mark(in: context)) != nil { sampleArt = 5 }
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
