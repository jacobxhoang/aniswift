import Kingfisher
import SafariServices
import SwiftUI
import UIKit
import WebKit

/// The accent applied to controls, links and highlights. Stored by raw value in
/// `SettingKey.accent` and read by the app root for `.tint`.
enum AccentChoice: String, CaseIterable, Identifiable {
    case white = "White"
    case blue = "Blue"
    case red = "Red"
    case green = "Green"
    case brown = "Brown"
    case cyan = "Cyan"
    case gray = "Gray"
    case purple = "Purple"
    case mint = "Mint"

    var id: String { rawValue }

    /// The tint the app draws its controls and links in. Each choice darkens on
    /// a light canvas, so a link or a glyph keeps its contrast either way.
    var color: Color {
        switch self {
        case .white: Palette.adaptive(.black, .white)
        case .blue:
            Palette.adaptive(
                UIColor(red: 0.10, green: 0.40, blue: 0.85, alpha: 1),
                UIColor(red: 0.42, green: 0.70, blue: 0.98, alpha: 1))
        case .red:
            Palette.adaptive(
                UIColor(red: 0.78, green: 0.14, blue: 0.14, alpha: 1),
                UIColor(red: 0.94, green: 0.32, blue: 0.32, alpha: 1))
        case .green:
            Palette.adaptive(
                UIColor(red: 0.04, green: 0.48, blue: 0.20, alpha: 1),
                UIColor(red: 0.24, green: 0.78, blue: 0.42, alpha: 1))
        case .brown:
            Palette.adaptive(
                UIColor(red: 0.46, green: 0.30, blue: 0.14, alpha: 1),
                UIColor(red: 0.74, green: 0.56, blue: 0.38, alpha: 1))
        case .cyan:
            Palette.adaptive(
                UIColor(red: 0.00, green: 0.44, blue: 0.58, alpha: 1),
                UIColor(red: 0.32, green: 0.80, blue: 0.94, alpha: 1))
        case .gray:
            Palette.adaptive(
                UIColor(white: 0.34, alpha: 1), UIColor(white: 0.62, alpha: 1))
        case .purple:
            Palette.adaptive(
                UIColor(red: 0.34, green: 0.26, blue: 0.85, alpha: 1),
                UIColor(red: 0.48, green: 0.44, blue: 0.98, alpha: 1))
        case .mint:
            Palette.adaptive(
                UIColor(red: 0.00, green: 0.44, blue: 0.32, alpha: 1),
                UIColor(red: 0.36, green: 0.86, blue: 0.72, alpha: 1))
        }
    }

    /// The swatch in Settings is the dark value in both appearances, so the row
    /// reads the same either way and its checkmark keeps its contrast.
    var swatch: Color {
        switch self {
        case .white: .white
        case .blue: Color(red: 0.42, green: 0.70, blue: 0.98)
        case .red: Color(red: 0.94, green: 0.32, blue: 0.32)
        case .green: Color(red: 0.24, green: 0.78, blue: 0.42)
        case .brown: Color(red: 0.74, green: 0.56, blue: 0.38)
        case .cyan: Color(red: 0.32, green: 0.80, blue: 0.94)
        case .gray: Color(white: 0.62)
        case .purple: Color(red: 0.48, green: 0.44, blue: 0.98)
        case .mint: Color(red: 0.36, green: 0.86, blue: 0.72)
        }
    }

    /// A checkmark that stays legible on the swatch.
    var checkColor: Color {
        switch self {
        case .white, .cyan, .mint, .brown: .black
        default: .white
        }
    }
}

/// The appearance the app draws in: the device's own, or one chosen here. It is
/// stored by raw value in `SettingKey.appearance` and read by the app root.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    /// The scheme the app is told to draw, or nothing to follow the device.
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// A list group as “Expand Sections on Launch” names it. Both kinds share one
/// switch, because a reader who wants Completed shut wants it shut in both lists.
enum LaunchSection: String, CaseIterable, Identifiable {
    case watching = "Watching / Reading"
    case completed = "Completed"
    case onHold = "On Hold"
    case dropped = "Dropped"
    case planned = "Planned"

    var id: String { rawValue }

    /// The key the switch is stored under, one per group.
    var key: String {
        switch self {
        case .watching: "aniswift.settings.launch.watching"
        case .completed: "aniswift.settings.launch.completed"
        case .onHold: "aniswift.settings.launch.onHold"
        case .dropped: "aniswift.settings.launch.dropped"
        case .planned: "aniswift.settings.launch.planned"
        }
    }

    /// A list starts with the group the reader is in and the one he is going to
    /// open, and the rest shut, which is what every list did before the switches.
    var startsExpanded: Bool { self == .watching || self == .planned }

    /// Whether an entry of either kind belongs to this group.
    func holds(_ status: String) -> Bool {
        switch self {
        case .watching: status == "watching" || status == "reading"
        case .completed: status == "completed"
        case .onHold: status == "on_hold"
        case .dropped: status == "dropped"
        case .planned: status == "plan_to_watch" || status == "plan_to_read"
        }
    }

    /// The groups a kind's list opens with shut, read once when the list is
    /// built: a switch written in Settings reaches the next list that opens, and
    /// a group opened by hand stays open for that visit.
    static func collapsed(for kind: Kind) -> Set<String> {
        let defaults = UserDefaults.standard
        return Set(kind.statuses.filter { status in
            guard let section = allCases.first(where: { $0.holds(status) }) else { return true }
            return !(defaults.object(forKey: section.key) as? Bool ?? section.startsExpanded)
        })
    }
}

/// UserDefaults keys for every preference the settings screens write.
enum SettingKey {
    static let accent = "aniswift.settings.accent"
    /// The appearance chosen in Settings, or `System` to follow the device.
    static let appearance = "aniswift.settings.appearance"
    static let titleLanguage = "aniswift.settings.titleLanguage"
    /// Whether the catalog may answer with titles it marks as adult. On by
    /// default, because the app asked for them before the switch existed.
    static let showAdultContent = "aniswift.settings.showAdultContent"
    static let openLinksInApp = "aniswift.settings.openLinksInApp"
    static let askForScore = "aniswift.settings.askForScore"
    /// Whether the welcome tour has been shown: the app opens on it the
    /// first time, and About plays it again.
    static let tourSeen = "aniswift.settings.tour.seen"
    static let preferredLaunch = "aniswift.settings.preferredLaunch"
    static let launchTab = "aniswift.settings.launchTab"
    static let lastTab = "aniswift.settings.lastTab"
    static let tabBarBehavior = "aniswift.settings.tabBarBehavior"
    /// Whether the app asks for Face ID, Touch ID or the passcode before it
    /// shows a page.
    static let lockEnabled = "aniswift.settings.lock.enabled"
    /// How long the app may stay in the background before it locks, in seconds:
    /// `0` locks it as it is backgrounded.
    static let lockDelay = "aniswift.settings.lock.delay"

    static func detail(_ kind: Kind, _ section: String) -> String {
        "aniswift.settings.details.\(kind.rawValue).\(section)"
    }

    static func profile(_ section: String) -> String {
        "aniswift.settings.profile.\(section)"
    }

    /// Whether a section the reader may hide still shows: a key never written
    /// shows, as `PreferenceToggle` defaults to on.
    static func shows(_ section: String) -> String {
        "aniswift.settings.sections.\(section)"
    }
}

/// Section names used inside `SettingKey.detail`.
enum DetailSection {
    static let sections = "sections"
    static let characters = "characters"
    static let trailer = "trailer"
    static let related = "related"
    static let source = "source"
    static let openings = "openings"
    static let endings = "endings"
    static let recommendations = "recommendations"
    static let headerPoster = "header.poster"
    static let headerScore = "header.score"
    static let headerRank = "header.rank"
    static let headerPopularity = "header.popularity"
    static let headerCreators = "header.creators"
    /// The next airing of an anime that is still on the air.
    static let headerAiringSchedule = "header.airing"
    static let infoSeries = "info.series"
    static let infoAlternatives = "info.alternatives"
    static let infoGenres = "info.genres"
    static let infoThemes = "info.themes"
    static let infoCreators = "info.creators"
}

extension DetailSection {
    /// Every section key, so a page reads them once instead of through
    /// thirty-four separate property wrappers.
    static let all = [
        sections, characters, trailer, related, source, openings, endings, recommendations,
        headerPoster, headerScore, headerRank, headerPopularity, headerCreators, headerAiringSchedule,
        infoSeries, infoAlternatives, infoGenres, infoThemes, infoCreators,
    ]
}

/// Every Details Page toggle for one kind, read once: an `@AppStorage` wrapper
/// reads `UserDefaults` on each access, and a title page asked for all
/// thirty-four of them on every body pass. Defaults are on, as before.
struct DetailPreferences: Equatable {
    private var values: [String: Bool] = [:]

    init(_ kind: Kind) {
        var values: [String: Bool] = [:]
        for section in DetailSection.all {
            values[section] = UserDefaults.standard.object(forKey: SettingKey.detail(kind, section)) as? Bool ?? true
        }
        self.values = values
    }

    func shows(_ section: String) -> Bool { values[section] ?? true }
}

/// Section names used inside `SettingKey.profile`, for the Profile page.
enum ProfileSection {
    static let friends = "friends"
    static let days = "days"
    static let animeStatistics = "anime.statistics"
    static let mangaStatistics = "manga.statistics"
    static let favoriteAnime = "favorite.anime"
    static let favoriteManga = "favorite.manga"
    static let favoriteCharacters = "favorite.characters"
    static let favoritePeople = "favorite.people"

    static let all = [
        friends, days, animeStatistics, mangaStatistics,
        favoriteAnime, favoriteManga, favoriteCharacters, favoritePeople,
    ]
}

/// Every Profile page toggle, read once: the page reads the eight values from
/// here on each body pass instead of through eight `@AppStorage` wrappers.
/// Defaults are on.
struct ProfilePreferences: Equatable {
    private var values: [String: Bool] = [:]

    init() {
        var values: [String: Bool] = [:]
        for section in ProfileSection.all {
            values[section] = UserDefaults.standard.object(forKey: SettingKey.profile(section)) as? Bool ?? true
        }
        self.values = values
    }

    func shows(_ section: String) -> Bool { values[section] ?? true }
}

struct SettingsScreen: View {
    @AppStorage(SettingKey.accent) private var accent = AccentChoice.white.rawValue
    @AppStorage(SettingKey.appearance) private var appearance = AppearanceChoice.system.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    @State private var confirmSignOut = false
    /// The AniList sign-in sheet, which reads the token from wherever AniList
    /// hands it back rather than from one redirect URL the app can name.
    @State private var connectingAniList = false
    /// The AniList section keeps one client: it holds the session and the
    /// entries the read-only lists screen draws, and the store sends it the
    /// changes made on MyAnimeList.
    private let aniList = AniListClient.shared

    var body: some View {
        List {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                .sensoryFeedback(.selection, trigger: appearance)
                .settingsRow()
            }
            Section("Accent Color") {
                accentRow
            }
            Section {
                NavigationLink {
                    BehaviorSettingsScreen()
                } label: {
                    SettingsRow(icon: "slider.horizontal.3", title: "Behavior")
                }
                .settingsRow()
                NavigationLink {
                    LaunchSectionsScreen()
                } label: {
                    // A settings row is its title alone, so the screen says what
                    // the switches decide and the rows say which group.
                    SettingsRow(icon: "rectangle.3.group", title: "Expand Sections on Launch")
                }
                .settingsRow()
                NavigationLink {
                    SectionsSettingsScreen()
                } label: {
                    SettingsRow(icon: "eye.slash", title: "Hide Sections")
                }
                .settingsRow()
                NavigationLink {
                    LockSettingsScreen()
                } label: {
                    SettingsRow(icon: "faceid", title: "Face ID / Passcode")
                }
                .settingsRow()
            }
            Section {
                NavigationLink {
                    DetailsSettingsScreen()
                } label: {
                    SettingsRow(icon: "list.bullet.rectangle", title: "Details Page")
                }
                .settingsRow()
                NavigationLink {
                    ProfileSettingsScreen()
                } label: {
                    SettingsRow(icon: "person.crop.circle", title: "Profile")
                }
                .settingsRow()
            }
            Section {
                if aniList.isSignedIn, let session = aniList.session {
                    NavigationLink {
                        AniListListsScreen(client: aniList)
                    } label: {
                        SettingsRow(
                            icon: "list.bullet.rectangle",
                            title: session.name.isEmpty ? "AniList Lists" : session.name)
                    }
                    .settingsRow()
                    Button {
                        aniList.signOut()
                    } label: {
                        SettingsRow(
                            icon: "rectangle.portrait.and.arrow.right", title: "Sign Out of AniList")
                    }
                    .settingsRow()
                } else {
                    Button {
                        connectingAniList = true
                    } label: {
                        // A settings action reads as a settings row, like every
                        // other action here, and names its busy state in the
                        // title rather than in a line under it.
                        SettingsRow(
                            icon: "person.crop.circle.badge.plus",
                            title: aniList.connecting ? "Connecting to AniList…" : "Connect AniList")
                    }
                    .settingsRow()
                    .disabled(aniList.connecting || AniListClient.bundledClientID == nil)
                }
            } header: {
                Text("AniList")
            } footer: {
                // A row names what it opens or sets and nothing more, so what a
                // connection needs, what it failed with, and what the copy into
                // AniList does read as the section's footer instead of as a
                // line under the row they belong to.
                if AniListClient.bundledClientID == nil {
                    Text("This build has no AniList client ID.")
                } else if let message = aniList.message {
                    Text(message)
                } else if aniList.isSignedIn {
                    // The copy is permanent and one-way, so a reader editing a
                    // score is told it happens before he acts again.
                    Text("Changes you make on MyAnimeList are copied to AniList. Nothing is read back.")
                }
            }
            // About sits under AniList: it explains the app rather than what the
            // app is connected to, so the version and the services come after.
            Section {
                NavigationLink {
                    AboutScreen()
                } label: {
                    SettingsRow(icon: "info.circle", title: "About Aniswift")
                }
                .settingsRow()
            }
            if store.account != nil {
                Section {
                    Button {
                        confirmSignOut = true
                    } label: {
                        SettingsRow(icon: "rectangle.portrait.and.arrow.right", title: "Sign Out")
                    }
                    .settingsRow()
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Sign out of MyAnimeList?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive) {
                store.disconnect()
                if store.account == nil { dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $connectingAniList) {
            if let clientID = AniListClient.bundledClientID {
                AniListSignInScreen(clientID: clientID) { token in
                    Task { await aniList.adopt(token) }
                }
            }
        }
    }

    private var accentRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(AccentChoice.allCases) { choice in
                    let selected = accent == choice.rawValue
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                            accent = choice.rawValue
                        }
                    } label: {
                        ZStack {
                            // The swatch and its ring are the same shade in
                            // both appearances, so the row reads the same and a
                            // selected swatch keeps its edge.
                            Circle().fill(choice.swatch).frame(width: 38, height: 38)
                            if selected {
                                Circle().strokeBorder(Palette.border, lineWidth: 2)
                                    .frame(width: 48, height: 48)
                                Image(systemName: "checkmark")
                                    .font(.headline.weight(.heavy))
                                    .foregroundStyle(choice.checkColor)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
                    .accessibilityHint("Sets the accent color")
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: accent)
        .listRowBackground(Palette.surface)
    }
}

struct BehaviorSettingsScreen: View {
    @Environment(Store.self) private var store
    @AppStorage(SettingKey.titleLanguage) private var language = TitleLanguage.english.rawValue
    @AppStorage(SettingKey.openLinksInApp) private var openLinksInApp = true
    @AppStorage(SettingKey.askForScore) private var asksForScore = true
    @AppStorage(SettingKey.showAdultContent) private var showsAdultContent = true
    @AppStorage(SettingKey.preferredLaunch) private var usesPreferredLaunch = false
    @AppStorage(SettingKey.launchTab) private var launchTab = "anime"
    @AppStorage(SettingKey.tabBarBehavior) private var tabBarBehavior = "never"

    private let launchTabs = [
        (id: "anime", label: "Anime"),
        (id: "manga", label: "Manga"),
        (id: "discover", label: "Discover"),
        (id: "feed", label: "Feed"),
        (id: "profile", label: "Profile"),
    ]

    var body: some View {
        List {
            Section {
                Picker("Preferred Title Language", selection: $language) {
                    ForEach(TitleLanguage.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                .sensoryFeedback(.selection, trigger: language)
                .settingsRow()
                Toggle("Open Links In-App", isOn: $openLinksInApp)
                    .sensoryFeedback(.selection, trigger: openLinksInApp)
                    .ledgerSwitch()
                    .settingsRow()
            }
            Section {
                Toggle("Ask for Score After Watching an Anime", isOn: $asksForScore)
                    .sensoryFeedback(.selection, trigger: asksForScore)
                    .ledgerSwitch()
                    .settingsRow()
            }
            Section {
                Toggle("Show Adult Content", isOn: $showsAdultContent)
                    .sensoryFeedback(.selection, trigger: showsAdultContent)
                    .ledgerSwitch()
                    .settingsRow()
                    // The cache holds what the last answer was, so switching off
                    // would still show it: the next screen asks again instead.
                    .onChange(of: showsAdultContent) { _, _ in store.api.clearCatalogCache() }
            } footer: {
                Text("Adult titles are left out of search, Discover and interest stacks. Your own list is not filtered.")
            }
            Section {
                Toggle("Enable Preferred Launch Screen", isOn: $usesPreferredLaunch)
                    .sensoryFeedback(.selection, trigger: usesPreferredLaunch)
                    .ledgerSwitch()
                    .settingsRow()
                if usesPreferredLaunch {
                    Picker("Preferred Screen", selection: $launchTab) {
                        ForEach(launchTabs, id: \.id) { tab in
                            Text(tab.label).tag(tab.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .sensoryFeedback(.selection, trigger: launchTab)
                    .settingsRow()
                }
            }
            if #available(iOS 26.0, *) {
                Section {
                    Picker("Tab Bar Behavior", selection: $tabBarBehavior) {
                        Text("Always Visible").tag("never")
                        Text("Hide on Scroll").tag("onScrollDown")
                    }
                    .pickerStyle(.menu)
                    .sensoryFeedback(.selection, trigger: tabBarBehavior)
                    .settingsRow()
                }
            }
            Section {
                CacheRow()
                SearchHistoryRow()
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Behavior")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DetailsSettingsScreen: View {
    var body: some View {
        List {
            Section {
                PreferenceToggle(
                    "Show Sections Below Summary", key: SettingKey.detail(.anime, DetailSection.sections))
                NavigationLink {
                    HeaderSettingsScreen(kind: .anime)
                } label: {
                    SettingsRow(icon: "photo.on.rectangle", title: "Header")
                }
                .settingsRow()
                PreferenceToggle("Show Character List", key: SettingKey.detail(.anime, DetailSection.characters))
                PreferenceToggle("Show Trailer", key: SettingKey.detail(.anime, DetailSection.trailer))
                PreferenceToggle("Show Related Anime", key: SettingKey.detail(.anime, DetailSection.related))
                PreferenceToggle("Show Source", key: SettingKey.detail(.anime, DetailSection.source))
                PreferenceToggle("Show Openings", key: SettingKey.detail(.anime, DetailSection.openings))
                PreferenceToggle("Show Endings", key: SettingKey.detail(.anime, DetailSection.endings))
                PreferenceToggle(
                    "Show Recommendations", key: SettingKey.detail(.anime, DetailSection.recommendations))
                NavigationLink {
                    InfoSettingsScreen(kind: .anime)
                } label: {
                    SettingsRow(icon: "list.bullet", title: "Information")
                }
                .settingsRow()
            } header: {
                Text("Anime")
            }
            Section {
                PreferenceToggle(
                    "Show Sections Below Summary", key: SettingKey.detail(.manga, DetailSection.sections))
                NavigationLink {
                    HeaderSettingsScreen(kind: .manga)
                } label: {
                    SettingsRow(icon: "photo.on.rectangle", title: "Header")
                }
                .settingsRow()
                PreferenceToggle("Show Character List", key: SettingKey.detail(.manga, DetailSection.characters))
                PreferenceToggle("Show Related Manga", key: SettingKey.detail(.manga, DetailSection.related))
                PreferenceToggle("Show Source", key: SettingKey.detail(.manga, DetailSection.source))
                PreferenceToggle(
                    "Show Recommendations", key: SettingKey.detail(.manga, DetailSection.recommendations))
                NavigationLink {
                    InfoSettingsScreen(kind: .manga)
                } label: {
                    SettingsRow(icon: "list.bullet", title: "Information")
                }
                .settingsRow()
            } header: {
                Text("Manga")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Details Page")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProfileSettingsScreen: View {
    var body: some View {
        List {
            Section {
                PreferenceToggle("Friends", key: SettingKey.profile(ProfileSection.friends))
                PreferenceToggle("Days Watching", key: SettingKey.profile(ProfileSection.days))
                PreferenceToggle("Anime Statistics", key: SettingKey.profile(ProfileSection.animeStatistics))
                PreferenceToggle("Manga Statistics", key: SettingKey.profile(ProfileSection.mangaStatistics))
                PreferenceToggle("Favorite Anime", key: SettingKey.profile(ProfileSection.favoriteAnime))
                PreferenceToggle("Favorite Manga", key: SettingKey.profile(ProfileSection.favoriteManga))
                PreferenceToggle(
                    "Favorite Characters", key: SettingKey.profile(ProfileSection.favoriteCharacters))
                PreferenceToggle("Favorite People", key: SettingKey.profile(ProfileSection.favoritePeople))
            } header: {
                Text("Appearance")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HeaderSettingsScreen: View {
    let kind: Kind

    var body: some View {
        List {
            Section {
                PreferenceToggle("Show Poster", key: SettingKey.detail(kind, DetailSection.headerPoster))
                PreferenceToggle("Show Average Score", key: SettingKey.detail(kind, DetailSection.headerScore))
                PreferenceToggle("Show MAL Rank", key: SettingKey.detail(kind, DetailSection.headerRank))
                PreferenceToggle("Show Popularity", key: SettingKey.detail(kind, DetailSection.headerPopularity))
                PreferenceToggle(
                    kind == .anime ? "Show Studios" : "Show Authors",
                    key: SettingKey.detail(kind, DetailSection.headerCreators))
                // A manga never airs, so the countdown has nothing to say on
                // its page and the toggle is left out of its header settings.
                if kind == .anime {
                    PreferenceToggle(
                        "Show Airing Schedule",
                        key: SettingKey.detail(kind, DetailSection.headerAiringSchedule))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Header")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct InfoSettingsScreen: View {
    let kind: Kind

    var body: some View {
        List {
            Section {
                PreferenceToggle("Series Information", key: SettingKey.detail(kind, DetailSection.infoSeries))
                PreferenceToggle("Alternative Titles", key: SettingKey.detail(kind, DetailSection.infoAlternatives))
                PreferenceToggle("Genres", key: SettingKey.detail(kind, DetailSection.infoGenres))
                PreferenceToggle("Themes", key: SettingKey.detail(kind, DetailSection.infoThemes))
                PreferenceToggle(
                    kind == .anime ? "Studios and Producers" : "Serialization",
                    key: SettingKey.detail(kind, DetailSection.infoCreators))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Information")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Whether the app locks, and how long it may stay in the background first. The
/// timer is a list of rows rather than a menu, so the chosen one is a checkmark
/// beside the others, the way the timer reads in the app it mirrors.
struct LockSettingsScreen: View {
    @AppStorage(SettingKey.lockEnabled) private var lockEnabled = false
    @AppStorage(SettingKey.lockDelay) private var lockDelay = 0

    /// The timers, in the order a reader would look for them.
    private static let delays: [(seconds: Int, label: String)] = [
        (0, "Immediately"),
        (30, "30 seconds"),
        (60, "1 minute"),
        (120, "2 minutes"),
        (300, "5 minutes"),
        (600, "10 minutes"),
        (1800, "30 minutes"),
    ]

    var body: some View {
        List {
            Section {
                Toggle("Lock with Face ID / Passcode", isOn: $lockEnabled)
                    .sensoryFeedback(.selection, trigger: lockEnabled)
                    .ledgerSwitch()
                    .settingsRow()
            } footer: {
                Text(
                    "When it is on, Aniswift is locked when you close it, and asks for Face ID, Touch ID or your passcode when you open it."
                )
            }
            if lockEnabled {
                Section {
                    ForEach(Self.delays, id: \.seconds) { delay in
                        Button {
                            lockDelay = delay.seconds
                        } label: {
                            HStack {
                                Text(delay.label).foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                if lockDelay == delay.seconds {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: lockDelay)
                        .settingsRow()
                        .accessibilityAddTraits(lockDelay == delay.seconds ? .isSelected : [])
                    }
                } header: {
                    Text("Auto Lock Timer")
                } footer: {
                    Text(timerNote)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Face ID / Passcode")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// What the chosen timer means, in the words the rows cannot carry.
    private var timerNote: String {
        guard lockDelay > 0 else {
            return "Aniswift will lock immediately when the app is backgrounded."
        }
        let label = Self.delays.first { $0.seconds == lockDelay }?.label ?? "a while"
        return "Aniswift will lock once it has been in the background for \(label)."
    }
}

/// Which list groups a fresh list opens with: a group that is on is open when a
/// list is built, and one that is off starts shut and can still be opened by
/// hand for that visit. Both kinds answer the same switch.
/// What the app may hide: one switch for every Discover shelf, the Feed's two
/// lists and the next-episode line under a list row. Every switch starts on, so
/// a reader who has not touched one keeps every section.
struct SectionsSettingsScreen: View {
    var body: some View {
        List {
            Section("Discover") {
                ForEach(DiscoverShelf.allCases) { shelf in
                    PreferenceToggle(shelf.rawValue, key: SettingKey.shows("discover.\(shelf.rawValue)"))
                }
            }
            Section("Feed") {
                ForEach(FeedSection.allCases) { section in
                    PreferenceToggle(section.label, key: SettingKey.shows("feed.\(section.rawValue)"))
                }
            }
            Section {
                PreferenceToggle("Next episode in lists", key: SettingKey.shows("lists.airing"))
            } header: {
                Text("Lists")
            } footer: {
                Text("A hidden section is left out of its page until its switch is turned back on.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Hide Sections")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every section's hide switch, read once: a screen reads its values from here
/// on each body pass instead of through one `@AppStorage` wrapper per switch.
struct SectionsPreferences: Equatable {
    private var hidden: Set<String> = []

    init() {
        let defaults = UserDefaults.standard
        let keys =
            DiscoverShelf.allCases.map { "discover.\($0.rawValue)" }
            + FeedSection.allCases.map { "feed.\($0.rawValue)" }
            + ["lists.airing"]
        var hidden: Set<String> = []
        for key in keys where defaults.object(forKey: SettingKey.shows(key)) as? Bool == false {
            hidden.insert(key)
        }
        self.hidden = hidden
    }

    func shows(_ section: String) -> Bool { !hidden.contains(section) }
}

struct LaunchSectionsScreen: View {
    var body: some View {
        List {
            Section {
                ForEach(LaunchSection.allCases) { section in
                    LaunchToggle(section: section)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Expand Sections on Launch")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One group's switch, stored under the group's own key, so a reader who always
/// opens Completed keeps that after a relaunch.
private struct LaunchToggle: View {
    let section: LaunchSection
    @AppStorage private var isOn: Bool

    init(section: LaunchSection) {
        self.section = section
        _isOn = AppStorage(wrappedValue: section.startsExpanded, section.key)
    }

    var body: some View {
        Toggle(section.rawValue, isOn: $isOn)
            .sensoryFeedback(.selection, trigger: isOn)
            .ledgerSwitch()
            .settingsRow()
    }
}

/// A switch bound to a boolean preference stored under an arbitrary key, so one
/// row type can serve both anime and manga settings.
private struct PreferenceToggle: View {
    let title: String
    @AppStorage private var isOn: Bool

    init(_ title: String, key: String) {
        self.title = title
        _isOn = AppStorage(wrappedValue: true, key)
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .sensoryFeedback(.selection, trigger: isOn)
            .ledgerSwitch()
            .settingsRow()
    }
}

private struct CacheRow: View {
    @Environment(Store.self) private var store
    @State private var bytes: UInt = 0
    @State private var confirming = false
    @State private var clearing = false

    private var sizeLabel: String {
        if bytes == 0 {
            return store.api.hasCachedCatalog ? "Catalog responses cached" : "Nothing cached"
        }
        let megabytes = Double(bytes) / 1_048_576
        return "Cache size: \(megabytes.ledgerDecimal(2...2)) MB"
    }

    var body: some View {
        Button(role: .destructive) {
            confirming = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Clear Cache").foregroundStyle(.red)
                    Text(clearing ? "Clearing…" : sizeLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .disabled(clearing)
        .settingsRow()
        .confirmationDialog("Clear cached posters and catalog data?", isPresented: $confirming) {
            Button("Clear Cache", role: .destructive) { clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sign-in, your lists and settings are kept.")
        }
        .task { refreshSize() }
    }

    private func refreshSize() {
        ImageCache.default.calculateDiskStorageSize { result in
            let images = (try? result.get()) ?? 0
            let responses = URLCache.shared.currentDiskUsage
            Task { @MainActor in
                bytes = images + UInt(max(responses, 0))
            }
        }
    }

    private func clear() {
        clearing = true
        ImageCache.default.clearMemoryCache()
        URLCache.shared.removeAllCachedResponses()
        store.api.clearCatalogCache()
        ImageCache.default.clearDiskCache {
            Task { @MainActor in
                refreshSize()
                clearing = false
                store.succeeded()
            }
        }
    }
}

/// The searches the app keeps for its search fields, dropped on request. Only
/// those go: the cache, the session, the lists and every setting stay.
private struct SearchHistoryRow: View {
    @Environment(Store.self) private var store
    @State private var count = SearchRecents.values().count
    @State private var confirming = false

    private var detail: String {
        count == 0 ? "No searches kept" : "\(count) \(count == 1 ? "search" : "searches") kept"
    }

    var body: some View {
        Button(role: .destructive) {
            confirming = true
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("Clear Search History").foregroundStyle(.red)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .settingsRow()
        .confirmationDialog("Clear the searches kept on this device?", isPresented: $confirming) {
            Button("Clear Search History", role: .destructive) {
                SearchRecents.clear()
                count = 0
                store.succeeded()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The searches offered under a search field are dropped. Nothing else is touched.")
        }
        .onAppear { count = SearchRecents.values().count }
    }
}

/// AniList's sign-in in the app's own sheet. AniList sends the token to the
/// redirect URL of the client the build ships, which may be a custom scheme or a
/// page of its own, so the sheet reads the token from wherever the page lands:
/// the navigation it is about to make, the address it settled on, or the text of
/// the auth-pin page. The client ID now has to be right; its redirect does not
/// have to be one this app can name.
private struct AniListSignInScreen: View {
    @Environment(\.dismiss) private var dismiss
    let clientID: String
    let onToken: (String) -> Void

    private var startURL: URL? {
        var parts = URLComponents(string: "https://anilist.co/api/v2/oauth/authorize")
        parts?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "token"),
        ]
        return parts?.url
    }

    var body: some View {
        NavigationStack {
            Group {
                if let startURL {
                    AniListWebView(url: startURL) { token in
                        onToken(token)
                        dismiss()
                    }
                } else {
                    LedgerEmpty(
                        title: "No AniList client ID",
                        symbol: "person.crop.circle.badge.exclamationmark",
                        message: "This build has no AniList client ID.")
                }
            }
            .navigationTitle("AniList")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// AniList's page in a web view that hands the app the token instead of loading
/// the redirect. A redirect to a scheme the app owns cannot be loaded, so it is
/// read and cancelled; a page the client's redirect URL points at is read once
/// it settles; and the auth-pin page prints the token in its own text.
private struct AniListWebView: UIViewRepresentable {
    let url: URL
    let onToken: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onToken: onToken) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onToken: (String) -> Void
        private var finished = false

        init(onToken: @escaping (String) -> Void) {
            self.onToken = onToken
        }

        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url, let token = AniListCallback.token(in: url) {
                deliver(token)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished else { return }
            if let url = webView.url, let token = AniListCallback.token(in: url) {
                deliver(token)
                return
            }
            // The auth-pin page prints the token rather than putting it in the
            // address, so the page is asked for the text it shows.
            webView.evaluateJavaScript("location.href + '\\n' + document.body.innerText") {
                value, _ in
                guard let text = value as? String,
                    let token = AniListCallback.token(in: text) ?? AniListCallback.jwt(in: text)
                else { return }
                self.deliver(token)
            }
        }

        private func deliver(_ token: String) {
            guard !finished else { return }
            finished = true
            onToken(token)
        }
    }
}

/// A settings row: its badge and its title. A row names what it opens or sets
/// and nothing more, so the list scans as a set of titles instead of a wall of
/// lines that repeat the title under it.
private struct SettingsRow: View {
    var icon: String? = nil
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            if let icon { SettingsIcon(symbol: icon) }
            Text(title)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small rounded badge so the settings groups scan like the rest of the app.
private struct SettingsIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tint)
            .frame(width: 28, height: 28)
            .background(Palette.fill, in: .rect(cornerRadius: LedgerLayout.rowRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: LedgerLayout.rowRadius, style: .continuous)
                    .strokeBorder(Palette.hairline)
                    .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}

private extension View {
    func settingsRow() -> some View {
        listRowBackground(Palette.surface)
    }
}

/// Opens external links in a Safari sheet instead of leaving the app. Chosen
/// from Behavior → Open Links In-App.
@MainActor
enum InAppBrowser {
    /// Returns false when there is no foreground scene to present from, so the
    /// caller can fall back to opening the link outside the app.
    @discardableResult
    static func present(_ url: URL) -> Bool {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
            let root = scene.keyWindow?.rootViewController
        else { return false }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        let browser = SFSafariViewController(url: url)
        browser.dismissButtonStyle = .close
        let accent = AccentChoice(rawValue: UserDefaults.standard.string(forKey: SettingKey.accent) ?? "")
            ?? .white
        browser.preferredControlTintColor = UIColor(accent.color)
        browser.preferredBarTintColor = UIColor(Palette.sheet)
        top.present(browser, animated: true)
        return true
    }
}


/// A signed-in account's AniList lists, read-only: the entries grouped by kind
/// and status the way AniList holds them, with a Sync to bring them over again.
struct AniListListsScreen: View {
    let client: AniListClient
    @Environment(Store.self) private var store
    @AppStorage(SettingKey.titleLanguage) private var titleLanguage = TitleLanguage.english.rawValue
    /// A row's thumbnail follows Dynamic Type with its labels.
    @ScaledMetric(relativeTo: .subheadline) private var thumbnailWidth: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LedgerLayout.sectionGap) {
                if client.loading, client.entries.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 12) {
                            SkeletonBlock(height: 15, width: 70)
                            Spacer(minLength: 8)
                            SkeletonBlock(height: 14, width: 22)
                        }
                        .padding(.vertical, 8)
                        ForEach(0..<5, id: \.self) { index in
                            if index > 0 { Divider().overlay(Palette.hairline) }
                            HStack(alignment: .top, spacing: 10) {
                                SkeletonBlock(
                                    height: thumbnailWidth * 1.4, width: thumbnailWidth,
                                    radius: LedgerLayout.rowRadius)
                                VStack(alignment: .leading, spacing: 3) {
                                    SkeletonBlock(height: 15, width: 180)
                                    SkeletonBlock(height: 12, width: 110)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 5)
                        }
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading AniList lists")
                } else if client.entries.isEmpty, let message = client.message {
                    LedgerProblem(message: message) {
                        await client.sync(refresh: true)
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                } else if client.entries.isEmpty {
                    LedgerEmpty(
                        title: "No AniList entries yet", symbol: "list.bullet.rectangle",
                        message: "The entries on your AniList lists appear here."
                    ) {
                        Button("Sync AniList") { Task { await client.sync(refresh: true) } }
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                } else {
                    ForEach(Kind.allCases) { kind in
                        shelf(kind)
                    }
                }
            }
            .padding(.vertical, 18)
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("AniList")
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .refreshable { await client.sync(refresh: true) }
        .task { await client.sync() }
    }

    @ViewBuilder
    private func shelf(_ kind: Kind) -> some View {
        let entries = client.entries.filter { $0.kind == kind }
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                LedgerSectionTitle(kind.label)
                ForEach(Self.statuses(for: kind), id: \.self) { status in
                    let rows = entries.filter { $0.status == status }
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            // A group heading reads like the app's other list
                            // groups instead of a bare caption.
                            ListStatusHeader(
                                title: status, count: rows.count, expanded: true, partial: false,
                                isInteractive: false) {}
                            ForEach(rows) { entry in
                                row(entry)
                                if entry.id != rows.last?.id {
                                    Divider().overlay(Palette.hairline)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, LedgerLayout.inset)
        }
    }

    private func row(_ entry: AniListEntry) -> some View {
        let view = HStack(alignment: .top, spacing: 10) {
            Art(url: entry.image, symbol: entry.kind == .anime ? "film" : "book")
                .frame(width: thumbnailWidth, height: thumbnailWidth * 1.4)
                .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayName(for: titleLanguage))
                    .font(.subheadline)
                    .lineLimit(2)
                let details = [
                    entry.progressLabel,
                    entry.score > 0
                        ? Optional((entry.score / 10).ledgerDecimal(0...1)).map { "\($0)/10" } : nil,
                ].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
        return Group {
            // The mirror is read-only. Opening a row asks the catalog for the
            // details and shows them through the store's failure surface if the
            // title is not there; nothing here writes back to AniList.
            if let malID = entry.malID, malID > 0 {
                NavigationLink(value: Title(
                    malID: malID, kind: entry.kind,
                    name: entry.displayName(for: titleLanguage), image: entry.image
                )) {
                    view
                }
                .buttonStyle(LedgerTileButtonStyle())
            } else {
                view
            }
        }
    }

    /// AniList's own order of priorities, so a group keeps its place.
    private static func statuses(for kind: Kind) -> [String] {
        kind == .anime
            ? ["Watching", "Rewatching", "Plan to watch", "Completed", "On hold", "Dropped"]
            : ["Reading", "Rereading", "Plan to read", "Completed", "On hold", "Dropped"]
    }
}
