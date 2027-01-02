import SwiftData
import SwiftUI
import UserNotifications
import WidgetKit

/// Works out the next seven days for the reminder and the widget. Everything stays on the phone.
enum Morning {
    static let onKey = "morning.on", timeKey = "morning.minutes", askedKey = "morning.asked", promisedKey = "morning.promised"
    /// 6:30 AM, in minutes after midnight.
    static let standardTime = 390

    struct Input {
        var items: [Item]
        var plans: [Plan]
        var codes: String
        var choice: Choice
        var shuffles: Int
        var taste: Taste
        var weather: (Date) -> Weather?
    }

    static func days(_ input: Input, now: Date = .now) -> [(day: MorningDay, pieces: [Item])] {
        // Each day wears what it picked, so a week without opening CLO doesn't repeat one outfit.
        var pieces = input.items.map(\.piece)
        let byID = Dictionary(input.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return (0..<7).map { i in
            let date = Calendar.current.date(byAdding: .day, value: i, to: now.startOfDay)!, isToday = i == 0
            let code = DressCode.of(date, in: input.codes), weather = input.weather(date)
            var day = MorningDay(date: date, reason: "", names: "", temperature: weather.map { "\(Int($0.tempC.rounded()))°" }, symbol: weather?.symbol)
            if code == .uniform {
                (day.reason, day.names, day.uniform) = ("Uniform day.", "Nothing to pick.", true)
                return (day, [])
            }
            let allowed = Set(Stylist.allowed(input.items, code: code).map(\.id))
            let plan = input.plans.first { Calendar.current.isDate($0.day, inSameDayAs: date) }?.pieces(from: input.items) ?? []
            var outfit: [Category: Item] = [:]
            var onlyBlocked = false
            // A plan goes through the same dress code as Today will, or the reminder could promise sandals on a campus day.
            let choice = isToday ? input.choice : plan.isEmpty ? Choice() : Choice(wearing: plan)
            let choices = pieces.filter { allowed.contains($0.id) }
            let ids = Dictionary(grouping: choices, by: \.category).mapValues { Set($0.map(\.id)) }
            let r = Stylist.suggest(choices, weather: weather, choice: choice.only(ids), day: Plan.key(date), today: date, taste: input.taste)
            if !r.outfits.isEmpty { outfit = r.outfits[(isToday ? input.shuffles : 0) % r.outfits.count].compactMapValues { byID[$0] } }
            onlyBlocked = r.onlyBlocked
            let worn = Category.allCases.compactMap { outfit[$0] }
            day.reason = Stylist.reason(outfit, weather: weather, today: date, code: code, onlyBlocked: onlyBlocked, options: input.items.filter { allowed.contains($0.id) })
            day.names = names(worn)
            day.ids = Dictionary(uniqueKeysWithValues: outfit.map { ($0.key.rawValue, $0.value.id) })
            day.worn = isToday && !worn.isEmpty && worn.allSatisfy { ($0.lastWorn ?? .distantPast) >= date }
            let chosen = Set(worn.map(\.id))
            pieces = pieces.map { chosen.contains($0.id) ? $0.worn(on: date) : $0 }
            return (day, worn)
        }
    }

    // MARK: Writing it down

    /// Passes run one after another, and an older one stops as soon as a newer one or a wipe begins.
    private static var latest = 0
    private(set) static var wipes = 0
    private static var last: Task<[MorningDay]?, Never>?

    /// Nil when something newer took over.
    static func publish(_ days: [(day: MorningDay, pieces: [Item])], time: Int?) async -> [MorningDay]? {
        latest += 1
        let turn = latest, before = last
        let mine = Task { () -> [MorningDay]? in
            _ = await before?.value
            return turn == latest ? await write(days, time: time, turn: turn) : nil
        }
        last = mine
        return await mine.value
    }

    /// Pictures are drawn only for outfits that don't have one yet.
    private static func write(_ days: [(day: MorningDay, pieces: [Item])], time: Int?, turn: Int) async -> [MorningDay]? {
        try? FileManager.default.createDirectory(at: MorningStore.folder, withIntermediateDirectories: true)
        var out: [MorningDay] = []
        for (day, pieces) in days {
            var day = day
            if day.isOutfit {
                day.picture = String(Stylist.fnv1a(pieces.map(\.id.uuidString).joined()), radix: 36) + ".png"
                if MorningStore.image(day.picture) == nil || MorningStore.image(day.card) == nil {
                    // Drawing isn't allowed once CLO is off the screen. Without a picture the words still go out.
                    if UIApplication.shared.applicationState != .background, draw(pieces, day) { await Task.yield() } else { day.picture = nil }
                }
            }
            guard turn == latest else { return nil }
            out.append(day)
        }
        let changed = out != MorningStore.load()
        try? MorningStore.save(out)
        if changed { WidgetCenter.shared.reloadAllTimelines() }
        await remind(out, at: time, turn: turn)
        return turn == latest ? out : nil
    }

    static func clear() {
        latest += 1
        wipes += 1
        let before = last
        scheduled = nil
        func erase() {
            MorningStore.clear()
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        }
        erase()
        // Again once a pass that was mid-write has stopped.
        last = Task { _ = await before?.value; erase(); return nil }
        for key in [onKey, timeKey, askedKey, promisedKey] { UserDefaults.standard.removeObject(forKey: key) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// On clear for the widget, and on wood for the reminder.
    private static func draw(_ pieces: [Item], _ day: MorningDay) -> Bool {
        func save<V: View>(_ view: V, _ name: String?, _ data: (UIImage) -> Data?) -> Bool {
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let name, let bytes = r.uiImage.flatMap(data) else { return false }
            return (try? bytes.write(to: MorningStore.folder.appending(path: name), options: .atomic)) != nil
        }
        let look = MiniLook(pieces: pieces).frame(width: 240, height: 320)
        return save(look, day.picture) { $0.pngData() }
            && save(Cabinet(radius: 0) { look }.frame(width: 340, height: 340), day.card) { $0.jpegData(compressionQuality: 0.85) }
    }

    // MARK: Reminder

    /// The outfit a reminder showed, carried by it so the button logs exactly that.
    nonisolated struct Promise: Equatable, Sendable {
        var day: String, ids: [UUID], rained: Bool

        init(_ d: MorningDay) { (day, ids, rained) = (Plan.key(d.date), Category.allCases.compactMap { d.ids[$0.rawValue] }, d.symbol == "cloud.rain") }
        init?(_ info: [AnyHashable: Any]) {
            guard let day = info["day"] as? String, let ids = info["ids"] as? [String] else { return nil }
            (self.day, self.ids, rained) = (day, ids.compactMap(UUID.init), info["rained"] as? Bool ?? false)
        }
        var info: [String: Any] { ["day": day, "ids": ids.map(\.uuidString), "rained": rained] }
    }

    /// "Wearing it" on a reminder. It belongs to the reminder's day, even when tapped after midnight.
    static func wear(_ p: Promise, now: Date = .now, in context: ModelContext, defaults: UserDefaults = .standard) {
        guard let day = Plan.date(p.day), let items = try? context.fetch(FetchDescriptor<Item>()) else { return }
        let pieces = p.ids.compactMap { id in items.first { $0.id == id } }, isToday = p.day == Plan.key(now)
        guard Wear.log(pieces, shown: p.ids, rained: p.rained, at: isToday ? now : Wear.noon(day), in: context) != nil, isToday else { return }
        // Today shows what was put on, with nothing added, even if it was shuffled since or hasn't been opened yet.
        let outfit = Dictionary(pieces.map { ($0.category, $0.id) }, uniquingKeysWith: { a, _ in a })
        var choice = Choice()
        choice.restore(outfit, without: Set(Category.extras.filter { outfit[$0] == nil }))
        defaults.set(choice.rawValue, forKey: Choice.key)
        defaults.set(0, forKey: "today.shuffles")
        defaults.set(p.day, forKey: "today.day")
    }

    /// When each day's reminder is due. Uniform days, worn outfits and times already past stay quiet.
    static func due(_ days: [MorningDay], at minutes: Int, now: Date = .now) -> [(day: MorningDay, when: DateComponents)] {
        days.compactMap { day in
            guard !day.uniform, !day.worn, day.isOutfit,
                  let when = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day.date), when > now else { return nil }
            return (day, Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when))
        }
    }

    private static func remind(_ days: [MorningDay], at minutes: Int?, turn: Int) async {
        let center = UNUserNotificationCenter.current()
        // Leaving the app often changes nothing. Then what is scheduled stays untouched.
        let wanted = minutes.map { Schedule(days: days, minutes: $0) }
        if let wanted, wanted == scheduled { return }
        scheduled = nil
        guard let minutes else { center.removeAllPendingNotificationRequests(); return }
        var requests: [UNNotificationRequest] = []
        for (day, when) in due(days, at: minutes) {
            let content = UNMutableNotificationContent()
            content.title = day.reason
            content.body = day.names
            content.sound = .default
            content.threadIdentifier = "morning"
            content.categoryIdentifier = ReminderTap.category
            content.userInfo = Promise(day).info
            if let picture = attachment(day.card) { content.attachments = [picture] }
            requests.append(UNNotificationRequest(identifier: "morning-" + Plan.key(day.date), content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
        guard turn == latest else { return }
        center.removeAllPendingNotificationRequests()
        var added = 0
        for r in requests where turn == latest { if (try? await center.add(r)) != nil { added += 1 } }
        // Anything that didn't go in is tried again on the next pass.
        if turn == latest, added == requests.count { scheduled = wanted }
    }

    private struct Schedule: Equatable {
        var days: [MorningDay]
        var minutes: Int
    }
    private static var scheduled: Schedule?

    /// The system moves the file away, so it gets its own copy.
    private static func attachment(_ card: String?) -> UNNotificationAttachment? {
        guard let card else { return nil }
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString + ".jpg")
        guard (try? FileManager.default.copyItem(at: MorningStore.folder.appending(path: card), to: copy)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: card, url: copy)
    }

    static func isAllowed() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return [.authorized, .provisional, .ephemeral].contains(s.authorizationStatus)
    }

    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}

extension MorningDay {
    var outfit: Stylist.Outfit { Dictionary(uniqueKeysWithValues: ids.compactMap { k, id in Category(rawValue: k).map { ($0, id) } }) }
}

extension [MorningDay] {
    func on(_ date: Date) -> MorningDay? { first { Calendar.current.isDate($0.date, inSameDayAs: date) } }
}

/// Keeps the week ahead current while CLO is open, and once more as it leaves the screen.
struct MorningKeeper: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(WeatherStore.self) private var weather
    @Environment(\.scenePhase) private var phase
    @Query private var items: [Item]
    @Query private var plans: [Plan]
    @Query private var looks: [Look]
    @Query private var clashes: [Clash]
    @AppStorage(DressCode.key) private var codes = DressCode.standard
    @AppStorage(Choice.key) private var choice = Choice()
    @AppStorage("today.shuffles") private var shuffles = 0
    @AppStorage("today.day") private var day = ""
    @AppStorage(Morning.onKey) private var on = false
    @AppStorage(Morning.timeKey) private var minutes = Morning.standardTime
    @AppStorage(Morning.promisedKey) private var promised = false

    /// Changes when anything the week depends on does. Photos are left out: reading them loads them.
    private var signature: Int {
        var h = Hasher()
        for i in items { h.combine([i.id.uuidString, i.name, i.categoryRaw, i.warmthRaw, i.color]); h.combine([i.closed, i.campusOK]); h.combine(i.lastWorn) }
        for p in plans { h.combine(p.day); h.combine(p.itemIDs) }
        for l in looks { h.combine(l.itemIDs) }
        for c in clashes { h.combine(c.pair) }
        h.combine([codes, choice.rawValue, day, weather.mode.rawValue])
        h.combine(weather.live?.fetched)
        h.combine([shuffles, minutes])
        h.combine(on)
        return h.finalize()
    }

    func body(content: Content) -> some View {
        content
            .task(id: signature) {
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { await update() }
            }
            .onChange(of: phase) {
                if phase == .background { finish() }
                // Back from Settings, maybe with notifications changed.
                if phase == .active { Task { await update() } }
            }
    }

    private func update() async {
        // Today rolls the day over first, or this would write yesterday's choice under today.
        guard day == Plan.key(.now) else { return }
        let wipes = Morning.wipes
        // Notifications can be switched off in Settings while CLO's own switch is on.
        let reminds = on ? await Morning.isAllowed() : false
        // Nothing waits between here and `publish`, so a wipe can't slip in with the old closet in hand.
        guard wipes == Morning.wipes else { return }
        let days = Morning.days(.init(items: items, plans: plans, codes: codes, choice: choice, shuffles: shuffles,
                                      taste: Taste(clashes: clashes, looks: looks), weather: weather.on))
        guard let week = await Morning.publish(days, time: reminds ? minutes : nil) else { return }
        app.week = week
        let widgets = (try? await WidgetCenter.shared.currentConfigurations().count) ?? 0
        promised = reminds || widgets > 0
    }

    /// The system gives a few seconds after CLO leaves the screen.
    private func finish() {
        let id = UIApplication.shared.beginBackgroundTask()
        Task {
            await update()
            UIApplication.shared.endBackgroundTask(id)
        }
    }
}

/// Tapping a reminder always lands on today's outfit. Its button logs the outfit without opening CLO.
final class ReminderTap: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderTap()
    static let opened = Notification.Name("clo.reminder")
    nonisolated static let category = "morning", wearing = "wearing"
    private var context: ModelContext?

    func start(_ context: ModelContext) {
        self.context = context
        // Unlocked only: after an overnight restart the closet can't be read until then.
        let button = UNNotificationAction(identifier: Self.wearing, title: "Wearing it", options: .authenticationRequired)
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [button], intentIdentifiers: [])])
        center.delegate = self
    }

    /// Not the async version: that one finishes off the main thread, and UIKit stops the app for it.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let promise = response.actionIdentifier == Self.wearing ? Morning.Promise(response.notification.request.content.userInfo) : nil
        nonisolated(unsafe) let done = done
        DispatchQueue.main.async {
            if let promise, let context = self.context { Morning.wear(promise, in: context) }
            else { NotificationCenter.default.post(name: Self.opened, object: nil) }
            done()
        }
    }
}

// MARK: - Screens

/// The switch, the time and a preview. Used in You and in the first ask.
struct MorningSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @AppStorage(Morning.onKey) private var on = false
    @AppStorage(Morning.timeKey) private var minutes = Morning.standardTime
    @State private var blocked = false

    private var time: Binding<Date> {
        Binding { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now }
        set: { minutes = Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            preview
            VStack(spacing: 0) {
                Toggle("Send my outfit", isOn: Binding { on && !blocked } set: { turn($0) }).frame(minHeight: 54)
                if on, !blocked {
                    Rectangle().fill(Color.tan.opacity(0.4)).frame(height: 1)
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute).frame(minHeight: 54)
                }
            }
            .font(.dm(16, .medium))
            .tint(.oak)
            .padding(.horizontal, 16)
            .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.cabinet))
            if blocked {
                HStack {
                    Text("Notifications are off for CLO.").font(.dm(14))
                    Spacer()
                    Button("Open Settings") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } }.buttonStyle(.pill)
                }
            }
            Text("Hold the reminder and tap Wearing it to log the outfit.\n\nUniform days stay quiet. If you stop opening CLO, the reminders stop after a week.")
                .font(.dm(13)).foregroundStyle(Color.oak)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task(id: phase) {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            blocked = s.authorizationStatus == .denied
        }
        .animation(.smooth, value: on)
    }

    /// The next outfit, as the reminder will show it.
    @ViewBuilder
    private var preview: some View {
        let now = Calendar.current.component(.hour, from: .now) * 60 + Calendar.current.component(.minute, from: .now)
        let next = app.week.first { !$0.uniform && !$0.worn && $0.isOutfit && ($0.date > .now || minutes > now) } ?? app.week.first { $0.isOutfit }
        if let next {
            HStack(spacing: 12) {
                Image(decorative: "logo-mark").resizable().scaledToFit().padding(7).frame(width: 40, height: 40)
                    .background(Color.cream, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(next.reason).font(.dm(15, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(next.names).font(.dm(14)).lineLimit(2)
                }
                .foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                if let ui = MorningStore.image(next.picture) {
                    Cabinet(radius: Radius.small) { Image(uiImage: ui).resizable().scaledToFit() }.frame(width: 48, height: 56)
                }
            }
            .padding(12)
            .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.cabinet))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Preview: \(next.reason) \(next.names)")
        }
    }

    private func turn(_ wanted: Bool) {
        guard wanted else { on = false; return }
        Task {
            on = await Morning.allow()
            blocked = !on
        }
    }
}

struct MorningPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MorningSettings()
                VStack(alignment: .leading, spacing: 6) {
                    Text("On your Home Screen").font(.cloSubheading).foregroundStyle(Color.walnut)
                    Text("Touch and hold an empty spot, tap Edit, then Add Widget, and look for CLO. There is one for the Lock Screen too.")
                        .font(.dm(15))
                }
            }
            .padding(20)
        }
        .background(Color.cream)
        .navigationTitle("Morning outfit")
    }
}

/// Asked once, after the first outfit is worn.
struct MorningAsk: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Morning.onKey) private var on = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Wake up to your outfit").font(.cloHeading).foregroundStyle(Color.walnut).accessibilityAddTraits(.isHeader)
                Text("CLO can send tomorrow's outfit before you get up.").font(.dm(16)).fixedSize(horizontal: false, vertical: true)
            }
            MorningSettings()
            Spacer(minLength: 0)
            Button(on ? "Done" : "Not now") { dismiss() }
                .buttonStyle(.outline)
        }
        .padding(20)
        .padding(.top, 12)
        .background(Color.cream)
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
    }
}
