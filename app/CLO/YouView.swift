import StoreKit
import SwiftData
import SwiftUI

struct YouView: View {
    @Environment(\.modelContext) private var context
    @Environment(Cloud.self) private var cloud
    @Environment(Store.self) private var store
    @Environment(WeatherStore.self) private var weather
    @AppStorage("onboarded") private var onboarded = false
    @Query private var items: [Item]
    @Query private var looks: [Look]
    @Query private var plans: [Plan]
    @State private var signingIn = false
    @State private var naming = false
    @State private var paywall = false
    @State private var backingUp = false
    @State private var confirmWipe = false
    @State private var confirmDeleteAccount = false
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScreenHeader(title: "You").padding(.horizontal, 20)
                    profile
                }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                Section("Premium") {
                    HStack {
                        Text(store.isPremium ? "Premium" : "Free")
                        Spacer()
                        Text(store.isPremium ? "Unlimited pieces" : "\(items.count) of \(Store.freeLimit) pieces")
                            .foregroundStyle(Color.oak)
                    }
                    if !store.isPremium { Button("See Premium") { paywall = true } }
                    Toggle("Premium (testing)", isOn: Bindable(store).testPremium).tint(.oak)
                }

                Section {
                    NavigationLink("Campus week") {
                        ScrollView { DressCodeEditor().padding(20) }
                            .background(Color.cream)
                            .navigationTitle("Campus week")
                    }
                    Picker("Weather", selection: Bindable(weather).mode) {
                        ForEach(WeatherStore.Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Button("Use my location") { Task { await weather.refresh(askForLocation: true) } }
                } header: {
                    Text("Your days")
                } footer: {
                    Text("Live weather comes from Open-Meteo. CLO sends only a rough location, or Manila if location is off.")
                }

                if cloud.isSignedIn {
                    Section {
                        Button {
                            backingUp = true
                            Task {
                                do { try await cloud.backup(context); note = "Backed up." } catch { note = "Backup failed. Try again on Wi-Fi." }
                                backingUp = false
                            }
                        } label: {
                            HStack {
                                Text("Back up now")
                                Spacer()
                                if backingUp { ProgressView() }
                            }
                        }
                        .disabled(backingUp)
                        Button("Sign out") { Task { await cloud.signOut() } }
                        Button("Delete account", role: .destructive) { confirmDeleteAccount = true }
                    } header: {
                        Text("Account")
                    } footer: {
                        Text(cloud.lastBackup.map { "Last backup \($0.formatted(.relative(presentation: .named)))." } ?? "Not backed up yet.")
                    }
                }

                Section {
                    Button("Add the sample pieces") { Sample.load(into: context) }
                    Button("Delete everything on this phone", role: .destructive) { confirmWipe = true }
                } header: {
                    Text("Closet")
                } footer: {
                    Text("Photos stay on this phone unless you sign in to back them up. You can delete them anytime.")
                }
            }
            .font(.dm(16))
            .scrollContentBackground(.hidden)
            .background(Color.cream)
            .toolbar(.hidden, for: .navigationBar)
            .alert(note ?? "", isPresented: Binding { note != nil } set: { if !$0 { note = nil } }) {}
            .sheet(isPresented: $signingIn) { SignInView { _ in } }
            .sheet(isPresented: $naming) { UsernameSheet() }
            .sheet(isPresented: $paywall) { Paywall(reason: .browsing) }
            .confirmationDialog("Delete all clothes, looks and plans on this phone?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) {
                    try? context.delete(model: Item.self)
                    try? context.delete(model: Look.self)
                    try? context.delete(model: Plan.self)
                    onboarded = false
                }
            } message: {
                Text("Your account backup, if any, stays until the next backup.")
            }
            .confirmationDialog("Delete your CLO account?", isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) {
                    Task {
                        do { try await cloud.deleteAccount(); note = "Account deleted. Your closet stays on this phone." }
                        catch { note = "Couldn't delete the account. Try again." }
                    }
                }
            } message: {
                Text("This removes your backup, posts and likes. It can't be undone.")
            }
        }
    }

    private var profile: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.beige)
                if let name = cloud.username {
                    Text(name.prefix(1).uppercased()).font(.dm(30, .semibold)).foregroundStyle(Color.walnut)
                } else {
                    Image("icon-profile").resizable().frame(width: 34, height: 34).foregroundStyle(Color.oak)
                }
            }
            .frame(width: 76, height: 76)
            if cloud.isSignedIn {
                Button { naming = true } label: {
                    HStack(spacing: 6) {
                        Text(cloud.username.map { "@\($0)" } ?? "Pick a username").font(.dm(20, .semibold))
                        Image(systemName: "pencil").font(.system(size: 14))
                    }
                }
                .buttonStyle(.plain)
                if let email = cloud.email { Text(email).font(.dm(14)).foregroundStyle(Color.oak) }
            } else {
                Text("Your closet lives on this phone").font(.dm(18, .semibold))
                if cloud.isConfigured {
                    Button("Sign in to back up and join the community") { signingIn = true }
                        .buttonStyle(.filled)
                }
            }
            HStack {
                stat(items.count, "Pieces")
                stat(looks.count, "Looks")
                stat(plans.filter { $0.day >= Date.now.startOfDay }.count, "Planned")
            }
            .padding(.vertical, 12)
            .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.dm(20, .bold)).foregroundStyle(Color.walnut)
            Text(label).font(.dm(13)).foregroundStyle(Color.oak)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Email, then a 6-digit code. Restores an empty phone from the account, otherwise backs this one up.
struct SignInView: View {
    let done: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(Cloud.self) private var cloud
    @Query private var items: [Item]
    @State private var email = ""
    @State private var code = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error: String?
    @State private var resendIn = 0
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if sent { codeStep } else { emailStep }
                if let error { Text(error).font(.dm(14)).foregroundStyle(.red) }
                Spacer()
            }
            .padding(20)
            .background(Color.cream)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focused = true }
        }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sign in with email").font(.dm(28, .bold)).foregroundStyle(Color.walnut)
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
                Text("Code sent to").foregroundStyle(Color.oak)
                Text(email).fontWeight(.semibold)
                Button("Change") { sent = false; code = ""; error = nil }.font(.dm(15, .medium))
            }
            .font(.dm(15))
            ZStack {
                TextField("", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .focused($focused)
                    .opacity(0.02)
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
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(i == chars.count && focused ? Color.oak : .clear, lineWidth: 2))
                    }
                }
                .allowsHitTesting(false)
            }
            .onTapGesture { focused = true }
            .accessibilityElement()
            .accessibilityLabel("6-digit code, \(code.count) entered")
            if busy { ProgressView().frame(maxWidth: .infinity) }
            Button { openURL(URL(string: "message://")!) } label: { Label("Open Mail", systemImage: "envelope") }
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

    private func send() {
        busy = true
        error = nil
        Task {
            do {
                try await cloud.sendCode(to: email)
                sent = true
                resendIn = 45
                focused = true
            } catch {
                self.error = "Couldn't send the code. Check the address and try again."
            }
            busy = false
        }
    }

    private func verify() {
        busy = true
        error = nil
        Task {
            do {
                try await cloud.verify(email: email, code: code)
                var restored = 0
                if items.isEmpty { restored = (try? await cloud.restore(context)) ?? 0 } else { try? await cloud.backup(context) }
                done(restored)
                dismiss()
            } catch {
                self.error = "That code didn't work. Check it or get a new one."
                code = ""
            }
            busy = false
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
            if let error { Text(error).font(.dm(14)).foregroundStyle(.red) }
            Button("Save") {
                Task {
                    do { try await cloud.setUsername(name); dismiss() } catch { self.error = "That name is taken. Try another." }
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
    enum Reason { case limit, posting, browsing }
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
                check("Post looks to the community")
                check("Helps keep CLO running")
            }
            if products.isEmpty {
                if loaded {
                    Text("Premium isn't on sale in this test build. Turn on Premium (testing) in You to try it.")
                        .font(.dm(14)).foregroundStyle(Color.oak)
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
        case .posting: "Posting is part of Premium"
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
