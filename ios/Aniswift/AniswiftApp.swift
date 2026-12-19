import AuthenticationServices
import Kingfisher
import LocalAuthentication
import SwiftUI
import UIKit

/// A title a widget asked the app to open: the sheet needs a value it can tell
/// apart, so the page is shown once per request.
private struct LinkedTitle: Identifiable {
    let title: Title
    var id: String { title.id }
}

@main
@MainActor
struct AniswiftApp: App {    @State private var store = Store()
    @AppStorage(SettingKey.accent) private var accent = AccentChoice.white.rawValue
    @AppStorage(SettingKey.appearance) private var appearance = AppearanceChoice.system.rawValue
    @AppStorage(SettingKey.openLinksInApp) private var openLinksInApp = true
    @AppStorage(SettingKey.tourSeen) private var tourSeen = false
    @AppStorage(SettingKey.lastTab) private var lastTab = "anime"
    @AppStorage(SettingKey.tabBarBehavior) private var tabBarBehavior = "never"
    @AppStorage(SettingKey.lockEnabled) private var lockEnabled = false
    @AppStorage(SettingKey.lockDelay) private var lockDelay = 0
    @Environment(\.scenePhase) private var scenePhase
    /// When the app went to the background, so the timer can be measured.
    @State private var leftAt: Date?
    /// Whether the page is hidden: a build with the lock on starts locked, so
    /// the first thing a reader sees is the prompt.
    @State private var locked: Bool
    @State private var tab: String
    /// The title a widget's row asked for, shown over whatever was on screen.
    /// The tab stacks keep no path to push onto, so the page arrives in a sheet
    /// of its own rather than taking the reader a tab away from where they were.
    @State private var linkedTitle: LinkedTitle?

    /// The tabs this build has, in the order the bar draws them: the only values
    /// a stored preference may select, since an identifier written by an older
    /// build would restore a tab that no longer exists.
    private static let tabOrder = ["anime", "manga", "discover", "feed", "profile"]

    init() {
        let defaults = UserDefaults.standard
        let startsOnPreferred = defaults.object(forKey: SettingKey.preferredLaunch) as? Bool ?? false
        let stored =
            startsOnPreferred
            ? defaults.string(forKey: SettingKey.launchTab) ?? "anime"
            : defaults.string(forKey: SettingKey.lastTab) ?? "anime"
        _tab = State(initialValue: Self.tabOrder.contains(stored) ? stored : "anime")
        _locked = State(initialValue: defaults.bool(forKey: SettingKey.lockEnabled))
        // Posters and avatars are reused across scrolling and back navigation, so
        // keep them longer than Kingfisher's one-week disk default.
        let images = ImageCache.default
        images.memoryStorage.config.expiration = .seconds(3600)
        images.diskStorage.config.expiration = .days(30)
        images.diskStorage.config.sizeLimit = 500 * 1024 * 1024
    }

    private var accentColor: Color {
        (AccentChoice(rawValue: accent) ?? .white).color
    }

    /// Whether the welcome tour is up: it opens with the first launch and
    /// closes onto a flag that keeps it from opening again on its own.
    private var showsTour: Binding<Bool> {
        Binding(
            get: { !tourSeen },
            set: { shown in if !shown { tourSeen = true } })
    }

    var body: some Scene {
        WindowGroup {
            rootTabs
                // The first launch opens on the welcome tour: the app's own
                // flag answers it, so the tour is shown once and never again
                // on its own; About plays it again.
                .fullScreenCover(isPresented: showsTour) {
                    WelcomeTour { tourSeen = true }
                }
                .onChange(of: tab) { _, value in lastTab = value }
                .sensoryFeedback(.selection, trigger: tab)
                .sensoryFeedback(.success, trigger: store.successSignal)
                .sensoryFeedback(.error, trigger: store.failureSignal)
                .tint(accentColor)
                .preferredColorScheme(AppearanceChoice(rawValue: appearance)?.scheme)
                .environment(
                    \.openURL,
                    OpenURLAction { url in
                        // A social link is tried as an app first, so a reader
                        // with the app installed never leaves the device: the app
                        // answers it, and the page opens when nothing does.
                        if let host = url.host(), SocialLinks.isSocial(host) {
                            SocialLinks.open(url)
                            return .handled
                        }
                        // A MyAnimeList page the app does not draw itself —
                        // a forum topic, a stack, a review — opens in the
                        // app's web view: the site answers a plain request
                        // with its acceptance page, so the page is drawn by
                        // the browser engine the site is written for, in a
                        // sheet of Aniswift's own.
                        if let host = url.host()?.lowercased(),
                            host == "myanimelist.net" || host == "www.myanimelist.net",
                            let scheme = url.scheme, ["http", "https"].contains(scheme)
                        {
                            return WebPage.present(url) ? .handled : .systemAction
                        }
                        guard openLinksInApp, let scheme = url.scheme,
                            ["http", "https"].contains(scheme)
                        else { return .systemAction }
                        return InAppBrowser.present(url) ? .handled : .systemAction
                    }
                )
                .environment(store)
                .onOpenURL { url in openWidgetLink(url) }
                .sheet(item: $linkedTitle) { request in
                    NavigationStack {
                        TitleScreen(title: request.title)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button("Close") { linkedTitle = nil }
                                }
                            }
                    }
                    .environment(store)
                }
                .task {
                    #if DEBUG && targetEnvironment(simulator)
                    if !store.api.hasSession,
                       let fixture = ProcessInfo.processInfo.environment["ANISWIFT_UI_TEST_LIST"],
                       let snapshot = try? JSONDecoder().decode(ListCache.self, from: Data(fixture.utf8)) {
                        store.restoreListSnapshot(snapshot)
                        store.checking = false
                        return
                    }
                    #endif
                    await store.restore()
                }
                // A failure is the notice every screen draws, at the bottom edge
                // where the reader keeps the page: the alert this replaces
                // stopped the screen for a sentence worth reading once. It
                // arrives and goes without motion, so nothing has to ask Reduce
                // Motion at the root, which has no environment to read.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let message = store.message {
                        LedgerFailureBar(message: message) { store.message = nil }
                            .padding(.horizontal, LedgerLayout.inset)
                            .padding(.bottom, 8)
                    }
                }
                // A bar that arrives while the reader is elsewhere in the screen
                // says itself out loud, the way the alert used to.
                .onChange(of: store.message) { _, message in
                    guard let message else { return }
                    UIAccessibility.post(notification: .announcement, argument: message)
                }
                .onChange(of: scenePhase) { _, phase in updateLock(for: phase) }
                // The page stays hidden until Face ID, Touch ID or the passcode
                // answers. While the app is not active, a cover keeps the page
                // out of the app switcher as well.
                .overlay {
                    if locked {
                        LockScreen { locked = false }
                    } else if lockEnabled, scenePhase != .active {
                        Palette.background.ignoresSafeArea()
                    }
                }
        }
    }

    /// A widget's row carries a link to the title it draws, so a tap on a card
    /// lands where a tap on a list row would: the app reads the kind and the
    /// MyAnimeList id, asks the catalog for the page and shows it in a sheet.
    /// A card's own margin opens what the card draws, which is where a tap lands
    /// when it is not on a row: the list for a list card, the profile for the
    /// statistics card.
    private func openWidgetLink(_ url: URL) {
        guard url.scheme == "org.aniswift.ios" else { return }
        let parts = Array(url.pathComponents.dropFirst())
        switch url.host {
        case "list":
            guard let kind = parts.first.flatMap(Kind.init(rawValue:)) else { return }
            tab = kind.rawValue
            return
        case "profile":
            tab = "profile"
            return
        case "title":
            break
        default:
            return
        }
        guard parts.count >= 2, let kind = Kind(rawValue: parts[0]),
            let malID = Int(parts[1])
        else { return }
        Task {
            // The catalogue answers a title inside its `data` wrapper, and a
            // provider that answers the page bare is read as it stands: passing
            // the envelope to `Title` decoded nothing and the sheet never came.
            guard let body = try? await store.api.catalog(
                "\(kind.rawValue)/\(malID)", [], refresh: false)
            else {
                store.message = "The title could not be opened."
                return
            }
            let fields: Fields = body.read("data") ?? body
            guard let title = Title(fields, kind: kind) else {
                store.message = "The title could not be opened."
                return
            }
            linkedTitle = LinkedTitle(title: title)
        }
    }

    /// Locks on launch, and after the timer runs out in the background. Both
    /// the switch and the timer are read from the settings, so a change there
    /// reaches the next launch and the next background.
    private func updateLock(for phase: ScenePhase) {
        switch phase {
        case .background:
            guard lockEnabled else { return }
            leftAt = .now
            if lockDelay == 0 { locked = true }
        case .active:
            let away = leftAt
            leftAt = nil
            guard lockEnabled, !locked, let away else { return }
            if Date().timeIntervalSince(away) >= TimeInterval(lockDelay) { locked = true }
        default:
            break
        }
    }

    @ViewBuilder
    private var rootTabs: some View {
        // The `Tab` API is iOS 18 and names a tab's label, symbol and value in
        // one declaration; only the minimize behaviour inside it is iOS 26, so
        // that one is a modifier of its own instead of a second branch around
        // the whole tab root. iOS 17 keeps `tabItem`.
        if #available(iOS 18.0, *) {
            TabView(selection: $tab) {
                Tab("Anime", systemImage: "tv", value: "anime") {
                    stack { ListsScreen(kind: .anime) }
                }
                Tab("Manga", systemImage: "books.vertical", value: "manga") {
                    stack { ListsScreen(kind: .manga) }
                }
                Tab("Discover", systemImage: "safari", value: "discover") {
                    stack { DiscoverScreen() }
                }
                Tab("Feed", systemImage: "person.2", value: "feed") {
                    stack { FriendsScreen() }
                }
                Tab("Profile", systemImage: "person.crop.circle", value: "profile") {
                    stack { AccountScreen() }
                }
            }
            .modifier(LedgerTabBarMinimization(behavior: tabBarBehavior))
            .modifier(LedgerSidebarTabs())
            .background { tabShortcuts }
        } else {
            TabView(selection: $tab) {
                stack { ListsScreen(kind: .anime) }
                    .tabItem { Label("Anime", systemImage: "tv") }
                    .tag("anime")
                stack { ListsScreen(kind: .manga) }
                    .tabItem { Label("Manga", systemImage: "books.vertical") }
                    .tag("manga")
                stack { DiscoverScreen() }
                    .tabItem { Label("Discover", systemImage: "safari") }
                    .tag("discover")
                stack { FriendsScreen() }
                    .tabItem { Label("Feed", systemImage: "person.2") }
                    .tag("feed")
                stack { AccountScreen() }
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                    .tag("profile")
            }
            .modifier(LedgerSidebarTabs())
            .background { tabShortcuts }
        }
    }

    /// Command-1 through Command-5 choose a tab from a hardware keyboard, in the
    /// order the bar draws them. The buttons are hidden because the tab bar
    /// already names every tab: a shortcut belongs to a control, and this is the
    /// tab bar's own action.
    private var tabShortcuts: some View {
        ForEach(Array(Self.tabOrder.enumerated()), id: \.element) { index, value in
            Button(value) { tab = value }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .hidden()
        }
        .accessibilityHidden(true)
    }

    private func stack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content().ledgerDestinations(store: store)
        }
    }
}

/// The pages every stack in the app opens by value: the tab stacks register
/// them, and so does the sheet a news article's link opens, so a page pushed
/// from a sheet opens the same page a row would, and the pages it opens in
/// turn keep the same destinations.
extension View {
    func ledgerDestinations(store: Store) -> some View {
        navigationDestination(for: Title.self) { TitleScreen(title: $0) }
            .navigationDestination(for: Friend.self) { FriendProfileScreen(friend: $0) }
            .navigationDestination(for: CharacterReference.self) { CharacterScreen(character: $0) }
            .navigationDestination(for: PersonReference.self) { PersonScreen(person: $0) }
            .navigationDestination(for: CatalogFacet.self) { CatalogFacetScreen(facet: $0) }
            .navigationDestination(for: CompanyRoute.self) { CompanyScreen(route: $0) }
            .navigationDestination(for: MagazineRoute.self) { MagazineScreen(route: $0) }
            .navigationDestination(for: CompaniesRoute.self) { _ in CompaniesScreen() }
            .navigationDestination(for: MagazinesRoute.self) { _ in MagazinesScreen() }
            .navigationDestination(for: StackRoute.self) { StackScreen(stack: $0.stack) }
            .navigationDestination(for: TitleStacksRoute.self) { route in
                TitleStacksScreen(
                    title: route.title, firstPage: Page(items: route.stacks, more: route.more))
            }
            .navigationDestination(for: TitleCollectionRoute.self) { TitleCollectionScreen(route: $0) }
            .navigationDestination(for: CharactersRoute.self) { CharactersScreen(members: $0.members) }
            .navigationDestination(for: TitleReviewsRoute.self) { route in
                TitleReviewsScreen(
                    title: route.title,
                    firstPage: route.reviews.map { Page(items: $0, more: route.more) })
            }
            .navigationDestination(for: TitleReviewRoute.self) {
                TitleReviewReader(title: $0.title, review: $0.review)
            }
            .navigationDestination(for: FriendMediaRoute.self) {
                FriendMediaListScreen(friend: $0.friend, kind: $0.kind)
            }
            .navigationDestination(for: NewsArticleRoute.self) {
                NewsArticleScreen(item: $0.item)
            }
            .navigationDestination(for: CatalogBrowserRoute.self) { _ in CatalogBrowser() }
            .navigationDestination(for: CatalogResultsRoute.self) { route in
                PosterResults(name: route.name, shelf: route.shelf, query: route.query, kind: route.kind)
                    .navigationTitle(route.name)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(for: CustomListsRoute.self) { _ in
                List(store.organization.lists) { collection in
                    NavigationLink(value: CustomListRoute(list: collection)) {
                        LabeledContent(collection.name, value: collection.titles.count.formatted())
                    }
                    .listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
                .background(Palette.background)
                .navigationTitle("Custom Lists")
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(for: CustomListRoute.self) { route in
                List(route.list.titles) { title in
                    NavigationLink(value: title) { TitleRow(title: title, note: title.kind.label) }
                        .listRowBackground(Color.clear)
                }
                .overlay {
                    if route.list.titles.isEmpty {
                        LedgerEmpty(title: "No titles in this list", symbol: "list.bullet")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Palette.background)
                .navigationTitle(route.list.name)
                .navigationBarTitleDisplayMode(.inline)
            }
    }
}

/// The app's lock: the page is covered until Face ID, Touch ID or the device
/// passcode answers. It asks as it appears, so opening the app is one prompt
/// rather than a prompt and a tap, and the policy allows any of the three so a
/// device without a biometric still unlocks.
private struct LockScreen: View {
    let unlock: () -> Void
    @State private var asking = false
    @State private var message: String?

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Aniswift is locked")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Unlock") { Task { await ask() } }
                    .ledgerGlassButton()
                    .disabled(asking)
                    .accessibilityHint("Asks for Face ID, Touch ID or your passcode")
            }
            .padding(LedgerLayout.inset)
            .frame(maxWidth: 420)
        }
        .task { await ask() }
    }

    private func ask() async {
        guard !asking else { return }
        asking = true
        defer { asking = false }
        let context = LAContext()
        var failure: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &failure) else {
            message = "Set a passcode on this device, then open Aniswift again."
            return
        }
        do {
            let answered = try await context.evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: "Unlock Aniswift")
            guard answered else { return }
            message = nil
            unlock()
        } catch {
            guard !Task.isCancelled else { return }
            message = "Aniswift is locked. Unlock to read your lists."
        }
    }
}

/// A quiet placeholder block for content that has not arrived yet, so a screen
/// can be drawn once instead of assembling itself in front of the reader. Its
/// fill is the skeleton's own token, which reads on the canvas and on a card
/// alike, and it breathes between 70% and its full strength, at rest under
/// Reduce Motion.
struct SkeletonBlock: View {
    var height: CGFloat = 14
    var width: CGFloat?
    var radius: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Palette.skeleton.opacity(pulse ? 1 : 0.7))
            .frame(width: width, height: height)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
            .accessibilityHidden(true)
    }
}

/// The row a page draws while it reads its next page: the same blocks the
/// first-load skeletons draw, in one row, so a next page paints a shape instead
/// of a spinner.
struct SkeletonLoadRow: View {
    let label: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            SkeletonBlock(height: 116, width: 80, radius: LedgerLayout.rowRadius)
            VStack(alignment: .leading, spacing: 5) {
                SkeletonBlock(height: 17, width: 190)
                SkeletonBlock(height: 14, width: 100)
                SkeletonBlock(height: 13, width: 56)
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// The skeleton of a `TitleRow`: the 40-point thumbnail and the three lines a
/// friend's list draws — the name, the status and its progress, and the score.
/// A friend's list is read as `TitleRow`s rather than as the list tab's larger
/// rows, so its loading rows take this shape instead of `SkeletonLoadRow`'s.
struct TitleRowSkeleton: View {
    var showsScore = true

    var body: some View {
        HStack(spacing: 12) {
            SkeletonBlock(height: 56, width: 40, radius: LedgerLayout.rowRadius)
            VStack(alignment: .leading, spacing: 4) {
                SkeletonBlock(height: 15, width: 170)
                SkeletonBlock(height: 12, width: 110)
                if showsScore { SkeletonBlock(height: 12, width: 36) }
            }
            Spacer(minLength: 0)
        }
    }
}

/// A shelf of friends before its list is read: the heading and the round
/// portraits a friends rail draws, each with the name line under it. The
/// Profile's shelf and a friend's own Friends rail share it.
struct FriendsRailSkeleton: View {
    let avatarSize: CGFloat
    let tileWidth: CGFloat
    var count = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SkeletonBlock(height: 17, width: 64)
            HStack(spacing: 14) {
                ForEach(0..<count, id: \.self) { _ in
                    VStack(spacing: 8) {
                        SkeletonBlock(height: avatarSize, width: avatarSize, radius: avatarSize / 2)
                        SkeletonBlock(height: 12, width: tileWidth * 0.62)
                    }
                    .frame(width: tileWidth)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, LedgerLayout.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading friends")
    }
}

/// A link to a service whose own app can answer it. The app is tried first, and
/// the page opens when nothing handles it, so a reader without the app installed
/// gets the website instead of an error. The bundle's URL scheme needs no entry in
/// `LSApplicationQueriesSchemes`, because `open` reports whether it was handled.
@MainActor
enum SocialLinks {
    /// Each service's hosts, and the scheme that opens a profile there.
    private static let services: [(hosts: [String], scheme: String)] = [
        (["twitter.com", "x.com"], "twitter://user?screen_name="),
        (["instagram.com"], "instagram://user?username="),
        (["facebook.com", "fb.com"], "fb://profile/"),
    ]
    /// A path that is not a profile, so its page opens rather than an app screen.
    private static let otherPages: Set<String> = [
        "i", "intent", "share", "home", "accounts", "p", "reel", "reels", "explore", "stories", "watch",
        "groups", "events", "marketplace",
    ]

    static func isSocial(_ host: String) -> Bool {
        let name = host.lowercased()
        return services.contains { service in
            service.hosts.contains { name == $0 || name.hasSuffix(".\($0)") }
        }
    }

    static func open(_ url: URL) {
        guard let app = app(for: url) else {
            UIApplication.shared.open(url)
            return
        }
        UIApplication.shared.open(app, options: [:]) { opened in
            guard !opened else { return }
            UIApplication.shared.open(url)
        }
    }

    private static func app(for url: URL) -> URL? {
        guard let host = url.host()?.lowercased(),
            let service = services.first(where: { service in
                service.hosts.contains { host == $0 || host.hasSuffix(".\($0)") }
            }),
            let handle = handle(in: url)
        else { return nil }
        return URL(string: service.scheme + handle)
    }

    /// The handle a profile link names: `x.com/<handle>`,
    /// `instagram.com/<handle>` or a `screen_name` query. A link to anything
    /// else, a post or a page of the site rather than a person, opens as it is.
    private static func handle(in url: URL) -> String? {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        if let name = query?.first(where: { $0.name == "screen_name" || $0.name == "username" })?.value,
            !name.isEmpty
        {
            return name
        }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let first = parts.first, !first.contains("."), !otherPages.contains(first.lowercased()) else {
            return nil
        }
        return first.hasPrefix("@") ? String(first.dropFirst()) : first
    }
}

enum Palette {
    /// A token whose colour follows the appearance: the light value on a light
    /// canvas and the dark one on the black. A view states the token, so the
    /// canvas decides what it is.
    static func adaptive(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    static let background = adaptive(.white, .black)
    /// The fill of every container — a card, a panel, a settings row: the
    /// system's own colour for content layered on the main background, the
    /// grey-black iOS puts a card on the black canvas and the pale grey it puts
    /// one on the white, so a container is a system surface in both appearances
    /// and follows Increase Contrast.
    static let surface = Color(uiColor: .secondarySystemBackground)
    static let sheet = adaptive(UIColor(white: 0.97, alpha: 1), UIColor(white: 0.08, alpha: 1))
    /// The hairline around posters, capsules and dividers. Both values clear
    /// the 3:1 non-text floor against the canvas and a surface above it: 34%
    /// white on the black, 42% black on the white.
    static let hairline = adaptive(UIColor(white: 0, alpha: 0.42), UIColor(white: 1, alpha: 0.34))
    /// The edge of an active or selected control, one step above `hairline`:
    /// about 4.5:1 against a surface in either appearance, so a chosen chip or
    /// a focused control keeps its boundary on every surface it sits on.
    static let border = adaptive(UIColor(white: 0, alpha: 0.56), UIColor(white: 1, alpha: 0.46))
    /// The fill behind a chip or a status pill. A fill carries no boundary, so
    /// it stays softer than a hairline.
    static let fill = adaptive(UIColor(white: 0, alpha: 0.08), UIColor(white: 1, alpha: 0.12))
    /// The fill of a loading block. A skeleton sits on a card as often as on
    /// the canvas itself, so its value clears the card's fill as well: 22% white
    /// on the black reads on a card's grey, 13% black on the white reads on a
    /// card's white.
    static let skeleton = adaptive(UIColor(white: 0, alpha: 0.13), UIColor(white: 1, alpha: 0.22))
    /// The two states of an airing row: amber while an episode that already
    /// aired is unwatched, green once the reader has caught up with the run.
    /// Both are text, so each value clears 4.5:1 on its canvas.
    static let airingBehind = adaptive(
        UIColor(red: 0.62, green: 0.40, blue: 0, alpha: 1),
        UIColor(red: 0.97, green: 0.82, blue: 0.42, alpha: 1))
    static let airingCaughtUp = adaptive(
        UIColor(red: 0.09, green: 0.45, blue: 0.20, alpha: 1),
        UIColor(red: 0.45, green: 0.85, blue: 0.55, alpha: 1))
    /// The green a list row's swipe wears when it adds an episode or a chapter.
    /// It is the one control that used to state its colour as a value of its own.
    static let progress = adaptive(
        UIColor(red: 0.03, green: 0.45, blue: 0.10, alpha: 1),
        UIColor(red: 0.03, green: 0.57, blue: 0.08, alpha: 1))
}

enum LedgerLayout {
    static let detailPosterWidth: CGFloat = 108
    static let posterRatio: CGFloat = 0.685
    static let inset: CGFloat = 20
    static let gap: CGFloat = 12
    static let sectionGap: CGFloat = 28
    static let posterWidth: CGFloat = 116
    static let posterRadius: CGFloat = 8
    /// The corners a row's thumbnail and a chip share.
    static let rowRadius: CGFloat = 7
    /// The corners a panel, a shelf card and a preview share.
    static let panelRadius: CGFloat = 12
}

extension Double {
    /// A decimal the way the app writes it: a period before the decimals and a
    /// comma between thousands, whatever the device's locale. The app's copy is
    /// English throughout, and on a keyboard that writes "8,40" a score reads as
    /// two numbers rather than one.
    func ledgerDecimal(_ fractionDigits: ClosedRange<Int>) -> String {
        formatted(.number.precision(.fractionLength(fractionDigits)).locale(Locale(identifier: "en_US")))
    }
}

/// One horizontal shelf for every carousel, so card width, gutters and snapping
/// stay consistent instead of each screen rolling its own scroll view.
struct LedgerShelf<Content: View>: View {
    var spacing: CGFloat = LedgerLayout.gap
    var inset: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) {
                content
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, inset, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

struct LedgerSectionTitle: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The one control for "see everything in this section". A shelf link on a title
/// page, on Discover and on Profile read the same instead of a grey pill in one
/// place, a bare chevron in another and a caption in a third.
struct LedgerViewAll: View {
    let section: String

    var body: some View {
        HStack(spacing: 3) {
            Text("View All").font(.subheadline)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("View all \(section.lowercased())")
    }
}

/// Shown while a screen keeps a saved snapshot on screen because the public
/// data provider failed or served a stale copy.
struct SavedDataNote: View {
    let savedAt: Date?
    var message: String? = nil
    var isBusy = false
    var retry: (() async -> Void)? = nil

    /// One formatter for every note: building one per body pass is the cost this
    /// row pays for a relative date.
    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    private var text: String {
        var parts = ["Showing saved data"]
        if let message, !message.isEmpty { parts.append(message) }
        if let savedAt {
            // A note names the day it was saved rather than how long ago: "a week
            // ago" made the reader work out the date, and the page has the room
            // for one.
            parts.append("Updated \(savedAt.formatted(date: .abbreviated, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                Text(text)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if let retry {
                Button("Retry") { Task { await retry() } }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    // A footnote is shorter than a touch target, so the control
                    // keeps the 44 points every other button on the page has.
                    .frame(minHeight: 44)
                    .disabled(isBusy)
            }
        }
        .ledgerNoticePanel()
    }
}

/// A failure a screen can recover from: what could not be loaded, and the one
/// control that asks again. It wears the same notice panel as `SavedDataNote`,
/// so the two conditions a screen reports — a copy kept while the provider is
/// down, and a request that failed — read as one family instead of a grey
/// sentence floating above a pill.
struct LedgerProblem: View {
    let message: String
    var retryLabel = "Retry"
    var isBusy = false
    var retry: (() async -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                Text(message)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if let retry {
                Button(retryLabel) { Task { await retry() } }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .disabled(isBusy)
            }
        }
        .ledgerNoticePanel()
    }
}

/// A failure the whole app reports, where the reader still is: the same sentence
/// in the same notice panel every screen uses, at the bottom edge, with the one
/// control that clears it. A dialog stopped the page for a failure the reader
/// could keep working through.
struct LedgerFailureBar: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                Text(message)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button("Dismiss", action: dismiss)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        }
        .ledgerNoticePanel()
    }
}

extension View {
    /// The app's primary action: an accent-tinted capsule in the shape the
    /// system's prominent button draws, with the label in the shade the accent's
    /// fill asks for, so it reads at every accent and in both appearances.
    func ledgerProminentButton() -> some View {
        buttonStyle(LedgerPrimaryButtonStyle())
    }

    @ViewBuilder
    func ledgerGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    func ledgerGlassBadge() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.ultraThinMaterial, in: .capsule)
        }
    }

    /// A round glass control the size of a navigation bar button, for one that
    /// floats over a picture rather than sitting in a bar. It is drawn like the
    /// system's back button, so a glyph on it stays white instead of taking the
    /// accent the bar's other buttons wear.
    @ViewBuilder
    func ledgerGlassCircle() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .circle)
        } else {
            background(.ultraThinMaterial, in: .circle)
                .overlay {
                    Circle().strokeBorder(Palette.border).allowsHitTesting(false)
                }
        }
    }

    /// A small control that floats over a page: a status button on a title
    /// page or a facet chip. Native glass on iOS 26, the ledger's material and
    /// hairline below it, with no layout change between the two.
    @ViewBuilder
    func ledgerControlGlass(capsule: Bool = false) -> some View {
        modifier(LedgerControlGlass(capsule: capsule))
    }

    /// A switch keeps the platform's own track colour whatever the accent is.
    /// A switch is drawn as one track with a white knob, so the White accent
    /// under a white knob left a blank capsule with no shape to read, and any
    /// other accent moved every switch away from what iOS draws elsewhere. The
    /// accent stays the colour of the app's own controls.
    func ledgerSwitch() -> some View {
        tint(Color(uiColor: .systemGreen))
    }
}

/// A small floating control's surface, shared by the title page's status
/// buttons and facet chips. One shape per use keeps their edges in step.
struct LedgerControlGlass: ViewModifier {
    var capsule = false
    private var radius: CGFloat { capsule ? 100 : LedgerLayout.panelRadius }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if capsule {
                content.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content.glassEffect(.regular.interactive(), in: .rect(cornerRadius: radius))
            }
        } else {
            content
                .background(Palette.surface, in: .rect(cornerRadius: radius))
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Palette.hairline)
                        .allowsHitTesting(false)
                }
        }
    }
}

extension View {
/// Every container in the app is the system's own card: on iOS 26 the system's
/// Liquid Glass draws the surface, so a card carries the same translucency,
/// rim and response to what sits behind it as the bars and buttons around it;
/// on iOS 17 through 25 the same container is `Palette.surface` — the system
/// colour for content layered on the main background — with the same corners
/// and no outline, so a card sets itself apart from the page by its fill alone,
/// the way a system card does.
@ViewBuilder
func ledgerPanel(radius: CGFloat = LedgerLayout.panelRadius) -> some View {
    if #available(iOS 26.0, *) {
        glassEffect(.regular, in: .rect(cornerRadius: radius))
    } else {
        background(Palette.surface, in: .rect(cornerRadius: radius))
    }
}

/// A card that holds a list of rows to read, or a group holding glass chips
/// that would then sit on glass: the same native container as every panel.
func ledgerFlatPanel(radius: CGFloat = LedgerLayout.panelRadius) -> some View {
    ledgerPanel(radius: radius)
}

/// The Profile's two cards: the same native container as every other panel.
func ledgerHeroPanel(radius: CGFloat = LedgerLayout.panelRadius) -> some View {
    ledgerPanel(radius: radius)
}

/// The panel behind a notice: the copy a screen keeps while the provider is
/// down, or a section that could not be loaded. It is the app's one panel,
/// so a notice and a card are the same surface instead of a flat fill set
/// against a material.
func ledgerNoticePanel() -> some View {
    padding(.horizontal, 12)
        .padding(.vertical, 10)
        .ledgerPanel()
}
}

/// The app's primary action: an accent-tinted capsule shaped like the system's
/// prominent button. The accent darkens on the light canvas and lightens on the
/// dark one, so the label is white in the light appearance and black in the
/// dark one, and it reads at every accent.
private struct LedgerPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingKey.accent) private var accent = AccentChoice.white.rawValue

    private var accentColor: Color {
        (AccentChoice(rawValue: accent) ?? .white).color
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? Palette.adaptive(.white, .black) : Color.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(isEnabled ? accentColor : Palette.fill, in: .capsule)
            // The press answers as soon as the finger lands, in the same
            // short ease the tiles use, and not at all under Reduce Motion.
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A shelf tile that answers a touch: a small scale and a dim, without moving
/// anything around it, and no motion at all under Reduce Motion. A tile in a
/// scroll view used to give no sign that it had been pressed.
struct LedgerTileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Art: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    let url: URL?
    var symbol = "film"
    /// Called once the picture cannot be loaded, so the row that owns it can ask
    /// for the title's current copy: a poster a bundled payload carried can be
    /// a URL that no longer answers while the title itself is fine.
    var onFailure: (() -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            KFImage.url(url)
                .placeholder { placeholder }
                .onFailureView { failurePlaceholder }
                .cancelOnDisappear(true)
                .setProcessor(processor(proxy.size))
                .fade(duration: reduceMotion ? 0 : 0.18)
                .resizable()
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .accessibilityHidden(true)
    }

    /// The state a picture that could not be loaded leaves behind. It says so to
    /// the row on the one frame it appears, and the row resolves the title once.
    private var failurePlaceholder: some View {
        placeholder.task { onFailure?() }
    }

    /// Decode to the size the image is drawn at: a full poster is several times
    /// larger than a tile and costs memory on every row. Before the first layout
    /// pass reports a real size, fall back to the unprocessed image.
    private func processor(_ size: CGSize) -> ImageProcessor {
        let scale = max(displayScale, 1)
        let pixels = CGSize(
            width: (size.width * scale).rounded(.up),
            height: (size.height * scale).rounded(.up))
        guard pixels.width >= 16, pixels.height >= 16 else { return DefaultImageProcessor.default }
        return DownsamplingImageProcessor(size: pixels)
    }

    private var placeholder: some View {
        ZStack {
            Palette.surface
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// Warms the posters a scrolling list is about to show. Keyed on the ids of the
    /// first rows, so a refresh that swaps rows without changing the count still
    /// prefetches the new art.
    func prefetchingPosters<T: Identifiable>(
        _ items: [T], limit: Int = 30,
        url: (T) -> URL?
    ) -> some View {
        let upcoming = Array(items.prefix(limit))
        let ids = upcoming.map { "\($0.id)" }
        let urls = upcoming.compactMap(url)
        return task(id: ids) {
            guard !urls.isEmpty else { return }
            ImagePrefetcher(urls: urls).start()
        }
    }
}

struct PreferredTitle<Content: View>: View {
    @Environment(Store.self) private var store
    @AppStorage(SettingKey.titleLanguage) private var titleLanguage = TitleLanguage.english.rawValue
    let title: Title
    var loadMissingImage = false
    /// Read titles always render a real name. A view that has nothing to show
    /// until the lookup resolves (a poster tile) can keep the placeholder.
    var showsLoadingTitle = true
    /// A name the page resolved in a batch, so a row in a long list costs no
    /// detail request of its own.
    var knownName: String? = nil
    /// Whether that batch asked for this title too, so a name it did not return
    /// means there is no English title rather than one worth another request.
    var nameSettled = false
    /// A poster that failed to load is repaired once, by asking the API for the
    /// title's current copy: a bundled relation can carry a URL that no longer
    /// answers while the title it names is fine.
    var repairsMissingPoster = false
    @ViewBuilder var content: (Title, String) -> Content
    @State private var resolved: Title?
    @State private var attemptedID: String?
    @State private var repairedPoster = false

    private var current: Title {
        let saved = store.entries[title.kind]?[title.id]?.title
        return title.fillingTitleAndImage(from: saved)
            .fillingTitleAndImage(from: resolved ?? store.api.cachedTitle(title))
    }

    var body: some View {
        let item = current
        // The lookup fills the English name, so only an English preference waits
        // for it or takes its answer: a Romaji or Japanese preference already
        // has the name it shows on a sparse row.
        let wantsEnglish = titleLanguage == TitleLanguage.english.rawValue
        let waiting =
            wantsEnglish && !nameSettled && item.needsTitleLookup && attemptedID != title.id
            && !store.api.isNameResolved(title)
        // A sparse row still carries its own titles, so a reader that opts out of
        // the placeholder always has something real to show.
        let name =
            (wantsEnglish ? knownName : nil)
            ?? (waiting && showsLoadingTitle ? "Loading title…" : item.displayName(for: titleLanguage))
        let request = PreferredLookup(id: title.id, poster: repairsMissingPoster)
        content(item, name)
            .task(id: request) {
                // A settled name still leaves the poster to fetch, so either one
                // can justify the lookup, and a poster that failed to download
                // is worth one ask of its own. A title that answered with no
                // poster at all is not asked twice.
                let needsName =
                    wantsEnglish && item.needsTitleLookup && !nameSettled
                    && !store.api.isNameResolved(title) && attemptedID != title.id
                let needsPoster =
                    loadMissingImage
                    && (item.image == nil
                        ? attemptedID != title.id
                        : repairsMissingPoster && !repairedPoster)
                guard needsName || needsPoster else { return }
                if needsPoster, item.image != nil { repairedPoster = true }
                let result = await store.api.resolveTitle(title)
                if !Task.isCancelled {
                    resolved = result
                    attemptedID = title.id
                }
            }
    }
}

/// What a row is still waiting on: its name, and whether its poster failed to
/// load. The row re-asks only when one of those changes, and never because its
/// own repair moved, which would cancel the repair it just started.
private struct PreferredLookup: Hashable {
    let id: String
    let poster: Bool
}

struct PosterArt: View {
    let url: URL?
    let symbol: String
    var width: CGFloat?
    var onFailure: (() -> Void)? = nil

    var body: some View {
        if let width {
            Art(url: url, symbol: symbol, onFailure: onFailure)
                .frame(width: width, height: width / LedgerLayout.posterRatio)
        } else {
            Art(url: url, symbol: symbol, onFailure: onFailure)
                .aspectRatio(LedgerLayout.posterRatio, contentMode: .fit)
        }
    }
}

struct CoverTile: View {
    @Environment(Store.self) private var store
    let title: Title
    var showsScore = true
    var loadMissingImage = false
    var reservesCaptionSpace = true
    var posterWidth: CGFloat?
    /// Whether a poster that failed to download is asked for again, so a stale
    /// URL from a bundled payload does not leave the tile blank for good.
    @State private var posterFailed = false

    var body: some View {
        PreferredTitle(
            title: title, loadMissingImage: loadMissingImage, repairsMissingPoster: posterFailed
        ) { item, name in
            tile(item, name: name)
        }
    }

    private func tile(_ title: Title, name: String) -> some View {
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 6) {
                PosterArt(
                    url: title.image, symbol: title.kind == .anime ? "film" : "book", width: posterWidth,
                    onFailure: { posterFailed = true }
                )
                .clipShape(.rect(cornerRadius: LedgerLayout.posterRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: LedgerLayout.posterRadius, style: .continuous)
                        .strokeBorder(Palette.hairline).allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    if showsScore, let score = title.score, score > 0 {
                        Text(score.ledgerDecimal(2...2))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 5)
                            .ledgerGlassBadge().padding(6)
                            .accessibilityLabel("Score \(score.ledgerDecimal(2...2)) out of 10")
                    }
                }
                Text(name)
                    .font(reservesCaptionSpace ? .subheadline.weight(.medium) : .subheadline)
                    .lineLimit(2, reservesSpace: reservesCaptionSpace)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // One tile reads as one row: the poster, its name and its score
            // used to be three stops for VoiceOver.
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(LedgerTileButtonStyle())
        // A long press opens the tile's quick actions, the way a poster in a
        // shelf answers on iOS: progress, MyAnimeList and Share, over the poster.
        .contextMenu {
            if let saved = store.entries[title.kind]?[title.id] {
                if (title.total ?? 0) <= 0 || saved.progress < (title.total ?? 0) {
                    Button {
                        Task {
                            try? await store.change(
                                title,
                                ListChange(
                                    status: saved.status, progress: saved.progress + 1, rating: saved.rating))
                        }
                    } label: {
                        Label(title.kind == .anime ? "Add one episode" : "Add one chapter", systemImage: "plus")
                    }
                }
            } else if store.account != nil {
                Button {
                    Task {
                        try? await store.change(
                            title,
                            ListChange(
                                status: title.kind.statuses.first ?? "watching", progress: 0, rating: 0))
                    }
                } label: {
                    Label(title.kind == .anime ? "Start watching" : "Start reading", systemImage: "plus")
                }
            }
            Link(destination: title.malURL) {
                Label("Open on MyAnimeList", systemImage: "arrow.up.right")
            }
            ShareLink(item: title.malURL) { Label("Share", systemImage: "square.and.arrow.up") }
        } preview: {
            PosterArt(url: title.image, symbol: title.kind == .anime ? "film" : "book")
                .frame(width: 220)
                .clipShape(.rect(cornerRadius: LedgerLayout.panelRadius))
        }
    }
}

/// A page's "nothing here yet": what is missing, one line of why, and the step
/// out of it. It is the system's own empty view, so a reader who knows iOS
/// already knows the shape, and every page in the app states it the same way
/// instead of a hand-built block on some screens and this one on others.
struct LedgerEmpty<Actions: View>: View {
    let title: String
    let symbol: String
    var message: String? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            if let message { Text(message) }
        } actions: {
            actions
        }
        .frame(maxWidth: .infinity)
    }
}

extension LedgerEmpty where Actions == EmptyView {
    init(title: String, symbol: String, message: String? = nil) {
        self.init(title: title, symbol: symbol, message: message) { EmptyView() }
    }
}

struct Rail: View {
    let name: String
    let titles: [Title]
    var empty = "No titles available."
    /// The dupes are dropped once per page instead of on every body pass, so a
    /// scroll does not rebuild the set for each shelf it redraws.
    @State private var items: [Title]
    /// The poster follows Dynamic Type the way the names beside it do, and stops
    /// growing at the accessibility sizes so a shelf keeps its shape.
    @ScaledMetric(relativeTo: .subheadline) private var scaledPosterWidth: CGFloat = LedgerLayout.posterWidth

    private var posterWidth: CGFloat { min(scaledPosterWidth, LedgerLayout.posterWidth * 1.4) }

    init(name: String, titles: [Title], empty: String = "No titles available.") {
        self.name = name
        self.titles = titles
        self.empty = empty
        _items = State(initialValue: unique(titles))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LedgerSectionTitle(name).padding(.horizontal, LedgerLayout.inset)
            if items.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, LedgerLayout.inset)
            } else {
                LedgerShelf(inset: LedgerLayout.inset) {
                    ForEach(items) { title in
                        CoverTile(title: title, showsScore: false, posterWidth: posterWidth)
                            .frame(width: posterWidth)
                    }
                }
            }
        }
        .onChange(of: titles) { _, new in items = unique(new) }
    }
}

struct TitleRow: View {
    let title: Title
    let note: String
    /// The rating a person gave the title, drawn under its status the way the
    /// reader's own list draws theirs.
    var score: Int? = nil
    /// A row's thumbnail follows Dynamic Type with its labels.
    @ScaledMetric(relativeTo: .subheadline) private var posterWidth: CGFloat = 40

    private var posterHeight: CGFloat { posterWidth * 1.4 }

    var body: some View {
        PreferredTitle(title: title) { item, name in row(item, name: name) }
    }

    private func row(_ title: Title, name: String) -> some View {
        HStack(spacing: 12) {
            Art(url: title.image).frame(width: posterWidth, height: posterHeight)
                .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.subheadline.weight(.semibold))
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
                if let score, score > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill").font(.caption)
                            .accessibilityHidden(true)
                        Text(score.formatted()).monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Rated \(score) out of ten")
                }
            }
        }
    }
}

struct SignInButton: View {
    @Environment(Store.self) private var store
    @State private var working = false

    var body: some View {
        Button {
            // The client ID is the one the build ships: the app has no field for
            // it, so a build without one says so instead of asking for it.
            guard let clientID = store.api.configuredClientID else {
                store.message = "This build has no MyAnimeList client ID. Add one to Info.plist to sign in."
                return
            }
            signIn(clientID)
        } label: {
            if working { ProgressView() } else { Label("Sign in with MyAnimeList", systemImage: "person.crop.circle") }
        }
        .disabled(working)
        .ledgerProminentButton()
    }

    private func signIn(_ clientID: String) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let account = try await store.api.signIn(clientID: clientID)
                await store.connected(account)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            } catch { store.handle(error) }
        }
    }
}

struct AccountScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var loadingProfile = false
    @State private var profileUnavailable = false
    /// Whether the friends rail is still being read, so its shelf holds a
    /// skeleton until the list answers.
    @State private var loadingFriendsRail = false
    /// Every Profile toggle, read once and refreshed when Settings writes one.
    @State private var preferences = ProfilePreferences()

    var body: some View {
        content
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LedgerLayout.sectionGap) {
                if let account = store.account {
                    let profile = store.profile(for: account.name)
                    let status = store.profileStatus(for: account.name)
                    let hasSavedProfile = profile.stats != nil || profile.favorites != nil
                    let showsSkeleton =
                        !hasSavedProfile && !profileUnavailable && status?.isShowingSavedData != true
                    VStack(alignment: .leading, spacing: LedgerLayout.gap) {
                        if showsSkeleton {
                            ProfileSkeleton(showsName: false)
                        } else {
                            // The page's own title already says whose profile this is,
                            // so the card opens on the numbers instead of saying the
                            // name a second time in a smaller size.
                            ProfileStatsHeader(
                                image: account.image, stats: profile.stats?.value,
                                loadedAnime: store.lists[.anime, default: []].count,
                                loadedManga: store.lists[.manga, default: []].count,
                                showsDays: preferences.shows(ProfileSection.days))
                            if let status, status.isShowingSavedData, hasSavedProfile {
                                SavedDataNote(savedAt: status.savedAt, message: status.failure, isBusy: loadingProfile) {
                                    await loadProfile(refresh: true)
                                }
                                .padding(.horizontal, LedgerLayout.inset)
                            } else if profileUnavailable && !loadingProfile {
                                LedgerProblem(message: "Your public profile could not be loaded.") {
                                    await loadProfile(refresh: true)
                                }
                                .padding(.horizontal, LedgerLayout.inset)
                            }
                            // The numbers come before the social shelf: what the
                            // account has watched is the page's subject, and the
                            // friends rail is a door to somewhere else.
                            ProfileStatistics(
                                stats: profile.stats?.value,
                                showsAnime: preferences.shows(ProfileSection.animeStatistics),
                                showsManga: preferences.shows(ProfileSection.mangaStatistics))
                        }
                    }
                    if preferences.shows(ProfileSection.friends) { friendsShelf }
                    customListsLink
                    // A shelf with no favorites is left out of the stack
                    // rather than drawn empty: an EmptyView child still takes
                    // a section gap, which opened the gap under the friends.
                    ForEach(
                        Kind.allCases.filter { kind in
                            let section = kind == .anime ? ProfileSection.favoriteAnime : ProfileSection.favoriteManga
                            return preferences.shows(section) && !(store.malFavorites[kind] ?? []).isEmpty
                        }
                    ) { kind in
                        favoriteShelf(kind)
                    }
                    if preferences.shows(ProfileSection.favoriteCharacters) { favoriteCharactersShelf }
                    if preferences.shows(ProfileSection.favoritePeople) { favoritePeopleShelf }
                } else {
                    // Signed out, the page still has a subject: one panel that
                    // says what will appear here and the way in.
                    VStack(alignment: .leading, spacing: 14) {
                        if store.checking {
                            VStack(alignment: .leading, spacing: 12) {
                                SkeletonBlock(height: 14, width: 220)
                                SkeletonBlock(height: 14, width: 180)
                                SkeletonBlock(height: 44, width: 240, radius: 22)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Checking session")
                        } else {
                            Text("Your statistics, favorites and friends appear here once MyAnimeList is connected.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            SignInButton()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .ledgerPanel()
                    .padding(.horizontal, LedgerLayout.inset)
                }
            }.padding(.top, typeSize.isAccessibilitySize ? 18 : 8)
                .padding(.bottom, 18)
                .frame(maxWidth: 800).frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(store.account?.name ?? "Profile")
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if let name = store.account?.name,
                    let profile = publicURL("https://myanimelist.net/profile/\(name)")
                {
                    ShareLink(item: profile) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share MyAnimeList profile")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsScreen()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
        }
        .task(id: store.account?.id) {
            profileUnavailable = false
            await loadProfile()
        }
        .refreshable { await loadProfile(refresh: true) }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            preferences = ProfilePreferences()
        }
    }

    @ViewBuilder
    private var customListsLink: some View {
        if !store.organization.lists.isEmpty {
            NavigationLink(value: CustomListsRoute()) {
                Label("Custom Lists", systemImage: "list.bullet.rectangle")
            }
            .ledgerGlassButton()
            .padding(.horizontal, LedgerLayout.inset)
        }
    }

    @ViewBuilder
    private func favoriteShelf(_ kind: Kind) -> some View {
        if let titles = store.malFavorites[kind], !titles.isEmpty {
            PosterShelf(heading: "Favorite \(kind.rawValue)", titles: titles) {
                NavigationLink(
                    value: TitleCollectionRoute(
                        label: "Favorite \(kind.rawValue)", titles: unique(titles), showsScore: true)
                ) {
                    LedgerViewAll(section: "favorite \(kind.rawValue.lowercased())")
                }
            }
        }
    }

    /// A friend's portrait follows Dynamic Type with the name under it, and
    /// stops growing at the accessibility sizes so the row keeps its shape.
    @ScaledMetric(relativeTo: .footnote) private var scaledFriendAvatar: CGFloat = 72

    private var friendAvatarSize: CGFloat { min(scaledFriendAvatar, 72 * 1.4) }
    /// The portrait, plus the room a two-line handle needs beside it.
    private var friendTileWidth: CGFloat { friendAvatarSize + 28 }

    @ViewBuilder
    private var friendsShelf: some View {
        if !store.friends.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                LedgerSectionTitle("Friends").padding(.horizontal, LedgerLayout.inset)
                LedgerShelf(spacing: 14, inset: LedgerLayout.inset) {
                    ForEach(store.friends) { friend in
                        friendTile(friend)
                    }
                }
            }
        } else if loadingFriendsRail {
            FriendsRailSkeleton(avatarSize: friendAvatarSize, tileWidth: friendTileWidth)
        }
    }

    /// A friend reads as a person, not as a poster: a round portrait with the
    /// hairline the app gives artwork, and the handle under it at reading size,
    /// centred, so a long one wraps in the middle of its own tile instead of
    /// running off the end of the row. The handle takes the lines it needs and
    /// no reserved second line, so a shelf of short handles ends under the
    /// name rather than leaving a blank line before the next section.
    private func friendTile(_ friend: Friend) -> some View {
        NavigationLink(value: friend) {
            VStack(spacing: 8) {
                Art(url: friend.avatar, symbol: "person.fill")
                    .frame(width: friendAvatarSize, height: friendAvatarSize)
                    .clipShape(.circle)
                    .overlay {
                        Circle().strokeBorder(Palette.hairline).allowsHitTesting(false)
                    }
                Text(friend.name)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: friendTileWidth)
            }
            .frame(width: friendTileWidth)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Open \(friend.name)’s profile")
        }
        .buttonStyle(LedgerTileButtonStyle())
    }

    @ViewBuilder
    private var favoriteCharactersShelf: some View {
        let characters = store.malFavoriteCharacters
        if !characters.isEmpty {
            portraitShelf(
                "Favorite characters", items: characters, value: { $0 }, image: { $0.image }, name: { $0.name })
        }
    }

    @ViewBuilder
    private var favoritePeopleShelf: some View {
        let people = store.malFavoritePeople
        if !people.isEmpty {
            portraitShelf(
                "Favorite people", items: people, value: { $0 }, image: { $0.image }, name: { $0.name })
        }
    }

    /// A shelf of people — friends, favorite characters or favorite people —
    /// each opening its own page.
    private func portraitShelf<Item: Identifiable, Value: Hashable>(
        _ heading: String, items: [Item], value: @escaping (Item) -> Value,
        image: @escaping (Item) -> URL?, name: @escaping (Item) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LedgerSectionTitle(heading).padding(.horizontal, LedgerLayout.inset)
            LedgerShelf(spacing: LedgerLayout.gap, inset: LedgerLayout.inset) {
                ForEach(items) { item in
                    NavigationLink(value: value(item)) {
                        VStack(alignment: .leading, spacing: 6) {
                            Art(url: image(item), symbol: "person.fill")
                                .frame(width: 88, height: 88)
                                .clipShape(.rect(cornerRadius: LedgerLayout.posterRadius))
                            Text(name(item))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(width: 88)
                        .contentShape(Rectangle())
                    }
                    // A portrait answers a touch the way a poster does: the
                    // friends, favorite-character and favorite-people shelves
                    // gave no sign that they had been pressed.
                    .buttonStyle(LedgerTileButtonStyle())
                }
            }
        }
    }

    private func loadProfile(refresh: Bool = false) async {
        guard let user = store.account else {
            loadingProfile = false
            return
        }
        loadingProfile = true
        defer { if store.account?.id == user.id { loadingProfile = false } }
        // The friends rail reads the same list the feed uses, so it is asked for
        // only while that rail shows — beside the profile rather than before it,
        // so the page's numbers do not wait for the shelf.
        async let friends: Void = loadFriendsRail(user)
        let loaded = await store.loadProfile(user.name, refresh: refresh)
        _ = await friends
        guard !Task.isCancelled, store.account?.id == user.id else { return }
        profileUnavailable = !loaded
    }

    private func loadFriendsRail(_ user: Account) async {
        guard preferences.shows(ProfileSection.friends), store.friends.isEmpty else { return }
        loadingFriendsRail = true
        defer { if store.account?.id == user.id { loadingFriendsRail = false } }
        try? await store.fetchFriends(user)
    }
}

struct FriendProfileScreen: View {
    @Environment(Store.self) private var store
    let friend: Friend

    /// The same portrait and tile sizes the Profile shelf uses, so a person
    /// reads the same on either page.
    @ScaledMetric(relativeTo: .footnote) private var scaledFriendAvatar: CGFloat = 72
    private var friendAvatarSize: CGFloat { min(scaledFriendAvatar, 72 * 1.4) }
    private var friendTileWidth: CGFloat { friendAvatarSize + 28 }

    @State private var loading = true
    @State private var updates: [FriendUpdate]?
    @State private var updatesUnavailable = false
    @State private var updatesAreSaved = false
    @State private var loadingUpdates = false
    @State private var friendFriends: [Friend]?
    @State private var loadingFriends = false
    /// Whether a long list of recent updates is drawn whole rather than its
    /// first few rows, so the friend's favorites below stay in reach.
    @State private var updatesExpanded = false

    /// The rows a friend's recent updates draw before Show more.
    private static let updatesPreview = 5

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LedgerLayout.sectionGap) {
                let profile = store.profile(for: friend.name)
                let status = store.profileStatus(for: friend.name)
                let hasSavedProfile = profile.stats != nil || profile.favorites != nil
                if loading, !hasSavedProfile {
                    ProfileSkeleton(spacing: LedgerLayout.sectionGap)
                } else {
                    ProfileStatsHeader(image: friend.avatar, stats: profile.stats?.value, name: friend.name)
                    if let status, status.isShowingSavedData, hasSavedProfile {
                        SavedDataNote(savedAt: status.savedAt, message: status.failure, isBusy: loading) {
                            await load(refresh: true)
                        }
                        .padding(.horizontal, LedgerLayout.inset)
                    } else if let failure = status?.failure, !hasSavedProfile, !loading {
                        // A profile with nothing kept still says why it could
                        // not be read and offers the read again, the way the
                        // reader's own Profile does.
                        LedgerProblem(message: failure) { await load(refresh: true) }
                            .padding(.horizontal, LedgerLayout.inset)
                    }
                    let listKinds = Kind.allCases.filter { profile.stats?.value.isListEmpty(for: $0) != true }
                    if !listKinds.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(listKinds) { kind in
                                NavigationLink(value: FriendMediaRoute(friend: friend, kind: kind)) {
                                    Label("\(kind.label) List", systemImage: kind == .anime ? "film" : "books.vertical")
                                        .frame(maxWidth: .infinity)
                                }
                                .ledgerGlassButton()
                            }
                        }
                        .padding(.horizontal, LedgerLayout.inset)
                    }
                    ProfileStatistics(stats: profile.stats?.value)
                }
                friendsSection
                recentUpdates
                ForEach(Kind.allCases.filter { !(profile.favorites?.value[$0] ?? []).isEmpty }) { kind in
                    if let titles = profile.favorites?.value[kind], !titles.isEmpty {
                        Rail(name: "Favorite \(kind.rawValue)", titles: titles)
                    }
                }
            }
            .padding(.vertical, 18)
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(friend.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .task { await loadUpdates() }
        .task { await loadFriendsList() }
        .refreshable {
            async let profile: Void = load(refresh: true)
            async let activity: Void = loadUpdates(refresh: true)
            async let people: Void = loadFriendsList(refresh: true)
            _ = await (profile, activity, people)
        }
    }

    /// The friend's own friends, each opening their profile. Only a public
    /// friends list is read, so this needs nothing of the other account. The
    /// rail holds a shelf of portraits while the list is read, the same shape
    /// the friends answer with.
    @ViewBuilder
    private var friendsSection: some View {
        if let friendFriends, !friendFriends.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                LedgerSectionTitle("Friends")
                LedgerShelf(spacing: 14, inset: 0) {
                    ForEach(friendFriends) { person in
                        NavigationLink(value: person) {
                            VStack(spacing: 8) {
                                Art(url: person.avatar, symbol: "person.fill")
                                    .frame(width: friendAvatarSize, height: friendAvatarSize)
                                    .clipShape(.circle)
                                    .overlay {
                                        Circle().strokeBorder(Palette.hairline)
                                            .allowsHitTesting(false)
                                    }
                                Text(person.name)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(width: friendTileWidth)
                            }
                            .frame(width: friendTileWidth)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Open \(person.name)’s profile")
                        }
                        .buttonStyle(LedgerTileButtonStyle())
                    }
                }
            }
            .padding(.horizontal, LedgerLayout.inset)
        } else if friendFriends == nil, loadingFriends {
            FriendsRailSkeleton(avatarSize: friendAvatarSize, tileWidth: friendTileWidth)
        }
    }

    private func loadFriendsList(refresh: Bool = false) async {
        guard !loadingFriends, refresh || friendFriends == nil else { return }
        loadingFriends = true
        defer { loadingFriends = false }
        // A failure keeps the people already drawn, so one answer that did not
        // land does not empty the rail.
        if let people = try? await store.friends(of: friend, refresh: refresh),
           !Task.isCancelled
        {
            friendFriends = people
        }
    }

    private var recentUpdates: some View {
        VStack(alignment: .leading, spacing: 12) {
            LedgerSectionTitle("Recent list updates")
            if let updates, !updates.isEmpty {
                if updatesAreSaved {
                    SavedDataNote(savedAt: nil, isBusy: loadingUpdates) {
                        await loadUpdates(refresh: true)
                    }
                }
                let shown = updatesExpanded ? updates : Array(updates.prefix(Self.updatesPreview))
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(shown) { update in
                        PreferredTitle(title: update.title) { title, name in
                            NavigationLink(value: title) {
                                HStack(spacing: 12) {
                                    Art(url: title.image, symbol: title.kind == .anime ? "film" : "book")
                                        .frame(width: 40, height: 56)
                                        .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(name).font(.subheadline.weight(.semibold))
                                        Text(update.activityDescription)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if !update.activityDetails.isEmpty {
                                            Text(update.activityDetails).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(LedgerTileButtonStyle())
                        }
                    }
                }
                if updates.count > Self.updatesPreview {
                    ShowAllButton(
                        title: updatesExpanded
                            ? "Show fewer" : "Show all \(updates.count) updates"
                    ) {
                        updatesExpanded.toggle()
                    }
                }
            } else if !updatesUnavailable {
                if updates == nil {
                    VStack(spacing: 10) {
                        ForEach(0..<3, id: \.self) { _ in
                            HStack(spacing: 12) {
                                SkeletonBlock(height: 56, width: 40, radius: LedgerLayout.rowRadius)
                                VStack(alignment: .leading, spacing: 4) {
                                    SkeletonBlock(height: 16, width: 170)
                                    SkeletonBlock(height: 12, width: 150)
                                    SkeletonBlock(height: 12, width: 96)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading recent updates")
                } else {
                    Text("No public list updates.").foregroundStyle(.secondary)
                }
            }

            if updatesUnavailable {
                LedgerProblem(message: "Recent updates are unavailable.", isBusy: loadingUpdates) {
                    await loadUpdates(refresh: true)
                }
            }
        }
        .padding(.horizontal, LedgerLayout.inset)
    }

    private func loadUpdates(refresh: Bool = false) async {
        guard !loadingUpdates, refresh || updates == nil else { return }
        loadingUpdates = true
        defer { loadingUpdates = false }
        do {
            let items = try await store.publicUpdates(friend, refresh: refresh)
            guard !Task.isCancelled else { return }
            let sorted = items.map { (item: $0, date: activityDate($0.date)) }
                .sorted { $0.date > $1.date }
            // The rows are Edge rows, so their names are resolved in a batch
            // before the recent updates are drawn.
            await store.resolveNames(in: items.map(\.title))
            guard !Task.isCancelled else { return }
            updates = unique(sorted.map(\.item))
            updatesAreSaved = false
            updatesUnavailable = false
        } catch {
            guard !Task.isCancelled else { return }
            if updates == nil {
                let saved = store.savedUpdates(for: friend)
                updates = saved.isEmpty ? nil : saved
            }
            updatesAreSaved = updates != nil
            updatesUnavailable = updates == nil
        }
    }

    private func load(refresh: Bool = false) async {
        loading = true
        defer { loading = false }
        // The page draws what the profile carries, so the outcome is only what
        // the page is told to wait for; there is no panel left to raise.
        _ = await store.loadProfile(friend.name, refresh: refresh)
    }
}

private struct FriendMediaListScreen: View {
    @Environment(Store.self) private var store
    let friend: Friend
    let kind: Kind

    @State private var entries: [FriendUpdate] = []
    @State private var nextPage: Int? = 1
    @State private var listTotal: Int?
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var isPrivate = false

    @State private var collapsed: Set<String>
    @State private var query = ""
    private let unknownStatus = "other"
    /// Pages asked for in one batch, so a long list arrives in a few requests
    /// instead of one per scroll to its last row.
    private static let pagesPerBatch = 4

    init(friend: Friend, kind: Kind) {
        self.friend = friend
        self.kind = kind
        _collapsed = State(initialValue: Set(kind.statuses.dropFirst().dropLast()))
    }

    var body: some View {
        List {
            if !entries.isEmpty {
                statusGroups
                // The note waits for the last page: a search that matches
                // nothing in a list still being read would be a lie for the
                // moment the next page holds the match.
                if noSearchMatches, nextPage == nil { noMatches }
            }

            if let errorMessage {
                // A private list cannot be asked again, so its notice names the
                // failure without offering a control that would fail too.
                let retry: (() async -> Void)? = isPrivate ? nil : { await load() }
                LedgerProblem(message: errorMessage, retry: retry)
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
            } else if nextPage != nil {
                VStack(alignment: .leading, spacing: 10) {
                    // The rows are `TitleRow`s, so the placeholders are their
                    // shape: a 40-point thumbnail and the name, status and
                    // score lines beside it.
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(0..<5, id: \.self) { _ in TitleRowSkeleton() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading \(kind.rawValue) list")
                    if let listTotal, entries.count < listTotal {
                        Text("\(entries.count) of \(listTotal) titles")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else if entries.isEmpty {
                LedgerEmpty(
                    title: "No \(kind.rawValue) in this list",
                    symbol: kind == .anime ? "film" : "books.vertical",
                    message: "This list is empty on MyAnimeList."
                )
                .padding(.vertical, 28)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("\(friend.name)’s \(kind.label) List")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
        .scrollDismissesKeyboard(.interactively)
        .task { await load() }
        .refreshable { await load(refresh: true) }
    }

    private var statusGroups: some View {
        let groups = Dictionary(grouping: entries, by: groupKey)
        let statuses = groups[unknownStatus] == nil ? kind.statuses : kind.statuses + [unknownStatus]
        let searching = !searchTerm.isEmpty
        return ForEach(statuses, id: \.self) { status in
            let group = (groups[status] ?? []).filter { matchesSearch($0.title) }
            if !searching || !group.isEmpty {
                // A search opens every group: a match under a shut heading is a
                // match the reader cannot see.
                let expanded = searching || !collapsed.contains(status)
                ListStatusHeader(
                    title: statusLabel(status), count: group.count,
                    expanded: expanded, partial: nextPage != nil && !searching,
                    isInteractive: !searching
                ) {
                    if expanded { collapsed.insert(status) } else { collapsed.remove(status) }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if expanded {
                    ForEach(group) { entry in entryRow(entry) }
                }
            }
        }
    }

    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var noSearchMatches: Bool {
        !searchTerm.isEmpty && !entries.contains { matchesSearch($0.title) }
    }

    /// A search finds a row by any of the names it can be shown under — the one
    /// the list carries, the romaji and Japanese names behind it and the English
    /// name resolved for it — so a title matches whatever name is typed.
    private func matchesSearch(_ title: Title) -> Bool {
        let term = searchTerm
        guard !term.isEmpty else { return true }
        let named = store.named(title)
        return title.name.localizedCaseInsensitiveContains(term)
            || title.original.localizedCaseInsensitiveContains(term)
            || (title.japaneseName?.localizedCaseInsensitiveContains(term) ?? false)
            || named.name.localizedCaseInsensitiveContains(term)
            || (named.englishName?.localizedCaseInsensitiveContains(term) ?? false)
    }

    /// A search that matches nothing says so, and offers the way back out.
    private var noMatches: some View {
        LedgerEmpty(
            title: "No matches in this list",
            symbol: "line.3.horizontal.decrease.circle",
            message: "Nothing here matches the search."
        ) {
            Button("Clear Search") { query = "" }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityHint("Shows every title in this list again")
        }
        .padding(.vertical, 20)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func entryRow(_ entry: FriendUpdate) -> some View {
        let title = store.named(entry.title)
        return NavigationLink(value: title) {
            TitleRow(title: title, note: detail(for: entry), score: entry.score)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
        }
        .buttonStyle(LedgerTileButtonStyle())
        .listRowBackground(Color.clear)
    }

    private func groupKey(_ entry: FriendUpdate) -> String {
        guard let status = entry.status else { return unknownStatus }
        let key = status.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
            .joined(separator: "_")
        return kind.statuses.contains(key) ? key : unknownStatus
    }

    /// What a friend's list row says under its name: the status and how far in
    /// they are. The score they gave it is drawn as its own line under that.
    private func detail(for entry: FriendUpdate) -> String {
        var details: [String] = []
        if let status = entry.status { details.append(statusLabel(status)) }
        if let progress = entry.progress, progress > 0 {
            let count = entry.total.flatMap { $0 > 0 ? "\(progress) / \($0)" : nil } ?? progress.formatted()
            details.append("\(count) \(kind.unit.lowercased())")
        }
        return details.joined(separator: " · ")
    }

    /// A friend's list is read to its end here rather than one page per scroll:
    /// the rows a page adds push the screen's loading row out of view, so a load
    /// driven by that row appearing left a long list half read, and a list that
    /// never finishes reading never says so.
    private func load(refresh: Bool = false) async {
        // A refresh that lands while a batch is still being read would clear the
        // rows the running batch is about to merge into, so it waits its turn.
        guard !loading else { return }
        if refresh {
            entries = []
            nextPage = 1
            listTotal = nil
            errorMessage = nil
            isPrivate = false
        }
        guard let start = nextPage else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        var page = start
        while true {
            let batch = await store.publicListBatch(
                friend, kind: kind, from: page, pages: Self.pagesPerBatch, refresh: refresh)
            // The pages a batch did read are kept even when it stopped short,
            // so a failed page never throws away the rows before it.
            entries = unique(entries + batch.items)
            if let total = batch.total { listTotal = total }
            if let failure = batch.failure {
                nextPage = batch.nextPage
                let status = (failure as? APIError)?.status
                isPrivate = status == 401 || status == 403
                errorMessage =
                    isPrivate
                    ? "This list is private."
                    : entries.isEmpty ? "Could not load this list." : "Could not load the rest of this list."
                return
            }
            guard let next = batch.nextPage else {
                nextPage = nil
                return
            }
            nextPage = next
            page = next
            guard !Task.isCancelled else { return }
        }
    }
}

/// The Profile before its first totals land: the identity card and the
/// statistics panel it will draw, held as quiet blocks. A first load paints the
/// page's shape instead of a spinner the real cards then push away.
private struct ProfileSkeleton: View {
    /// Whether the card names the person inside it, as a friend's does, or
    /// leaves the name to the page's title, as the reader's own does.
    var showsName = true
    /// The space the two cards sit apart on the page that draws them.
    var spacing: CGFloat = LedgerLayout.gap

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            hero
            statistics
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading profile")
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 18) {
            SkeletonBlock(height: 84, width: 84, radius: 42)
            VStack(alignment: .leading, spacing: 12) {
                if showsName { SkeletonBlock(height: 20, width: 150) }
                SkeletonBlock(height: 16, width: 190)
                Rectangle()
                    .fill(Palette.hairline)
                    .frame(height: 1)
                HStack(alignment: .top, spacing: 12) {
                    metric
                    metric
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ledgerHeroPanel()
        .padding(.horizontal, LedgerLayout.inset)
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                SkeletonBlock(height: 18, width: 96)
                Spacer(minLength: 8)
                SkeletonBlock(height: 14, width: 110)
            }
            SkeletonBlock(height: 32, radius: 8)
            HStack(alignment: .top, spacing: 12) {
                metric
                metric
                metric
            }
            SkeletonBlock(height: 8, radius: 4)
            VStack(spacing: 12) {
                ForEach(0..<5, id: \.self) { _ in
                    HStack {
                        SkeletonBlock(height: 12, width: 82)
                        Spacer(minLength: 8)
                        SkeletonBlock(height: 12, width: 34)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ledgerHeroPanel()
        .padding(.horizontal, LedgerLayout.inset)
    }

    private var metric: some View {
        VStack(alignment: .leading, spacing: 6) {
            SkeletonBlock(height: 10, width: 74)
            SkeletonBlock(height: 22, width: 56)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ProfileStatsHeader: View {
    let image: URL?
    let stats: ProfileStats?
    /// The handle this card belongs to. Your own profile and a friend's draw the
    /// same card, so the two read alike.
    var name: String? = nil
    var loadedAnime: Int? = nil
    var loadedManga: Int? = nil
    /// Whether the days-watched metric shows: Profile settings can hide it.
    var showsDays = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 18) {
                avatar
                details
            }
            VStack(alignment: .leading, spacing: 16) {
                avatar
                details
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ledgerHeroPanel()
        .padding(.horizontal, LedgerLayout.inset)
    }

    /// A person is a round portrait with the hairline every picture carries —
    /// the shape the friends shelf gives everyone, this page's owner included.
    private var avatar: some View {
        Art(url: image, symbol: "person.fill")
            .frame(width: 84, height: 84)
            .clipShape(.circle)
            .overlay {
                Circle().strokeBorder(Palette.hairline).allowsHitTesting(false)
            }
    }

    /// Who, then how much, then how long. The name is drawn only where the page
    /// has not already said it — your own profile's title carries it, while a
    /// friend's card names them inside the page. The two durations sit under a
    /// hairline, each half the width, so the card reads as one small table
    /// instead of three lines of different sizes.
    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let name {
                Text(name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(counts)
                .font(name == nil ? .headline : .subheadline)
                .foregroundStyle(name == nil ? .primary : .secondary)
                .lineLimit(2)
            Rectangle()
                .fill(Palette.hairline)
                .frame(height: 1)
            HStack(alignment: .top, spacing: 12) {
                if showsDays { metric("Days watched", daysValue) }
                metric("Chapters read", chaptersValue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var counts: String {
        let parts = [
            count(stats?.animeCount, loaded: loadedAnime, "anime"),
            count(stats?.mangaCount, loaded: loadedManga, "manga"),
        ].compactMap { $0 }
        return parts.isEmpty ? "No list totals yet" : parts.joined(separator: " · ")
    }

    private func count(_ value: Int?, loaded: Int?, _ unit: String) -> String? {
        if let value { return "\(value.formatted()) \(unit)" }
        // The totals come from the public statistics. Until they arrive, what
        // this device has read off the list is the honest number to name.
        guard let loaded else { return nil }
        return "\(loaded.formatted()) \(unit) loaded"
    }

    private var daysValue: String {
        stats?.daysWatched?.ledgerDecimal(0...1) ?? "—"
    }

    private var chaptersValue: String {
        stats?.chaptersRead?.formatted() ?? "—"
    }

    /// One figure with the label it belongs to. Each takes half the line, so the
    /// pair lines up with the card's edges however wide the numbers get; a label
    /// that is too wide for its half shrinks rather than wrapping, so the two
    /// figures stay on one baseline instead of one dropping under a two-line label.
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The account's numbers, one kind at a time in one panel: the totals, the
/// share each status takes, and the counts themselves. One panel with a picker
/// replaces a card per kind, so the page holds one statistics block instead of
/// two five-row tables, and the shut panel still carries the headline numbers.
private struct ProfileStatistics: View {
    let stats: ProfileStats?
    var showsAnime = true
    var showsManga = true

    @State private var chosen: Kind = .anime
    @State private var expanded = true

    init(stats: ProfileStats?, showsAnime: Bool = true, showsManga: Bool = true) {
        self.stats = stats
        self.showsAnime = showsAnime
        self.showsManga = showsManga
        _chosen = State(initialValue: showsAnime ? .anime : .manga)
    }

    private func shows(_ kind: Kind) -> Bool {
        kind == .anime ? showsAnime : showsManga
    }

    /// The kinds the panel can show: the ones Settings allows that the account
    /// actually keeps a list for.
    private var available: [Kind] {
        guard let stats else { return [] }
        return Kind.allCases.filter {
            shows($0) && !stats.isListEmpty(for: $0) && stats.details(for: $0) != nil
        }
    }

    private var active: Kind? { available.contains(chosen) ? chosen : available.first }

    /// The picker's selection, clamped to a kind the panel can actually draw, so
    /// hiding one kind in Settings while this page is open lands on the other.
    private var picked: Binding<Kind> {
        Binding(get: { active ?? .anime }, set: { chosen = $0 })
    }

    var body: some View {
        if let kind = active, let details = stats?.details(for: kind) {
            panel(kind: kind, details: details)
                .padding(.horizontal, LedgerLayout.inset)
        }
    }

    private func panel(kind: Kind, details: ProfileMediaStats) -> some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 16) {
                if available.count > 1 {
                    // The system's own control, the same one Settings uses: on
                    // iOS 26 it draws its own Liquid Glass, so it takes no
                    // surface of ours on top of the panel's.
                    Picker("Statistics", selection: picked) {
                        ForEach(available) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ProfileStatisticsSection(kind: kind, stats: details)
            }
            .padding(.top, 14)
            .padding(.bottom, 8)
        } label: {
            HStack(spacing: 8) {
                // A `DisclosureGroup` draws its label in the secondary style,
                // so the heading states `Color.primary` rather than the
                // hierarchical style that would be dimmed: the section's name is
                // the card's title, not a caption beside its chevron.
                Text("Statistics")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        .tint(Color(uiColor: .secondaryLabel))
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .ledgerHeroPanel()
    }
}

private struct ProfileStatisticsSection: View {
    let kind: Kind
    let stats: ProfileMediaStats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The statuses in the order a list groups them, each with the strength the
    /// proportion bar and its dot read at: one tint at five strengths, rather
    /// than five system hues the rest of the app never uses.
    private var statuses: [Status] {
        zip(kind.statuses, [1.0, 0.72, 0.5, 0.32, 0.16]).map { key, strength in
            Status(key: key, strength: strength, count: stats.statusCounts[key])
        }
    }

    private var total: Int { statuses.compactMap(\.count).reduce(0, +) }

    private var totalsLabel: String {
        var parts: [String] = []
        if let progress = stats.progress {
            let unit =
                kind == .anime ? (progress == 1 ? "episode" : "episodes") : (progress == 1 ? "chapter" : "chapters")
            parts.append("\(kind == .anime ? "Watched" : "Read") \(progress.formatted()) \(unit)")
        }
        if kind == .manga, let volumes = stats.volumes {
            parts.append("\(volumes.formatted()) \(volumes == 1 ? "volume" : "volumes")")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            totals
            if total > 0 {
                proportion
                statusRows
            }
            if !totalsLabel.isEmpty {
                Text(totalsLabel)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A number is drawn only where it has one — the rule the title page's
    /// header follows — so the row never shows a column of dashes.
    private var totals: some View {
        let metrics: [Metric] = [
            total > 0 ? Metric(label: total == 1 ? "Title" : "Titles", value: total.formatted()) : nil,
            (stats.meanScore ?? 0) > 0
                ? Metric(label: "Mean score", value: (stats.meanScore ?? 0).ledgerDecimal(2...2))
                : nil,
            stats.days.map {
                Metric(
                    label: kind == .anime ? "Days watched" : "Days read",
                    value: $0.ledgerDecimal(0...1))
            },
        ].compactMap { $0 }
        return HStack(alignment: .top, spacing: 12) {
            ForEach(metrics) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Text(item.value)
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        // Switching kind or waiting for the numbers counts them
                        // into place instead of swapping one string for another.
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: item.value)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private struct Metric: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    /// How the statuses divide the list: one tint at five strengths, with the
    /// hairline gaps the app puts between touching surfaces, so the bar reads as
    /// one material instead of five hues the rest of the app never uses.
    private var proportion: some View {
        let shown = statuses.filter { ($0.count ?? 0) > 0 }
        return GeometryReader { geometry in
            let gaps = CGFloat(max(shown.count - 1, 0)) * 3
            let width = max(geometry.size.width - gaps, 0)
            HStack(spacing: 3) {
                ForEach(shown) { status in
                    Capsule()
                        .fill(.tint)
                        .frame(
                            width: max(width * CGFloat(status.count ?? 0) / CGFloat(max(total, 1)), 3),
                            height: 10)
                        .opacity(status.strength)
                }
            }
            .frame(width: geometry.size.width, height: 10, alignment: .leading)
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    /// The counts, each with the dot its slice of the bar carries, so the row
    /// and the bar name the same thing twice in two ways a reader can use. A
    /// hairline between rows gives the five figures the look of a table rather
    /// than a column of loose text, which is what the panel is.
    private var statusRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(statuses.enumerated()), id: \.element.id) { index, status in
                if index > 0 {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
                HStack(spacing: 10) {
                    Circle()
                        .fill(.tint)
                        .frame(width: 7, height: 7)
                        .opacity(status.strength)
                        .accessibilityHidden(true)
                    Text(status.label)
                    Spacer(minLength: 8)
                    Text(status.count?.formatted() ?? "—")
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: status.count)
                        .foregroundStyle(status.count == nil ? Color.secondary : Color.primary)
                }
                .font(.subheadline)
                .padding(.vertical, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    status.count.map { "\(status.label), \($0)" } ?? "\(status.label), count unavailable")
            }
        }
    }

    private struct Status: Identifiable {
        let key: String
        /// How strong the tint reads for this status, from the list's first
        /// status to its last. The bar's slice and the row's dot share it.
        let strength: Double
        let count: Int?
        var id: String { key }

        var label: String {
            switch key {
            case "plan_to_watch": "Plan to Watch"
            case "plan_to_read": "Plan to Read"
            default: statusLabel(key)
            }
        }
    }
}

struct AboutScreen: View {
    @Environment(Store.self) private var store
    /// Whether the welcome tour is played again over this page.
    @State private var playsTour = false
    private let credits = [
        Credit("MyAnimeList", "Account sign-in, lists, and personal anime suggestions", "https://myanimelist.net"),
        Credit("Tenrai", "Anime and manga catalog", "https://tenrai.org"),
        Credit("Jikan Edge", "Catalog fallback and public friend activity", "https://jikan.lucashdo.com"),
    ]

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let short, let build { return "\(short) (\(build))" }
        return short ?? build ?? "Unavailable"
    }

    /// The extension bundle identifiers this build carries. A sideloader that
    /// rewrites the app's identifier has to rewrite these with it, or iOS never
    /// registers the extension and the widget never appears in the gallery.
    private var extensionIdentifiers: String {
        guard let folder = Bundle.main.builtInPlugInsURL,
            let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
            !names.isEmpty
        else { return "None installed" }
        let identifiers = names.sorted().compactMap { name in
            Bundle(url: folder.appending(path: name))?.bundleIdentifier
        }
        return identifiers.isEmpty ? "None installed" : identifiers.joined(separator: ", ")
    }

    /// The App Groups the signature carries, which is the list the container is
    /// chosen from: empty reads as nothing the signature could give.
    private var signatureGroupList: String {
        let groups = AppGroup.signature
        return groups.isEmpty ? "None read" : groups.joined(separator: ", ")
    }

    /// A container opens only for a group the signature grants, so a widget that
    /// draws nothing says "None granted" here.
    private var grantedGroup: String {
        AppGroup.identifier ?? "None granted"
    }

    /// Whether a snapshot reached that container: the app writes one after every
    /// list read or profile read, and a widget in another process can read
    /// nothing until it has.
    private var widgetData: String {
        guard WidgetSnapshot.file != nil else { return "No container" }
        return WidgetSnapshot.read() == nil ? "Not written yet" : "Written"
    }

    var body: some View {
        List {
            Section("App") {
                LabeledContent("Version", value: version).listRowBackground(Color.clear)
                Button {
                    playsTour = true
                } label: {
                    row("Welcome tour", detail: "Walk through the app's menus again", symbol: "play.circle")
                }
                .listRowBackground(Color.clear)
                Link(destination: URL(string: "https://github.com/jacobxhoang/aniswift")!) {
                    row("Aniswift on GitHub", detail: "Source code and iOS releases", symbol: "arrow.up.right")
                }
                .listRowBackground(Color.clear)
            }
            Section("Data and services") {
                ForEach(credits) { credit in
                    Link(destination: credit.url) {
                        row(credit.name, detail: credit.detail, symbol: "arrow.up.right")
                    }
                    .listRowBackground(Color.clear)
                }
            }
            Section("Open-source libraries") {
                Link(destination: URL(string: "https://github.com/onevcat/Kingfisher")!) {
                    row("Kingfisher", detail: "Image loading and caching · MIT License", symbol: "arrow.up.right")
                }
                .listRowBackground(Color.clear)
                Link(destination: URL(string: "https://github.com/SvenTiigi/YouTubePlayerKit")!) {
                    row("YouTubePlayerKit", detail: "YouTube videos · MIT License", symbol: "arrow.up.right")
                }
                .listRowBackground(Color.clear)
            }
            // Every one of these four comes from the signature rather than from
            // the app, which is what a build whose widgets draw nothing has to
            // be read against: a group the signature does not grant and an
            // extension it does not sign leave the widget blank or absent.
            Section {
                statusRow("App identifier", value: Bundle.main.bundleIdentifier ?? "Unknown")
                statusRow("Widget extension", value: extensionIdentifiers)
                statusRow("Signature groups", value: signatureGroupList)
                statusRow("App Group", value: grantedGroup)
                statusRow("Widget data", value: widgetData)
                if let request = store.lastCatalogRequest {
                    statusRow("Last catalog request", value: request)
                }
            } header: {
                Text("Widget diagnostics")
            } footer: {
                Text("A signature decides all five. The app reads them back when it opens.")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("About Aniswift")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $playsTour) {
            WelcomeTour { playsTour = false }
        }
    }

    private func row(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 5)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    /// A diagnostic row: what the build is, in a value a reader can read back
    /// and send on, which is why these are the only rows in the app with a
    /// value under the title.
    private func statusRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline)
            Text(value)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
    }

    private struct Credit: Identifiable {
        let name: String
        let detail: String
        let url: URL
        var id: String { name }

        init(_ name: String, _ detail: String, _ url: String) {
            self.name = name
            self.detail = detail
            self.url = URL(string: url)!
        }
    }
}

/// One page of the welcome tour: the menu it walks through and the line
/// that names it.
private struct TourPage: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let detail: String
}

/// The welcome tour the app opens on its first launch: one page for the app
/// as a whole and one for each menu it keeps — the lists, the catalog, the
/// Feed and the Profile — so a reader who has just installed it knows where
/// each one lives. The tour is shown once and never again on its own; About
/// plays it again.
struct WelcomeTour: View {
    /// Called when the reader skips the tour or reaches its last page.
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SettingKey.accent) private var accent = AccentChoice.white.rawValue
    @State private var page = 0

    private static let pages: [TourPage] = [
        TourPage(
            id: "welcome", symbol: "book.closed", title: "Welcome to Aniswift",
            detail:
                "Your anime and manga as a ledger: the lists you track on MyAnimeList, the catalog to find more, and the pages to follow them."
        ),
        TourPage(
            id: "lists", symbol: "tv", title: "Anime and Manga",
            detail:
                "Your two lists, grouped by status: open a title for its details, or swipe a row to move an episode or a chapter."
        ),
        TourPage(
            id: "discover", symbol: "safari", title: "Discover",
            detail:
                "Search the catalog for anime and manga, and browse this season's releases, the rankings and the genres."
        ),
        TourPage(
            id: "feed", symbol: "person.2", title: "The Feed",
            detail:
                "Your friends' updates, MyAnimeList's news and the discussions for the titles on your lists."),
        TourPage(
            id: "profile", symbol: "person.crop.circle", title: "Your Profile",
            detail:
                "Your statistics, favorites and friends, with your MyAnimeList profile a share away."),
    ]

    private var isLast: Bool { page >= Self.pages.count - 1 }

    private var accentColor: Color {
        (AccentChoice(rawValue: accent) ?? .white).color
    }

    /// The tour's one motion: a short snappy slide for the page, the step
    /// line, the dots and the bar, and none of it under Reduce Motion, so
    /// a reader who asked for less motion is turned to the next page at
    /// once.
    private var turnAnimation: Animation? {
        reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.05)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.background.ignoresSafeArea()
                TabView(selection: $page) {
                    ForEach(Array(Self.pages.enumerated()), id: \.element.id) { index, item in
                        pageView(item).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar
            }
            .navigationTitle("Step \(page + 1) of \(Self.pages.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip") { finish() }
                        .opacity(isLast ? 0 : 1)
                        .disabled(isLast)
                        .accessibilityHidden(isLast)
                        .accessibilityHint("Closes the tour")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    /// The bottom bar floats over the page: the dots, the round Back and
    /// the one prominent Next — the system's Liquid Glass on iOS 26, the
    /// ledger's own controls before it — on a material that keeps the
    /// page's text from running under them, with a hairline along its top
    /// edge so the bar keeps a boundary on the white canvas as well as the
    /// black.
    private var bottomBar: some View {
        VStack(spacing: 12) {
            dots
            bottomButtons
        }
        .padding(.horizontal, LedgerLayout.inset)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Divider().overlay(Palette.hairline).allowsHitTesting(false)
        }
    }

    /// The two buttons of the bar: the system's glass merges them where
    /// they sit close on iOS 26, and the ledger draws them apart before it.
    @ViewBuilder
    private var bottomButtons: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    backButton
                    nextButton
                }
            }
        } else {
            HStack(spacing: 12) {
                backButton
                nextButton
            }
        }
    }

    /// The round Back: the system's own glass on iOS 26 and the ledger's
    /// circle before it, with a press answer on either. It keeps its slot on
    /// the first page so the bar never moves under the reader.
    @ViewBuilder
    private var backButton: some View {
        let button =
            Button {
                goBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .scaleEffect(page > 0 ? 1 : 0.8)
            .opacity(page > 0 ? 1 : 0)
            .disabled(page == 0)
            .accessibilityHidden(page == 0)
            .accessibilityLabel("Back")
            .animation(turnAnimation, value: page)

        if #available(iOS 26.0, *) {
            button
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
        } else {
            button
                .buttonStyle(LedgerTileButtonStyle())
                .ledgerGlassCircle()
        }
    }

    /// The one primary action: the system's prominent glass in the accent
    /// on iOS 26 — the label in the shade the accent's canvas asks for —
    /// and the ledger's capsule before it. The last page names it Get
    /// Started.
    @ViewBuilder
    private var nextButton: some View {
        if #available(iOS 26.0, *) {
            Button {
                advance()
            } label: {
                Text(isLast ? "Get Started" : "Next")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.adaptive(.white, .black))
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(accentColor)
            .frame(maxWidth: 420)
            .animation(turnAnimation, value: page)
        } else {
            Button {
                advance()
            } label: {
                Text(isLast ? "Get Started" : "Next")
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity)
            }
            .ledgerProminentButton()
            .frame(maxWidth: 420)
            .animation(turnAnimation, value: page)
        }
    }

    /// The tour's place, one slot a page: the page the reader is on is a
    /// bar in the accent and the rest are dots, every slot the same width so
    /// the row never moves under the reader. The title names the step in
    /// words, so the dots are hidden from VoiceOver.
    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Self.pages.indices, id: \.self) { index in
                ZStack {
                    Circle()
                        .fill(Palette.hairline)
                        .frame(width: 6, height: 6)
                        .opacity(index == page ? 0 : 1)
                    Capsule()
                        .fill(accentColor)
                        .frame(width: 18, height: 6)
                        .opacity(index == page ? 1 : 0)
                }
                .frame(width: 18, height: 6)
            }
        }
        .animation(turnAnimation, value: page)
        .accessibilityHidden(true)
    }

    private func advance() {
        guard !isLast else {
            finish()
            return
        }
        turn(to: page + 1)
    }

    private func goBack() {
        guard page > 0 else { return }
        turn(to: page - 1)
    }

    /// Turns to another page and tells VoiceOver which page it opened, so a
    /// reader who pressed Next or Back hears the new page instead of the
    /// button they pressed. The page slides and the bar answers in the one
    /// motion the tour uses, and the title names the step.
    private func turn(to next: Int) {
        withAnimation(turnAnimation) { page = next }
        let item = Self.pages[next]
        UIAccessibility.post(
            notification: .pageScrolled,
            argument: "\(item.title), step \(next + 1) of \(Self.pages.count)")
    }

    /// One page of the tour: the menu's glyph in a glass circle, its name
    /// and the one line that names what the menu holds, centred on the page
    /// and scrolling when the reader's type needs the room. At the
    /// accessibility sizes the glyph gives room back to the words, so the
    /// heading and the sentence are read before the picture.
    private func pageView(_ item: TourPage) -> some View {
        ScrollView {
            VStack(spacing: typeSize.isAccessibilitySize ? 14 : 18) {
                glyphCircle(item.symbol)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(item.detail)
                    .font(.body)
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 460)
            }
            .padding(.horizontal, LedgerLayout.inset)
            .padding(.vertical, typeSize.isAccessibilitySize ? 16 : 24)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The menu's glyph in the system's Liquid Glass on iOS 26 — a circle
    /// the canvas shows through — and the ledger's quiet circle before it.
    @ViewBuilder
    private func glyphCircle(_ symbol: String) -> some View {
        let glyph = Image(systemName: symbol)
            .font(.system(size: typeSize.isAccessibilitySize ? 30 : 40, weight: .regular))
            .frame(
                width: typeSize.isAccessibilitySize ? 72 : 96,
                height: typeSize.isAccessibilitySize ? 72 : 96)
        if #available(iOS 26.0, *) {
            glyph.glassEffect(.regular, in: .circle)
        } else {
            glyph
                .background(Palette.surface, in: .circle)
                .overlay { Circle().strokeBorder(Palette.hairline) }
        }
    }
}

/// A tab bar on iPhone and the sidebar iPadOS 18 puts beside it, so the five
/// destinations keep their place on a large screen and can be reordered the way
/// the system offers.
/// The iOS 26 tab bar's minimize behaviour, chosen in Behavior → Tab Bar. A
/// modifier keeps the iOS 18 tab root on the `Tab` API without a second
/// availability branch around its whole body.
private struct LedgerTabBarMinimization: ViewModifier {
    let behavior: String

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(behavior == "onScrollDown" ? .onScrollDown : .never)
        } else {
            content
        }
    }
}

private struct LedgerSidebarTabs: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.tabViewStyle(.sidebarAdaptable)
        } else {
            content
        }
    }
}

/// The searches kept on this device, so a search field offers them instead of
/// opening blank, and the last one is a single tap away.
enum SearchRecents {
    private static let key = "aniswift.settings.recentSearches"
    private static let limit = 6

    static func values() -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func remember(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 1 else { return }
        var values = values().filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        values.insert(trimmed, at: 0)
        UserDefaults.standard.set(Array(values.prefix(limit)), forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

extension View {
    /// The searches kept on this device, offered under a search field, so a
    /// query starts from a recent one rather than from nothing.
    func searchRecents(_ text: Binding<String>) -> some View {
        self
            .searchSuggestions {
                if text.wrappedValue.isEmpty {
                    ForEach(SearchRecents.values(), id: \.self) { term in
                        Text(term).searchCompletion(term)
                    }
                }
            }
            .onSubmit(of: .search) { SearchRecents.remember(text.wrappedValue) }
    }
}
