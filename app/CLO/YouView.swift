import AuthenticationServices
import StoreKit
import SwiftData
import SwiftUI

struct YouView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Cloud.self) private var cloud
    @Environment(Store.self) private var store
    @Environment(WeatherStore.self) private var weather
    @AppStorage(DressCode.key) private var codesRaw = DressCode.standard
    @AppStorage(Morning.onKey) private var morningOn = false
    @AppStorage(Morning.timeKey) private var morningTime = Morning.standardTime
    @Query private var items: [Item]
    @Query private var looks: [Look]
    @Query private var wears: [Wear]
    @AppStorage(Recap.seenKey) private var recapSeen = ""
    @State private var signingIn = false
    /// True until the sign-in sheet is all the way down.
    @State private var sheetUp = false
    @State private var paywall = false
    @State private var backingUp = false
    @State private var note: String?
    @State private var recap: String?

    private enum Page: Hashable { case settings, campus, morning, privacy, review }

    var body: some View {
        // After "Your December" is opened it moves down to the other months.
        let news = cloud.isConfigured && !cloud.isSignedIn || items.count < 9 ? nil : Recap.fresh(wears: wears, items: items, seen: recapSeen, today: app.today)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScreenHeader(title: "You") {
                        NavigationLink(value: Page.settings) { RoundIcon.face(Image(systemName: "gearshape")) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Settings")
                    }
                    profile
                    nextStep(news)
                    worn
                    RecapRows(hiding: news?.month) { recap = $0 }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .background(Color.cream)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .settings: settings
                case .campus:
                    ScrollView { DressCodeEditor().padding(20) }
                        .background(Color.cream)
                        .navigationTitle("Campus week")
                case .morning: MorningPage()
                case .privacy: PrivacyView()
                case .review: ReviewView()
                }
            }
        }
        .tint(.walnut)
        .alert(note ?? "", isPresented: Binding { note != nil } set: { if !$0 { note = nil } }) {}
        .task(id: cloud.userID) { await cloud.refreshStanding() }
        .modifier(ClosetQuestion(waits: app.screen != .you || app.adding.isOpen || sheetUp || paywall || recap != nil || note != nil) { note = $0 })
        .onChange(of: signingIn) { if signingIn { sheetUp = true } }
        .sheet(isPresented: $signingIn, onDismiss: { sheetUp = false }) { SignInView { _ in } }
        .sheet(isPresented: $paywall) { Paywall(reason: .browsing) }
        .sheet(isPresented: Binding { recap != nil } set: { if !$0 { recap = nil } }) { if let recap { RecapSheet(month: recap) } }
    }

    // MARK: You

    private var profile: some View {
        let handle = cloud.username.map { "@\($0)" }
        let name = cloud.isSignedIn ? cloud.name ?? handle ?? cloud.email ?? "" : "Your closet"
        let detail = cloud.isSignedIn ? (cloud.name == nil ? cloud.email : handle ?? cloud.email) : "Only on this phone"
        return HStack(spacing: 16) {
            avatar(name)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.dm(20, .bold)).foregroundStyle(Color.walnut)
                if let detail, detail != name { Text(detail).font(.dm(14)).foregroundStyle(Color.oak) }
                Text("\(items.count) \(items.count == 1 ? "piece" : "pieces") · \(looks.count) \(looks.count == 1 ? "look" : "looks")").font(.dm(14, .medium))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func avatar(_ name: String) -> some View {
        ZStack {
            Circle().fill(cloud.isSignedIn ? Color.walnut : Color.beige)
            if cloud.isSignedIn {
                Text(name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "").font(.system(size: 30, weight: .bold)).foregroundStyle(Color.cream)
                AsyncImage(url: cloud.picture) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            } else {
                Image("icon-profile").resizable().frame(width: 32, height: 32).foregroundStyle(Color.oak)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    /// One thing at a time, the most useful first. Nothing when there is nothing to do.
    @ViewBuilder
    private func nextStep(_ news: Recap?) -> some View {
        if cloud.isConfigured, !cloud.isSignedIn {
            VStack(spacing: 8) {
                Button("Sign in") { signingIn = true }.buttonStyle(.filled)
                Text(cloud.hasCommunity == true ? "Back up your closet and post looks. You can skip this." : "Back up your closet. You can skip this.")
                    .font(.dm(13)).foregroundStyle(Color.oak).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        } else if items.count < 9 {
            VStack(spacing: 8) {
                Button("Add clothes") { app.add() }.buttonStyle(.filled)
                Text("\(9 - items.count) more for better ideas.").font(.dm(13)).foregroundStyle(Color.oak)
            }
            .frame(maxWidth: .infinity)
        } else if let news {
            Button { recap = news.month } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your \(news.name)").font(.dm(17, .semibold)).foregroundStyle(Color.cream)
                        Text("\(news.outfits.count) outfits to look back on").font(.dm(14)).foregroundStyle(Color.warmLight)
                    }
                    Spacer()
                    Text("See it").font(.dm(14, .semibold)).foregroundStyle(Color.walnut)
                        .padding(.horizontal, 16).frame(minHeight: 36).background(Color.cream, in: .capsule)
                }
                .padding(16)
                .background(Color.walnut, in: .rect(cornerRadius: Radius.cabinet))
            }
            .buttonStyle(.plain)
        }
    }

    private var worn: some View {
        // Two outfits on one day: the later one first.
        let last = Array(wears.reversed().sorted { $0.day > $1.day }.lazy.map { w in (w, w.itemIDs.compactMap { id in items.first { $0.id == id } }) }.filter { !$1.isEmpty }.prefix(3))
        return VStack(alignment: .leading, spacing: 10) {
            heading("What you wore")
            if last.isEmpty {
                Text("Outfits you wear will show here.").font(.dm(15)).foregroundStyle(Color.oak)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(Color.beige.opacity(0.6), in: .rect(cornerRadius: Radius.cabinet))
            } else {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { i in
                        if i < last.count {
                            VStack(spacing: 6) {
                                Cabinet(radius: Radius.card) { MiniLook(pieces: last[i].1) }.frame(height: 150)
                                Text(day(last[i].0)).font(.dm(13, .medium)).foregroundStyle(Color.oak)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(day(last[i].0)), \(names(last[i].1))")
                        } else {
                            Color.clear.frame(height: 150)
                        }
                    }
                }
            }
        }
    }

    private func day(_ wear: Wear) -> String {
        guard let d = Plan.date(wear.day) else { return "" }
        let ago = Calendar.current.dateComponents([.day], from: d.startOfDay, to: app.today).day ?? 0
        return ago == 0 ? "Today" : ago == 1 ? "Yesterday" : d.formatted((2...6).contains(ago) ? .dateTime.weekday(.wide) : .dateTime.month(.abbreviated).day())
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.dm(17, .semibold)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
    }

    // MARK: Settings

    private var settings: some View {
        let ruled = codesRaw.count { $0 != "F" }
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                group("Getting dressed") {
                    NavigationLink(value: Page.morning) {
                        row("Morning outfit", morningOn ? (Calendar.current.date(bySettingHour: morningTime / 60, minute: morningTime % 60, second: 0, of: .now) ?? .now)
                            .formatted(date: .omitted, time: .shortened) : "Off")
                    }
                    line
                    NavigationLink(value: Page.campus) { row("Campus week", ruled == 0 ? "Wear anything" : "\(ruled) \(ruled == 1 ? "day" : "days")") }
                    line
                    Menu {
                        Picker("Weather", selection: Bindable(weather).mode) {
                            ForEach(WeatherStore.Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Button { Task { await weather.refresh(askForLocation: true) } } label: { Label("Use my location", image: "icon-location") }
                    } label: {
                        row("Weather", [weather.mode.rawValue, weather.mode == .auto ? weather.live?.place : nil].compactMap { $0 }.joined(separator: ", "))
                    }
                }
                group(cloud.isConfigured ? "Your account" : "Your closet") {
                    if cloud.isConfigured {
                        Button { cloud.isSignedIn ? backUp() : (signingIn = true) } label: {
                            row("Backup", backingUp || cloud.isBackingUp ? "Backing up…" : !cloud.isSignedIn ? "Off" : cloud.question != nil ? "Choose a closet" : cloud.lastBackup.map { $0.formatted(.relative(presentation: .named)) } ?? "Back up now")
                        }
                        .disabled(backingUp)
                        line
                    }
                    NavigationLink(value: Page.privacy) { row(cloud.isSignedIn ? "Account and privacy" : "Privacy and data", "") }
                }
                group("Plan") {
                    Button { if !store.isPremium { paywall = true } } label: {
                        row(store.isPremium ? "Premium" : "Free plan", store.isPremium ? "Unlimited pieces" : "\(items.count) of \(Store.freeLimit) pieces")
                    }
                }
                if let standing = cloud.standing, standing.reviewer {
                    group("Only reviewers see this") {
                        NavigationLink(value: Page.review) { row("Review posts", standing.waiting == 0 ? "All done" : "\(standing.waiting) waiting") }
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(20)
        }
        .background(Color.cream)
        .navigationTitle("Settings")
        .toolbar(.visible, for: .navigationBar)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.dm(14, .medium)).foregroundStyle(Color.oak).padding(.leading, 4).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: rows)
                .padding(.horizontal, 16)
                .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.cabinet))
        }
    }

    private var line: some View { Rectangle().fill(Color.tan.opacity(0.4)).frame(height: 1) }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.dm(15, .medium)).foregroundStyle(Color.ink)
            Spacer()
            Text(value).font(.dm(14)).foregroundStyle(Color.oak).lineLimit(1)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.oak)
        }
        .frame(minHeight: 50)
        .contentShape(.rect)
    }

    private func backUp() {
        backingUp = true
        Task {
            note = await BackupNote.after { try await cloud.connect(context) > 0 ? BackupNote.back : BackupNote.saved }
            backingUp = false
            await cloud.listen()
        }
    }
}

enum BackupNote {
    /// Runs a backup or restore and says how it went. Nil when the person has a question to answer first.
    static let back = "Your closet is back.", saved = "Backed up."

    static func after(_ work: () async throws -> String) async -> String? {
        do { return try await work()
        } catch is Cloud.Asked { return nil
        } catch is CancellationError { return nil
        } catch is Cloud.Edited { return "You changed your closet meanwhile, so it was left alone. Try again."
        } catch is Neon.NewerFormat { return "This closet was saved by a newer CLO. Update the app, then try again."
        } catch let e as Neon.Failure where e.status == 401 { return "Your sign-in has ended. Sign in again to back up."
        } catch let e as Neon.Failure where e.status == 413 { return "Your backup is full."
        } catch { return "That didn't work. Check your connection and try again." }
    }
}

/// Asks which closet to keep when the account and the phone each have one.
struct ClosetQuestion: ViewModifier {
    /// True while a sheet is up. An alert can't open over it.
    var waits: Bool
    let done: (String?) -> Void
    @Environment(\.modelContext) private var context
    @Environment(Cloud.self) private var cloud
    @State private var working = false

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding { cloud.question != nil && !waits && !working } set: { _ in }) {
            if case .twoClosets = cloud.question {
                Button("Use my account's closet") { answer { try await cloud.useAccountCloset(context); return BackupNote.back } }
            }
            Button("Use this phone's closet") { answer { try await cloud.usePhoneCloset(context); return BackupNote.saved } }
            Button("Not now", role: .cancel) { cloud.notNow() }
        } message: {
            Text(message)
        }
    }

    private var title: String {
        if case .twoClosets = cloud.question { "Which closet do you want to keep?" } else { "Back up this closet here?" }
    }
    private var message: String {
        switch cloud.question {
        case .twoClosets(_, let pieces):
            "Your account has a different closet, with \(pieces) \(pieces == 1 ? "piece" : "pieces"). The one you pick replaces the other. This can't be undone."
        default:
            "The clothes on this phone were backed up to another account."
        }
    }

    private func answer(_ work: @escaping () async throws -> String) {
        working = true
        Task {
            done(await BackupNote.after(work))
            working = false
        }
    }
}

/// Account, stored data and the ways to delete them.
struct PrivacyView: View {
    @Environment(\.modelContext) private var context
    @Environment(Cloud.self) private var cloud
    @Environment(Store.self) private var store
    @Environment(AppModel.self) private var app
    @AppStorage("onboarded") private var onboarded = false
    @State private var naming = false
    @State private var confirmWipe = false
    @State private var confirmDeleteAccount = false
    @State private var deleting = false
    @State private var note: String?

    var body: some View {
        List {
            Group {
                if cloud.isSignedIn {
                    Section("Account") {
                        if cloud.hasCommunity == true, cloud.standing?.agreed == true {
                            Button { naming = true } label: {
                                LabeledContent("Username", value: cloud.username.map { "@\($0)" } ?? "Pick one")
                            }
                        }
                        if let email = cloud.email { LabeledContent("Email", value: email) }
                        if cloud.hasCommunity == true { NavigationLink("Blocked people") { BlockedPeople() } }
                        Button("Sign out") { Task { await cloud.signOut() } }
                        Button(deleting ? "Deleting…" : "Delete account", role: .destructive) { confirmDeleteAccount = true }
                            .foregroundStyle(Color.danger)
                            .disabled(deleting)
                    }
                }
                Section {
                    Button("Add the sample pieces") {
                        note = Sample.load(into: context) == 0 ? "The sample pieces are already in your closet." : "Sample pieces added."
                    }
                    Button("Delete everything on this phone", role: .destructive) { confirmWipe = true }.foregroundStyle(Color.danger)
                } header: {
                    Text("Closet")
                } footer: {
                    Text("Photos stay on this phone unless you sign in to back them up. You can delete them anytime.\n\nLive weather comes from Open-Meteo. CLO sends only a rough location, or Manila if location is off.")
                }
                #if DEBUG
                Section("Testing") {
                    Toggle("Premium (testing)", isOn: Bindable(store).testPremium).tint(.oak)
                }
                #endif
            }
            .listRowBackground(Color.beige.opacity(0.6))
        }
        .font(.dm(16))
        .scrollContentBackground(.hidden)
        .background(Color.cream)
        .navigationTitle(cloud.isSignedIn ? "Account and privacy" : "Privacy and data")
        .navigationBarTitleDisplayMode(.inline)
        .alert(note ?? "", isPresented: Binding { note != nil } set: { if !$0 { note = nil } }) {}
        .sheet(isPresented: $naming) { UsernameSheet() }
        .alert("Delete all clothes, looks and plans on this phone?", isPresented: $confirmWipe) {
            Button("Cancel", role: .cancel) {}
            Button("Delete everything", role: .destructive) {
                cloud.willWipePhone()
                try? context.delete(model: Item.self)
                try? context.delete(model: Look.self)
                try? context.delete(model: Plan.self)
                try? context.delete(model: Clash.self)
                try? context.delete(model: Wear.self)
                UserDefaults.standard.removeObject(forKey: Choice.key)
                for key in [Recap.seenKey, Recap.dayKey] { UserDefaults.standard.removeObject(forKey: key) }
                Morning.clear()
                app.adding.discard()
                cloud.didWipePhone()
                Task { await cloud.signOut() }
                onboarded = false
            }
        } message: {
            Text(cloud.isSafe(context) ? "You'll be signed out. Your account keeps its backup, so you can sign in to bring it back."
                 : cloud.isSignedIn ? "Not everything here is backed up. What isn't will be gone for good." : "This can't be undone.")
        }
        .alert("Delete your CLO account?", isPresented: $confirmDeleteAccount) {
            Button("Cancel", role: .cancel) {}
            Button("Delete account", role: .destructive) {
                deleting = true
                Task {
                    do { try await cloud.deleteAccount(); note = "Account deleted. Your closet stays on this phone." }
                    catch { note = "Couldn't delete the account. Try again." }
                    deleting = false
                }
            }
        } message: {
            Text("This removes your backup, posts and likes. It can't be undone.")
        }
    }
}

/// Email, then a 6-digit code. Restores an empty phone from the account, otherwise backs this one up.
struct SignInView: View {
    let done: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webSession
    @Environment(Cloud.self) private var cloud
    @Query private var items: [Item]
    @State private var email = ""
    @State private var code = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error: String?
    @State private var resendIn = 0
    @FocusState private var focused: Bool
    @FocusState private var codeFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                Group { if sent { codeStep } else { emailStep } }.padding(20)
            }
            .background(Color.cream)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(cloud.hasGoogle ? "Sign in" : "Sign in with email").font(.dm(28, .bold)).foregroundStyle(Color.walnut)
            if cloud.hasGoogle {
                Button {
                    enter("Google sign-in didn't work. Try again, or use a code.") { try await cloud.signInWithGoogle(using: webSession) }
                } label: {
                    Label { Text("Continue with Google") } icon: { Image("google-g").resizable().frame(width: 20, height: 20) }
                }
                .buttonStyle(.outline)
                .disabled(busy)
                HStack(spacing: 12) {
                    Rectangle().fill(Color.tan.opacity(0.5)).frame(height: 1)
                    Text("or").font(.dm(14)).foregroundStyle(Color.oak)
                    Rectangle().fill(Color.tan.opacity(0.5)).frame(height: 1)
                }
                .accessibilityHidden(true)
            }
            Text("We'll send a 6-digit code. No password.").font(.dm(15)).foregroundStyle(Color.oak)
            TextField("you@school.edu.ph", text: $email)
                .font(.dm(17))
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(14)
                .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .submitLabel(.send)
                .onSubmit(send)
                .onAppear { focused = !cloud.hasGoogle }
            errorText
            Button(action: send) {
                if busy { ProgressView().tint(.cream) } else { Text("Send code") }
            }
            .buttonStyle(.filled)
            .disabled(!email.contains("@") || busy)
        }
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Check your email").font(.dm(28, .bold)).foregroundStyle(Color.walnut)
            HStack(spacing: 6) {
                Text("Code sent to \(Text(email).fontWeight(.semibold).foregroundStyle(Color.ink))").foregroundStyle(Color.oak)
                Spacer()
                Button("Change") { sent = false; code = ""; error = nil }
                    .font(.dm(15, .medium))
                    .fixedSize()
                    .frame(minWidth: Height.tap, minHeight: Height.tap)
            }
            .font(.dm(15))
            ZStack {
                TextField("", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .focused($codeFocused)
                    .onAppear { codeFocused = true }
                    .opacity(0.02)
                    .accessibilityLabel("6-digit code")
                    .onChange(of: code) {
                        code = String(code.filter(\.isNumber).prefix(6))
                        if code.count == 6 { verify() }
                    }
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { i in
                        let chars = Array(code)
                        Text(i < chars.count ? String(chars[i]) : "")
                            .font(.dm(24, .semibold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(i == chars.count && codeFocused ? Color.oak : .clear, lineWidth: 2))
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onTapGesture { codeFocused = true }
            errorText
            if busy { ProgressView().frame(maxWidth: .infinity) }
            Button {
                openURL(URL(string: "message://")!) { opened in
                    if !opened { error = "Open your email app to find the code." }
                }
            } label: { Label("Open Mail", systemImage: "envelope") }
                .buttonStyle(.outline)
            Button(resendIn > 0 ? "Resend in \(resendIn)s" : "Get a new code") { send() }
                .font(.dm(15, .medium))
                .disabled(resendIn > 0 || busy)
                .frame(maxWidth: .infinity, minHeight: 44)
                .task(id: resendIn) {
                    guard resendIn > 0 else { return }
                    try? await Task.sleep(for: .seconds(1))
                    resendIn -= 1
                }
        }
    }

    @ViewBuilder private var errorText: some View {
        if let error { Text(error).font(.dm(14)).foregroundStyle(Color.danger) }
    }

    private func send() {
        guard email.contains("@"), !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                try await cloud.sendCode(to: email)
                sent = true
                resendIn = 45
                codeFocused = true
            } catch {
                self.error = "Couldn't send the code. Check the address and try again."
            }
            busy = false
        }
    }

    private func verify() {
        enter("That code didn't work. Check it or get a new one.") {
            try await cloud.verify(email: email, code: code)
            return true
        }
    }

    private func enter(_ problem: String, _ signIn: @escaping () async throws -> Bool) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                guard try await signIn() else { return }
                // If this fails, or needs an answer, Backup in You picks it up.
                let restored = (try? await cloud.connect(context)) ?? 0
                done(restored)
                dismiss()
            } catch {
                self.error = problem
                code = ""
            }
        }
    }
}

struct UsernameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Cloud.self) private var cloud
    @State private var name = ""
    @State private var error: String?

    private var valid: Bool { name.range(of: "^[a-z0-9_.]{3,20}$", options: .regularExpression) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pick a username").font(.dm(24, .bold)).foregroundStyle(Color.walnut)
            Text("Shown on looks you post. 3–20 letters, numbers, dots or underscores.").font(.dm(14)).foregroundStyle(Color.oak)
            TextField("username", text: $name)
                .font(.dm(17))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(14)
                .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: name) { name = name.lowercased() }
            if let error { Text(error).font(.dm(14)).foregroundStyle(Color.danger) }
            Button("Save") {
                Task {
                    do { try await cloud.setUsername(name); dismiss() } catch let e as Neon.Failure {
                        self.error = switch e.status {
                        case 409: "That name is taken. Try another."
                        case 422: "That name isn't allowed. Try another."
                        case 429: "You can change your username once a week."
                        default: "That didn't work. Try again."
                        }
                    } catch { self.error = "Check your connection and try again." }
                }
            }
            .buttonStyle(.filled)
            .disabled(!valid)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.cream)
        .presentationDetents([.medium])
        .onAppear { name = cloud.username ?? "" }
    }
}

struct Paywall: View {
    enum Reason { case limit, browsing }
    let reason: Reason
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    @Query private var items: [Item]
    @State private var products: [Product] = []
    @State private var loaded = false
    @State private var buying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.dm(24, .bold)).foregroundStyle(Color.walnut)
            if reason == .limit {
                ProgressView(value: Double(min(items.count, Store.freeLimit)), total: Double(Store.freeLimit)).tint(.oak)
            }
            VStack(alignment: .leading, spacing: 10) {
                check("Unlimited pieces in your closet")
                check("Helps keep CLO running")
            }
            if products.isEmpty {
                if loaded {
                    #if DEBUG
                    Text("Premium isn't on sale in this test build. Turn on Premium (testing) under Settings, Privacy and data, to try it.")
                        .font(.dm(14)).foregroundStyle(Color.oak)
                    #else
                    Text("Premium isn't available yet.").font(.dm(14)).foregroundStyle(Color.oak)
                    #endif
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            ForEach(products) { p in
                Button {
                    buying = true
                    Task {
                        if case .success(.verified(let t)) = try? await p.purchase() { await t.finish() }
                        await store.refresh()
                        buying = false
                        if store.isPremium { dismiss() }
                    }
                } label: {
                    Text("\(p.displayPrice) / \(p.subscription?.subscriptionPeriod.unit == .year ? "year" : "month")")
                }
                .buttonStyle(p.subscription?.subscriptionPeriod.unit == .year ? AnyButtonStyle(.filled) : AnyButtonStyle(.outline))
                .disabled(buying)
            }
            if !products.isEmpty {
                Text("Cancel anytime in Settings.").font(.dm(13)).foregroundStyle(Color.oak).frame(maxWidth: .infinity)
                Button("Restore purchases") { Task { try? await AppStore.sync(); await store.refresh() } }
                    .font(.dm(14, .medium)).frame(maxWidth: .infinity)
            }
            Button("Maybe later") { dismiss() }
                .font(.dm(15, .medium))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.cream)
        .presentationDetents([.medium, .large])
        .task {
            products = ((try? await Product.products(for: Store.productIDs)) ?? []).sorted { $0.price < $1.price }
            loaded = true
        }
    }

    private var title: String {
        switch reason {
        case .limit: "You've added \(Store.freeLimit) of \(Store.freeLimit) free pieces"
        case .browsing: "CLO Premium"
        }
    }

    private func check(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.oak)
            Text(text).font(.dm(16))
        }
    }
}

struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ s: S) { make = { AnyView(s.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
