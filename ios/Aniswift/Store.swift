import SwiftUI
import WidgetKit

@MainActor
@Observable
final class Store {
    /// The catalog and MyAnimeList client. It is injected so list sync, feed
    /// paging and the cache paths can run against a stub in tests.
    let api: any APIClient
    var account: Account?
    var checking = true
    var message: String?
    /// The last catalog request and its row count, shown under About's widget
    /// diagnostics rather than in a page that found nothing to draw.
    var lastCatalogRequest: String?
    private(set) var organization = ListOrganization()
    private var savedLists: [Kind: SavedList] = [:]
    /// Every list row by title id, so a poster tile reads its saved row in one
    /// step: Discover draws ten shelves of fourteen tiles, and each tile used to
    /// walk up to a thousand rows on every pass.
    private(set) var entries: [Kind: [String: ListEntry]] = [:]
    private(set) var refreshingLists: Set<Kind> = []
    /// Kinds whose remaining pages are still being read behind the first one.
    /// A refresh of a short list finishes in a second while this read carries
    /// on, so a bar that watched `refreshingLists` alone disappeared and came
    /// back for one tab and not the other; both are read through `isReading`.
    private(set) var wholeListReads: Set<Kind> = []
    /// Why a kind's list could not be synced, so the list screen can offer a
    /// retry instead of drawing an empty list.
    private(set) var listFailures: [Kind: String] = [:]
    /// Kinds whose first page has been requested but has not finished loading.
    private(set) var pendingListLoads: Set<Kind> = []
    var friends: [Friend] = []
    var activity: [FriendUpdate] = []
    var friendMessage: String?
    var loadingFriends = false
    private(set) var friendFeedPage = 0
    private var checkedFriends = 0
    private var historyCursors: [FriendHistoryCursor] = []
    private(set) var profileStatuses: [String: PublicDataStatus] = [:]
    private(set) var feedStatus = PublicDataStatus()
    /// MyAnimeList's news feed, which the Feed's News tab draws: the first
    /// page, and each page after it as the scroll reaches the sentinel. The
    /// page is public, so the news is drawn with or without an account.
    private(set) var news: [NewsItem] = []
    private(set) var newsPages = 0
    private(set) var newsMore = false
    var newsMessage: String?
    var loadingNews = false
    /// The article bodies read this session, by the article's id: a page keeps
    /// its body, so coming back to an article draws it at once.
    private(set) var newsBodies: [Int: [NewsBlock]] = [:]
    /// Why an article's body could not be read, so its page says so and offers
    /// a retry rather than a blank page.
    private(set) var newsBodyMessages: [Int: String] = [:]
    private(set) var loadingNewsBody: Int?
    /// MyAnimeList's chapter and episode discussions, which the News tab
    /// draws under the articles while the reader is signed in: the new
    /// topics the official app draws in its home feed. The feed keeps the
    /// ones posted in the last week, so a thread revived from years ago is
    /// not drawn as a new topic; it draws the discussions of the reader's
    /// own anime and manga alone, and a visitor sees the news alone.
    private(set) var newsTopics: [NewsTopic] = []
    /// The work each discussion is about, by the subject the topic's title
    /// opens with, so a topic draws its poster and score from the catalog once.
    private(set) var newsTopicTitles: [String: Title] = [:]
    private(set) var loadingNewsTopics = false

    /// Set when a page of the feed could not be read, so the feed stops asking
    /// for a page that will not arrive until the reader refreshes it.
    private(set) var feedPageStalled = false
    /// The cursors are seeded for every friend and kind, so an older history
    /// page is still available even when the first page read every friend's
    /// recent updates; that keeps the scroll's next page alive on a small list.
    var hasMoreFriendActivity: Bool {
        !feedPageStalled && (checkedFriends < friends.count || !historyCursors.isEmpty)
    }

    private var profiles: [String: ProfileSnapshot] = [:]
    private var profileRequests: [String: Task<ProfileFetchOutcome, Never>] = [:]
    /// Bumped when something the app finished should answer with a haptic: a
    /// save that landed, a request that failed. The root attaches
    /// `.sensoryFeedback` to these, the one mechanism the app uses for touch
    /// feedback, so no view reaches for a UIKit generator of its own.
    private(set) var successSignal = 0
    private(set) var failureSignal = 0

    func succeeded() { successSignal += 1 }
    func failed() { failureSignal += 1 }
    /// When a profile's favorites last failed to load, so a read that failed is
    /// not asked for again on every open: the favorites page is the slow one to
    /// reach, and the page draws its totals at once when the shelves are left
    /// for the next try.
    private var favoritesFailedAt: [String: Date] = [:]
    private static let favoritesRetry: TimeInterval = 5 * 60
    private var publicBackoff: [String: PublicBackoff] = [:]
    private var publicRetryTasks: [String: Task<Void, Never>] = [:]
    private static let feedBackoffKey = "feed"
    private static let publicRetryDelays: [TimeInterval] = [15, 30, 60]
    /// One friend answers with a handful of updates, so a page is built from
    /// several friends: twelve per request group. The first page stops at one
    /// group while later pages, asked for by the scroll, can read more.
    private static let feedFriendBatch = 12
    private static let feedInitialBatchLimit = 1
    private static let feedBatchLimit = 4
    private static let feedOlderPageLimit = 2
    /// What one drawn page holds before the next one is asked for by scrolling.
    private static let feedPageTarget = 12
    /// A saved feed older than this is refreshed when the tab is opened. It is the
    /// same minute the public user data is kept for: a feed that was read ten
    /// minutes ago used to stay as it was when the tab came back, which read as
    /// the feed never updating.
    private static let feedWindow: TimeInterval = 60
    /// The discussions the feed draws: the ones posted in the last week. A
    /// forum list names the day a topic was posted rather than the moment,
    /// and the board lists threads revived from years ago under their old
    /// day, so the window keeps those out of the feed.
    private static let newsTopicWindow: TimeInterval = 7 * 24 * 60 * 60

    init() {
        api = API()
        reportWidgetFailure()
    }

    init(api: any APIClient) {
        self.api = api
    }

    var malFavorites: [Kind: [Title]] {
        account.flatMap { profile(for: $0.name).favorites?.value } ?? [:]
    }

    /// The favorite characters and people the profile page can draw, read from
    /// the same favorites payload as the anime and manga shelves.
    var malFavoriteCharacters: [CharacterReference] {
        account.flatMap { profile(for: $0.name).favoriteCharacters?.value } ?? []
    }

    var malFavoritePeople: [PersonReference] {
        account.flatMap { profile(for: $0.name).favoritePeople?.value } ?? []
    }

    func profile(for name: String) -> ProfileSnapshot {
        profiles[name.lowercased()] ?? ProfileSnapshot()
    }

    func profileStatus(for name: String) -> PublicDataStatus? {
        profileStatuses[name.lowercased()]
    }

    func loadProfile(_ name: String, refresh: Bool = false) async -> Bool {
        await loadProfile(name, refresh: refresh, userInitiated: refresh)
    }

    private func loadProfile(_ name: String, refresh: Bool, userInitiated: Bool) async -> Bool {
        let key = name.lowercased()
        let backoffKey = "profile:\(key)"
        if let pending = profileRequests[key] { return await pending.value.loaded }

        let cached = profile(for: name)
        // A pull is a request for fresh numbers, and so is an open after the
        // profile's own window has lapsed. Only a page opened inside the window
        // is answered from what is kept, so the Profile no longer goes quiet for
        // fifteen minutes after its last read.
        let needsStats = refresh || cached.stats?.isFresh != true || cached.stats?.value.hasDetailedStatistics != true
        let needsFavorites = refresh || (cached.favorites?.isFresh != true && !favoritesCooling(key))
        guard needsStats || needsFavorites else { return true }

        if userInitiated {
            clearPublicBackoff(backoffKey)
        } else if !canAttemptPublicRefresh(backoffKey) {
            // A backoff can only exist after a failure, so the note is already up.
            return false
        }

        let task = Task {
            await profileOutcome(for: name, refresh: refresh,
                                 needsStats: needsStats, needsFavorites: needsFavorites)
        }
        profileRequests[key] = task
        let outcome = await task.value
        profileRequests[key] = nil

        if outcome.loaded {
            clearPublicBackoff(backoffKey)
            profileStatuses[key] = nil
        } else {
            // The note is only drawn when the profile has nothing to draw: a
            // profile that fell back to the provider still has its figures.
            var status = profileStatuses[key] ?? PublicDataStatus()
            status.failure = outcome.failure
            status.savedAt = outcome.savedAt ?? status.savedAt
            profileStatuses[key] = status
            schedulePublicRetry(backoffKey) { [weak self] in
                _ = await self?.loadProfile(name, refresh: true, userInitiated: false)
            }
        }
        return outcome.loaded
    }

    private func profileOutcome(for name: String, refresh: Bool,
                                needsStats: Bool, needsFavorites: Bool) async -> ProfileFetchOutcome {
        async let statsResult = loadProfileStatsIfNeeded(name, refresh: refresh, needed: needsStats)
        async let favoritesResult = loadProfileFavoritesIfNeeded(name, refresh: refresh, needed: needsFavorites)

        var stale = false
        var failure: String?
        var providerFetchedAt: Date?
        var statsFailed = false
        var favoritesFailed = false

        // The totals are drawn the moment they land: the favorites page is the
        // slow one to reach, and a profile that holds its numbers back until
        // every shelf is in sits on a spinner for the slower read.
        switch await statsResult {
        case .success(.some(let fetch)):
            var updated = profile(for: name)
            updated.stats = CachedProfileValue(value: fetch.stats, savedAt: .now)
            profiles[name.lowercased()] = updated
            ProfileCache.write(profiles)
            // The statistics widget draws the totals, so it is rewritten when a
            // profile reads them rather than waiting for the next list edit.
            writeWidgetSnapshot()
            stale = stale || fetch.freshness.isStale
            providerFetchedAt = fetch.freshness.fetchedAt ?? providerFetchedAt
        case .success(.none):
            break
        case .failure(let error):
            // One read failing is not the profile failing: a friend whose
            // statistics could not be read still has their favorites, list and
            // friends, so the page draws those and its totals say they are
            // unknown rather than the page claiming it is unavailable.
            statsFailed = true
            failure = failureMessage(error)
        }

        switch await favoritesResult {
        case .success(.some(let fetch)):
            var updated = profile(for: name)
            updated.favorites = CachedProfileValue(value: fetch.favorites, savedAt: .now)
            updated.favoriteCharacters = CachedProfileValue(value: fetch.characters, savedAt: .now)
            updated.favoritePeople = CachedProfileValue(value: fetch.people, savedAt: .now)
            profiles[name.lowercased()] = updated
            ProfileCache.write(profiles)
            stale = stale || fetch.freshness.isStale
            providerFetchedAt = fetch.freshness.fetchedAt ?? providerFetchedAt
            favoritesFailedAt[name.lowercased()] = nil
        case .success(.none):
            break
        case .failure(let error):
            favoritesFailed = true
            favoritesFailedAt[name.lowercased()] = .now
            failure = failureMessage(error)
        }

        // The page is only unavailable when neither part could be drawn.
        let loaded = !(statsFailed && favoritesFailed)
        let updated = profile(for: name)
        let savedAt = [updated.stats?.savedAt, updated.favorites?.savedAt].compactMap { $0 }.min()
        return ProfileFetchOutcome(loaded: loaded, stale: stale,
                                   savedAt: providerFetchedAt ?? savedAt, failure: failure)
    }

    private struct ProfileStatsFetch {
        let stats: ProfileStats
        let freshness: CatalogFreshness
    }

    private struct ProfileFavoritesFetch {
        let favorites: [Kind: [Title]]
        let characters: [CharacterReference]
        let people: [PersonReference]
        let freshness: CatalogFreshness
    }

    private struct ProfileFetchOutcome {
        let loaded: Bool
        let stale: Bool
        let savedAt: Date?
        let failure: String?
    }

    private struct PublicBackoff {
        var attempts = 0
        var nextAttempt: Date?
    }

    private func loadProfileStatsIfNeeded(_ name: String, refresh: Bool, needed: Bool) async -> Result<ProfileStatsFetch?, Error> {
        guard needed else { return .success(nil) }
        return await loadProfileStats(name, refresh: refresh)
    }

    private func loadProfileFavoritesIfNeeded(_ name: String, refresh: Bool, needed: Bool) async -> Result<ProfileFavoritesFetch?, Error> {
        guard needed else { return .success(nil) }
        return await loadProfileFavorites(name, refresh: refresh)
    }

    private func loadProfileStats(_ name: String, refresh: Bool) async -> Result<ProfileStatsFetch?, Error> {
        // The profile page is read first, because it carries both kinds and the
        // current figures; the public provider only had a copy a week old to
        // give. A page that does not load falls back to the account's own
        // statistics when the profile is the reader's own, and then to the
        // provider, so a profile's totals are never left out because a page
        // could not be read.
        if let scraped = try? await api.profileStatistics(for: name) {
            return .success(ProfileStatsFetch(stats: scraped, freshness: CatalogFreshness()))
        }
        if account?.name.caseInsensitiveCompare(name) == .orderedSame {
            // The page is the one source that carries both kinds with their
            // days, so a page that does not load leaves the reader's own
            // figures to the API and to their own list: MyAnimeList publishes
            // anime statistics to `users/@me` and no manga statistics at all,
            // and the reader's manga list names the manga side.
            async let anime = api.myStatistics()
            async let manga = api.myMangaStats()
            let own = try? await anime
            let list = try? await manga
            if let own {
                let stats = ProfileStats(
                    animeCount: own.animeCount, mangaCount: list?.mangaCount,
                    daysWatched: own.daysWatched, chaptersRead: list?.chaptersRead,
                    animeDetails: own.animeDetails, mangaDetails: list?.mangaDetails)
                return .success(ProfileStatsFetch(stats: stats, freshness: CatalogFreshness()))
            }
        }
        do {
            let response = try await api.catalog("users/\(name)/statistics", [], refresh: refresh)
            guard let data: Fields = response.read("data"), let stats = ProfileStats(data) else {
                return .failure(APIError(status: 0, message: "The profile statistics could not be read."))
            }
            return .success(ProfileStatsFetch(stats: stats, freshness: CatalogFreshness(response.read("meta"))))
        } catch {
            return .failure(error)
        }
    }

    private func loadProfileFavorites(_ name: String, refresh: Bool) async -> Result<ProfileFavoritesFetch?, Error> {
        // The favorites page is read first, all four rails from the one page,
        // so a favorite added on MyAnimeList is drawn without waiting for a
        // copy. A page the request cannot reach falls back to the provider, so
        // the shelves are never left out because of a failed request.
        if let scraped = try? await api.profileFavorites(for: name) {
            await resolveNames(in: scraped.titles.values.flatMap { $0 })
            return .success(ProfileFavoritesFetch(
                favorites: scraped.titles, characters: scraped.characters,
                people: scraped.people, freshness: CatalogFreshness()))
        }
        do {
            let response = try await api.catalog("users/\(name)/favorites", [], refresh: refresh)
            guard let data: Fields = response.read("data") else {
                return .failure(APIError(status: 0, message: "The profile favorites could not be read."))
            }
            let favorites = Dictionary(uniqueKeysWithValues: Kind.allCases.map { kind in
                let entries: [Fields] = data.read(kind.rawValue) ?? []
                return (kind, entries.compactMap { Title($0, kind: kind) })
            })
            // A profile's favorite rails are Edge rows, so their names are
            // resolved in a batch before the shelves are drawn.
            await resolveNames(in: favorites.values.flatMap { $0 })
            let characters: [Fields] = data.read("characters") ?? []
            let people: [Fields] = data.read("people") ?? []
            return .success(ProfileFavoritesFetch(
                favorites: favorites,
                characters: characters.compactMap(CharacterReference.init),
                people: people.compactMap(PersonReference.init),
                freshness: CatalogFreshness(response.read("meta"))))
        } catch {
            return .failure(error)
        }
    }

    private func failureMessage(_ error: Error) -> String {
        plainMessage(error, fallback: "Some public profile details are unavailable.")
    }

    /// Whether a profile's favorites failed too recently to be asked for again.
    private func favoritesCooling(_ key: String) -> Bool {
        guard let failedAt = favoritesFailedAt[key] else { return false }
        return Date().timeIntervalSince(failedAt) < Self.favoritesRetry
    }

    private func canAttemptPublicRefresh(_ key: String) -> Bool {
        guard let next = publicBackoff[key]?.nextAttempt else { return true }
        // Let a scheduled retry run even if its sleep wakes a moment early.
        return Date() >= next.addingTimeInterval(-1)
    }

    private func clearPublicBackoff(_ key: String) {
        publicBackoff[key] = nil
        publicRetryTasks[key]?.cancel()
        publicRetryTasks[key] = nil
    }

    private func schedulePublicRetry(_ key: String, retry: @escaping @MainActor () async -> Void) {
        var backoff = publicBackoff[key] ?? PublicBackoff()
        backoff.attempts += 1
        guard backoff.attempts <= Self.publicRetryDelays.count else {
            backoff.nextAttempt = .distantFuture
            publicBackoff[key] = backoff
            return
        }
        let delay = Self.publicRetryDelays[backoff.attempts - 1]
        backoff.nextAttempt = Date().addingTimeInterval(delay)
        publicBackoff[key] = backoff
        publicRetryTasks[key]?.cancel()
        publicRetryTasks[key] = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await retry()
        }
    }

    private var accountGeneration = UUID()
    private var listRevisions: [Kind: Int] = [:]
    private var pagingLists: Set<Kind> = []
    /// The most pages a list reads on its own: about five thousand rows, so a
    /// very long list stops there and offers its next page instead.
    private static let listPageLimit = 50

    var lists: [Kind: [ListEntry]] { savedLists.mapValues(\.items) }
    var nextList: [Kind: Int] { savedLists.compactMapValues { $0.more ? $0.page + 1 : nil } }

    /// The last answer each catalog page gave, kept beside the view that asked for
    /// it: a screen rebuilt while its request was in flight started over from
    /// nothing, which left a studio page empty after the provider had answered.
    private var catalogAnswers: [String: Page<Title>] = [:]

    /// The page a request already answered in this session, when it has.
    func catalogAnswer(_ key: String) -> Page<Title>? { catalogAnswers[key] }

    /// Keeps an answer for the next screen that asks the same question.
    func remember(_ page: Page<Title>, key: String) { catalogAnswers[key] = page }

    func restoreListSnapshot(_ cache: ListCache) {
        account = cache.account
        savedLists = cache.lists
        entries = cache.lists.mapValues { Self.index($0.items) }
    }

    func restore(cache: ListCache? = nil) async {
        guard api.hasSession else { checking = false; return }
        // The saved snapshots are read and decoded off the main actor: the list,
        // the feed and the profiles are a few hundred KB of JSON together, and
        // the first screen should not wait for their parse.
        let saved: ListCache?
        if let cache {
            saved = cache
        } else {
            saved = await Task.detached { ListCache.read() }.value
        }
        if profiles.isEmpty {
            profiles = await Task.detached { ProfileCache.read() }.value
        }
        if let saved {
            restoreListSnapshot(saved)
            organization = readOrganization(for: saved.account)
            restoreFriendFeed(for: saved.account, cache: await Self.readFriendFeed())
            checking = false
            // The widgets read the file, not the app, so a saved list is written
            // out before any list is read again: a card added after a launch used
            // to say there was nothing to draw while the app held its rows.
            writeWidgetSnapshot()
        }
        let generation = accountGeneration
        do {
            let user = try await api.session()
            guard accountGeneration == generation else { return }
            setAccount(user)
            checking = false
            await loadLists(force: true)
        } catch {
            guard accountGeneration == generation else { return }
            checking = false
            if !api.hasSession { setAccount(nil) }
            if account == nil { message = plainMessage(error, fallback: "Could not check your session.") }
        }
    }

    func connected(_ user: Account) async {
        let cache = await Task.detached { ListCache.read() }.value
        setAccount(user)
        if profiles.isEmpty {
            profiles = await Task.detached { ProfileCache.read() }.value
        }
        if let cache, cache.account.id == user.id, savedLists.isEmpty {
            savedLists = cache.lists
            entries = cache.lists.mapValues { Self.index($0.items) }
            ListCache(account: user, lists: savedLists).write()
        }
        await loadLists(force: true)
    }

    func disconnect() {
        do {
            try api.signOut()
            setAccount(nil)
        } catch { message = plainMessage(error, fallback: "Could not sign out.") }
    }

    private func setAccount(_ user: Account?) {
        if account?.id != user?.id || user == nil {
            accountGeneration = UUID()
            organization = user.map { readOrganization(for: $0) } ?? ListOrganization()
            listRevisions = [:]
            pagingLists = []
            refreshingLists = []
            listFailures = [:]
            pendingListLoads = []
            savedLists = [:]
            entries = [:]
            activity = []
            friends = []
            checkedFriends = 0
            friendFeedPage = 0
            historyCursors = []
            loadingFriends = false
            friendMessage = nil
            profileStatuses = [:]
            favoritesFailedAt = [:]
            feedStatus = PublicDataStatus()
            feedPageStalled = false
            publicBackoff = [:]
            for task in publicRetryTasks.values { task.cancel() }
            publicRetryTasks = [:]
            ListCache.remove()
            if let user {
                restoreFriendFeed(for: user)
            } else {
                FriendFeedCache.remove()
            }
        }
        account = user
    }

    /// The saved friends feed, read off the main actor: the snapshot carries
    /// the friends and their activity rows, the largest JSON the app reads back
    /// at launch.
    nonisolated private static func readFriendFeed() async -> FriendFeedCache? {
        await Task.detached { FriendFeedCache.read() }.value
    }

    private func restoreFriendFeed(for user: Account, cache: FriendFeedCache? = nil) {
        guard let cache = cache ?? FriendFeedCache.read() else { return }
        guard cache.accountID == user.id else {
            FriendFeedCache.remove()
            return
        }
        friends = cache.friends
        activity = cache.activity
        checkedFriends = cache.checkedFriends
        historyCursors = cache.historyCursors
        friendFeedPage = cache.page
        feedStatus = PublicDataStatus(savedAt: cache.savedAt)
    }

    /// A row as its English name when one is known, so a list draws the names a
    /// batch already answered instead of a placeholder or an original title.
    func named(_ title: Title) -> Title {
        api.cachedTitle(title) ?? title
    }

    /// English names for the rows a screen is about to draw: one request per
    /// fifty titles and one per kind, instead of a detail request per row as
    /// each one appears. A row the batch did not name is left to its own
    /// lookup, because that request answers whether a title has no English name
    /// at all.
    func resolveNames(in titles: [Title]) async {
        var pending: [Kind: [Int]] = [:]
        for title in unique(titles) where title.needsTitleLookup && !api.isNameResolved(title) {
            pending[title.kind, default: []].append(title.malID)
        }
        guard !pending.isEmpty else { return }
        // One batch per kind, both in flight at once.
        await withTaskGroup(of: Void.self) { group in
            for (kind, ids) in pending {
                group.addTask { _ = await self.api.titleNames(ids, kind: kind) }
            }
            for await _ in group {}
        }
    }

    private func saveFriendFeed() {
        guard let account else { return }
        FriendFeedCache(accountID: account.id, friends: friends, activity: activity,
                        checkedFriends: checkedFriends, historyCursors: historyCursors,
                        page: friendFeedPage, savedAt: .now).write()
        feedStatus.savedAt = .now
    }

    func handle(_ error: Error) {
        failed()
        if (error as? APIError)?.status == 401 { disconnect() }
        message = plainMessage(error, fallback: "Could not finish that request.")
    }

    func listIsSyncing(_ kind: Kind) -> Bool {
        pendingListLoads.contains(kind) || refreshingLists.contains(kind) || pagingLists.contains(kind)
    }

    func lastListSync(_ kind: Kind) -> Date? { savedLists[kind]?.lastSyncedAt }

    func loadLists(force: Bool = false) async {
        let generation = accountGeneration
        let pending = Kind.allCases.filter { !pendingListLoads.contains($0) && (force || savedLists[$0] == nil) }
        guard !pending.isEmpty else { return }
        pendingListLoads.formUnion(pending)
        for kind in pending {
            guard accountGeneration == generation else { return }
            defer { if accountGeneration == generation { pendingListLoads.remove(kind) } }
            do {
                try await refreshList(kind)
                // The rest of the list is read behind its first page, so a
                // list arrives whole instead of one page per scroll to its end.
                Task { await loadWholeList(kind, generation: generation) }
            }
            catch {
                // A list refresh cancelled by navigation is not a failure worth alerting.
                guard !Task.isCancelled, !(error is CancellationError) else { continue }
                if accountGeneration == generation {
                    listFailures[kind] = failureMessage(error)
                    if (error as? APIError)?.status == 401 || savedLists[kind] == nil {
                        handle(error)
                    }
                }
            }
        }
    }

    private func refreshList(_ kind: Kind) async throws {
        guard account != nil, !refreshingLists.contains(kind) else { return }
        let generation = accountGeneration
        refreshingLists.insert(kind)
        defer {
            if accountGeneration == generation { refreshingLists.remove(kind) }
        }
        // A page read already in flight would write over this one, so the refresh
        // waits for it to land instead of returning: a pull on a list that was
        // still paging did nothing at all, which is why one tab refreshed and the
        // other did not. The wait is bounded, because a list that pages without
        // stopping would otherwise keep the refresh from ever starting.
        var waited = 0
        while pagingLists.contains(kind) {
            if Task.isCancelled || accountGeneration != generation || waited >= 50 { break }
            waited += 1
            try await Task.sleep(for: .milliseconds(40))
        }

        // Fetch the loaded range as a unit so entries that move between pages stay consistent.
        repeat {
            let revision = listRevisions[kind, default: 0]
            let lastPage = max(1, savedLists[kind]?.page ?? 0)
            var items: [ListEntry] = []
            var page = 1
            while true {
                let result = try await api.list(kind, page: page)
                guard accountGeneration == generation else { return }
                if listRevisions[kind, default: 0] != revision { break }
                items.append(contentsOf: result.items)
                if page == lastPage || !result.more {
                    // The names are resolved before the list is published, so
                    // every row shows its English title as it is drawn.
                    await resolveNames(in: items.map(\.title))
                    guard accountGeneration == generation else { return }
                    guard listRevisions[kind, default: 0] == revision else { break }
                    publishListPage(kind, items: unique(items), page: page, more: result.more)
                    return
                }
                page += 1
            }
            // A saved edit arrived mid-sync. Start again with fresh pages.
        } while !Task.isCancelled
    }

    func loadList(_ kind: Kind, page: Int) async throws {
        guard account != nil, !refreshingLists.contains(kind), !pagingLists.contains(kind),
              page == nextList[kind] else { return }
        let generation = accountGeneration
        if savedLists[kind]?.needsReconciliation == true {
            try await refreshList(kind)
            guard accountGeneration == generation, page == nextList[kind],
                  savedLists[kind]?.needsReconciliation == false, !pagingLists.contains(kind) else { return }
        }
        let revision = listRevisions[kind, default: 0]
        pagingLists.insert(kind)
        defer {
            if accountGeneration == generation { pagingLists.remove(kind) }
        }
        let result = try await api.list(kind, page: page)
        guard accountGeneration == generation, listRevisions[kind, default: 0] == revision else { return }
        let previous = savedLists[kind]?.items ?? []
        await resolveNames(in: result.items.map(\.title))
        guard accountGeneration == generation, listRevisions[kind, default: 0] == revision else { return }
        publishListPage(kind, items: unique(previous + result.items), page: page, more: result.more)
    }

    /// Reads every page a list has left, once its first page has been drawn, and
    /// publishes it once. The pages used to replace the list, re-encode its
    /// snapshot and redraw every row one at a time, so a long list paid that cost
    /// fifty times and the rows moved under the reader's thumb while it ran. The
    /// pages go one at a time because the client already serialises
    /// authenticated requests. A page that fails publishes the pages read before
    /// it, records the failure, keeps the failed page offered and stops the run,
    /// a page that adds nothing ends it and clears the offer, a cancelled run
    /// publishes nothing, and a very long list stops at `listPageLimit` pages
    /// with its next page still offered.
    private func loadWholeList(_ kind: Kind, generation: UUID) async {
        guard let saved = savedLists[kind], saved.more, !wholeListReads.contains(kind) else { return }
        wholeListReads.insert(kind)
        defer { wholeListReads.remove(kind) }
        var items = saved.items
        var page = saved.page
        var more = saved.more
        var pages = 0
        while !Task.isCancelled, accountGeneration == generation, pages < Self.listPageLimit, more {
            pages += 1
            let revision = listRevisions[kind, default: 0]
            let result: Page<ListEntry>
            do {
                result = try await api.list(kind, page: page + 1)
            } catch {
                guard accountGeneration == generation, !Task.isCancelled, !(error is CancellationError) else { return }
                // The pages read before the failure are published and the page
                // that failed stays offered: one bad answer does not throw away
                // the rows already read or the retry the list shows. A change
                // made while that page was in flight is kept, the way the page
                // that succeeded keeps it.
                guard listRevisions[kind, default: 0] == revision else { return }
                updateList(
                    kind,
                    SavedList(
                        items: items, page: page, more: true,
                        lastSyncedAt: savedLists[kind]?.lastSyncedAt))
                listFailures[kind] = failureMessage(error)
                if (error as? APIError)?.status == 401 { handle(error) }
                return
            }
            guard accountGeneration == generation, listRevisions[kind, default: 0] == revision else { return }
            // The names are resolved before the list is published, so every row
            // shows its English title as it is drawn.
            await resolveNames(in: result.items.map(\.title))
            guard accountGeneration == generation, listRevisions[kind, default: 0] == revision else { return }
            let before = items.count
            items = unique(items + result.items)
            page += 1
            more = result.more
            // A page that moved the list nowhere ends the run and stops the list
            // offering that page: a provider that keeps reporting another page
            // while repeating the rows it already sent would otherwise spend the
            // whole cap on duplicates.
            guard items.count > before else {
                more = false
                break
            }
        }
        guard accountGeneration == generation, !Task.isCancelled else { return }
        updateList(
            kind,
            SavedList(
                items: items, page: page, more: more,
                lastSyncedAt: more ? savedLists[kind]?.lastSyncedAt : .now))
    }

    func change(_ title: Title, _ change: ListChange?) async throws {
        guard account != nil else { return }
        let generation = accountGeneration
        let response = try await api.save(title, change: change)
        guard accountGeneration == generation else { return }
        let kind = title.kind
        listRevisions[kind, default: 0] += 1
        var snapshot = savedLists[kind] ?? SavedList(items: [], page: 0, more: true)
        snapshot.needsReconciliation = snapshot.more
        let previous = snapshot.items.first { $0.id == title.id }
        snapshot.items.removeAll { $0.id == title.id }
        if let change, let response {
            let savedTitle = previous?.title.fillingTitleAndImage(from: title) ?? title
            snapshot.items.insert(ListEntry(response, title: savedTitle, fallback: change, previous: previous), at: 0)
        }
        updateList(kind, snapshot)
        // The change is carried to AniList, one way: AniList never writes back,
        // so an entry edited there cannot overwrite this one.
        Task { await AniListClient.shared.push(title, change: change) }
    }

    func organize(_ title: Title, lists selected: Set<UUID>, adding newLists: [CustomTitleList],
                  hidden: Bool, accountID: Int) {
        guard account?.id == accountID else { return }
        var updated = organization
        updated.lists += newLists
        for index in updated.lists.indices {
            let contains = updated.lists[index].titles.contains { $0.id == title.id }
            if selected.contains(updated.lists[index].id) {
                if !contains { updated.lists[index].titles.append(title) }
            } else if contains {
                updated.lists[index].titles.removeAll { $0.id == title.id }
            }
        }
        if hidden { updated.hidden.insert(title.id) }
        else { updated.hidden.remove(title.id) }
        guard let data = try? JSONEncoder().encode(updated) else { return }
        UserDefaults.standard.set(data, forKey: organizationKey(accountID))
        organization = updated
    }

    private func organizationKey(_ accountID: Int) -> String { "aniswift.organization.v1.\(accountID)" }

    private func readOrganization(for user: Account) -> ListOrganization {
        guard let data = UserDefaults.standard.data(forKey: organizationKey(user.id)) else { return ListOrganization() }
        return (try? JSONDecoder().decode(ListOrganization.self, from: data)) ?? ListOrganization()
    }

    private func publishListPage(_ kind: Kind, items: [ListEntry], page: Int, more: Bool) {
        listFailures[kind] = nil
        updateList(kind, SavedList(items: items, page: page, more: more,
                                   lastSyncedAt: more ? savedLists[kind]?.lastSyncedAt : .now))
    }

    private func updateList(_ kind: Kind, _ snapshot: SavedList) {
        guard let account else { return }
        guard savedLists[kind] != snapshot else { return }
        savedLists[kind] = snapshot
        entries[kind] = Self.index(snapshot.items)
        ListCache(account: account, lists: savedLists).write()
        scheduleWidgetSnapshot()
    }

    /// A whole list is read a page at a time, so the widget's rows are written
    /// once a burst of pages has settled: every page used to write the file and
    /// reload every timeline, which is the cost a pull-to-refresh paid fifty
    /// times over.
    private var widgetWrite: Task<Void, Never>?

    private func scheduleWidgetSnapshot() {
        widgetWrite?.cancel()
        widgetWrite = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.writeWidgetSnapshot()
        }
    }

    /// Keeps the widget's rows beside the list's own snapshot: the three most
    /// recently updated entries of each kind, named as the reader has chosen to
    /// read them, so a widget shows what the app would.
    private func writeWidgetSnapshot() {
        let language =
            UserDefaults.standard.string(forKey: SettingKey.titleLanguage)
            ?? TitleLanguage.english.rawValue
        var widget = WidgetSnapshot()
        for kind in Kind.allCases {
            let entries: [ListEntry] = savedLists[kind]?.items ?? []
            let recent: [ListEntry] = Array(entries.sorted { $0.updated > $1.updated }.prefix(3))
            let rows: [WidgetRow] = recent.map { entry in
                Self.widgetRow(entry, kind: kind, language: language)
            }
            if kind == .anime { widget.anime = rows } else { widget.manga = rows }
        }
        // The Next Episode card draws the run the reader is on, not the last
        // thing they touched: a completed title still on the air is not what
        // they are watching.
        let animeEntries: [ListEntry] = savedLists[.anime]?.items ?? []
        let watchingEntries: [ListEntry] = animeEntries.filter {
            $0.status.lowercased() == "watching"
        }
        let watching: [ListEntry] = Array(watchingEntries.sorted { $0.updated > $1.updated }.prefix(3))
        let watchingRows: [WidgetRow] = watching.map { entry in
            Self.widgetRow(entry, kind: .anime, language: language)
        }
        widget.watching = watchingRows
        if let account, let stats = profile(for: account.name).stats?.value {
            widget.stats = WidgetStats(
                animeCount: stats.animeCount, mangaCount: stats.mangaCount,
                daysWatched: stats.daysWatched, chaptersRead: stats.chaptersRead)
        }
        widget.write()
        // The widgets read the file, not the app, so they are asked to redraw
        // when it changes rather than waiting for their own timeline.
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// One row of a widget, named as the reader has chosen to read titles.
    private static func widgetRow(_ entry: ListEntry, kind: Kind, language: String) -> WidgetRow {
        WidgetRow(
            id: entry.id, malID: entry.title.malID, kind: kind.rawValue,
            name: entry.title.displayName(for: language), image: entry.title.image,
            progress: entry.progress, total: entry.title.total)
    }

    /// A widget cannot raise an alert, so a tap it could not complete is written
    /// into the snapshot. The app says it once, at launch, and clears it — the
    /// failure the app reports is the same bottom-edge notice as its own.
    private func reportWidgetFailure() {
        guard let widget = WidgetSnapshot.read(), let failure = widget.failedWrite else { return }
        message = "Could not add \(failure.name) from the widget."
        var cleared = widget
        cleared.failedWrite = nil
        cleared.write()
    }

    /// Every row of a list by title id, for a poster tile's lookup.
    private static func index(_ items: [ListEntry]) -> [String: ListEntry] {
        Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    func loadFriends(reset: Bool = false) async {
        await loadFriends(reset: reset, userInitiated: reset)
    }

    /// What the Feed tab does when it opens: a saved page is drawn at once, and
    /// it is refreshed when it is older than the feed's window, or when the last
    /// load left nothing to page from — so a thin snapshot from an earlier run
    /// cannot keep the feed short for good.
    func openFeed() async {
        guard account != nil, !loadingFriends else { return }
        if friendFeedPage == 0 {
            await loadFriends()
            return
        }
        if let savedAt = feedStatus.savedAt, Date().timeIntervalSince(savedAt) < Self.feedWindow,
            hasMoreFriendActivity || !activity.isEmpty
        {
            return
        }
        await loadFriends(reset: true, userInitiated: false)
    }

    /// Loads a page of MyAnimeList's news: the first page for a reset, and the
    /// next page for a scroll to the sentinel. A page that fails keeps the
    /// articles already drawn and says why above them; a first page that fails
    /// is drawn as the one problem panel.
    func loadNews(reset: Bool = false, refresh: Bool = false) async {
        guard !loadingNews else { return }
        loadingNews = true
        defer { loadingNews = false }
        let page = reset ? 1 : newsPages + 1
        do {
            let result = try await api.newsPage(page, refresh: refresh)
            guard !Task.isCancelled else { return }
            newsPages = page
            newsMore = result.more
            news = reset ? result.items : uniqueNews(news + result.items)
            newsMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            newsMessage = plainMessage(error, fallback: "Could not load the news.")
        }
    }

    private func uniqueNews(_ items: [NewsItem]) -> [NewsItem] {
        var seen = Set<Int>()
        return items.filter { seen.insert($0.id).inserted }
    }

    /// Reads the body of one news article, once: the page keeps it, so the
    /// article opens at once when the reader comes back to it. A body that
    /// could not be read leaves the article with the reason and a retry.
    func loadNewsBody(_ item: NewsItem) async {
        guard newsBodies[item.id] == nil, loadingNewsBody != item.id else { return }
        loadingNewsBody = item.id
        defer { if loadingNewsBody == item.id { loadingNewsBody = nil } }
        do {
            let blocks = try await api.newsBody(item.id)
            guard !Task.isCancelled else { return }
            newsBodies[item.id] = blocks
            newsBodyMessages[item.id] = nil
        } catch {
            guard !Task.isCancelled else { return }
            newsBodyMessages[item.id] = plainMessage(error, fallback: "Could not load the article.")
        }
    }

    /// Reads the chapter and episode discussions MyAnimeList's forum lists,
    /// the new topics the official app draws in its news feed, while the
    /// reader is signed in: the feed draws the ones posted in the last
    /// week and about the reader's own anime and manga alone, and a
    /// visitor sees the news alone. A forum page that cannot be read
    /// leaves the news list as it was rather than drawing a failure over
    /// the articles it already shows.
    func loadNewsTopics() async {
        guard account != nil else {
            newsTopics = []
            return
        }
        guard !loadingNewsTopics else { return }
        loadingNewsTopics = true
        defer { loadingNewsTopics = false }
        do {
            let topics = try await api.forumTopics()
            guard !Task.isCancelled else { return }
            let cutoff = Date().addingTimeInterval(-Self.newsTopicWindow)
            newsTopics = topics.filter { $0.createdAt >= cutoff }
        } catch {
            guard !Task.isCancelled else { return }
            newsTopics = []
        }
    }

    /// Whether a discussion is about one of the reader's own anime or manga:
    /// the work its title opens with is in the list the discussion's kind
    /// reads, in any of the names that entry carries. The feed draws those
    /// discussions alone — the way the official app draws the topics of the
    /// titles the reader keeps — so a thread about a work the reader does
    /// not keep is left out.
    func newsTopicIsMine(_ topic: NewsTopic) -> Bool {
        guard let kind = topic.kind else { return false }
        return lists[kind]?.contains { matches(subject: topic.subject, title: $0.title) } == true
    }

    /// The work a chapter or an episode discussion is about: the reader's own
    /// list row when it holds one, or the catalog's answer once the subject
    /// the topic's title opens with is looked up.
    func newsTopicTitle(_ topic: NewsTopic) -> Title? {
        guard let kind = topic.kind else { return nil }
        if let title = newsTopicTitles[topic.subject.lowercased()] { return title }
        return lists[kind]?.first { matches(subject: topic.subject, title: $0.title) }?.title
    }

    /// Looks the work a discussion is about up in the catalog, once: the
    /// topic draws the work's poster and score the way the catalog answers
    /// for it.
    func loadNewsTopicTitle(_ topic: NewsTopic) async {
        guard account != nil, let kind = topic.kind else { return }
        let key = topic.subject.lowercased()
        guard newsTopicTitles[key] == nil else { return }
        if lists[kind]?.contains(where: { matches(subject: topic.subject, title: $0.title) }) == true {
            return
        }
        do {
            let result = try await api.catalog(kind.rawValue, [
                URLQueryItem(name: "q", value: topic.subject),
                URLQueryItem(name: "limit", value: "1"),
            ], refresh: false)
            guard !Task.isCancelled else { return }
            let title = catalogPage(result, kind: kind).items.first {
                matches(subject: topic.subject, title: $0)
            }
            if let title { newsTopicTitles[key] = title }
        } catch {
            // A lookup that fails leaves the topic's own glyph; the row is
            // still there to open on MyAnimeList.
        }
    }

    /// Whether a title is the work a topic's subject names, in any of the
    /// names the title carries: the discussion titles are written in the
    /// title's own name, so the two are compared in lower case.
    private func matches(subject: String, title: Title) -> Bool {
        let wanted = subject.lowercased()
        return [title.name, title.original, title.englishName, title.japaneseName]
            .compactMap { $0?.lowercased() }
            .contains(wanted)
    }

    private func loadFriends(reset: Bool, userInitiated: Bool) async {
        guard let user = account, !loadingFriends else { return }
        let generation = accountGeneration
        loadingFriends = true
        defer { if accountGeneration == generation { loadingFriends = false } }

        if userInitiated {
            clearPublicBackoff(Self.feedBackoffKey)
        } else if !canAttemptPublicRefresh(Self.feedBackoffKey) {
            friendMessage = feedStatus.failure
            return
        }
        friendMessage = nil
        if reset { feedPageStalled = false }

        if !reset, friendFeedPage > 0, checkedFriends >= friends.count {
            await loadOlderFriendActivity(generation: generation)
            return
        }

        do {
            let refreshedFriends: [Friend]
            var stale = false
            var providerFetchedAt: Date?
            if reset || friends.isEmpty {
                let loaded = try await friendList(user, refresh: reset)
                refreshedFriends = loaded.friends
                stale = loaded.freshness.isStale
                providerFetchedAt = loaded.freshness.fetchedAt
            } else {
                refreshedFriends = friends
            }
            guard !Task.isCancelled, accountGeneration == generation else { return }

            // Every friend's lists are seeded at page one, so a page that recent
            // activity cannot fill can be filled from them instead.
            var cursors =
                reset || friendFeedPage == 0
                ? refreshedFriends.flatMap { friend in
                    Kind.allCases.map { FriendHistoryCursor(friend: friend, kind: $0, page: 1) }
                }
                : historyCursors
            // One friend answers with a handful of updates, so a page built from
            // one group of friends reads as a feed with nothing in it. Keep asking
            // while the page is thin, up to four groups, and stop as soon as it
            // holds enough rows to scroll.
            var start = reset ? 0 : checkedFriends
            var updates: [FriendUpdate] = []
            var failures = 0
            var batches = 0
            // A first page is one group of friends, drawn as soon as it lands.
            // Later pages are asked for by the scroll and can read up to four
            // groups until they hold a screenful.
            let batchLimit = friendFeedPage == 0 || reset ? Self.feedInitialBatchLimit : Self.feedBatchLimit
            while batches < batchLimit, start < refreshedFriends.count {
                let batch = Array(refreshedFriends.dropFirst(start).prefix(Self.feedFriendBatch))
                guard !batch.isEmpty else { break }
                let result = await loadRecentFriendActivity(batch, refresh: reset)
                guard !Task.isCancelled, accountGeneration == generation else { return }
                start += batch.count
                batches += 1
                updates += result.updates
                failures += result.failures
                stale = stale || result.stale
                providerFetchedAt = result.fetchedAt ?? providerFetchedAt
                if unique(updates).count >= Self.feedPageTarget { break }
            }

            // Recent activity is only a friend's last few entries. On a page
            // asked for by the scroll, a thin answer is filled from their list
            // pages before it is drawn; the first page is drawn as it is so the
            // feed does not build the whole history before the first frame.
            let wantsOlderPages = friendFeedPage > 0 && !reset
            var olderPages = 0
            while wantsOlderPages, unique(updates).count < Self.feedPageTarget,
                  olderPages < Self.feedOlderPageLimit,
                  let older = await loadOlderActivity(cursors)
            {
                guard !Task.isCancelled, accountGeneration == generation else { return }
                cursors = older.cursors
                updates += older.updates
                olderPages += 1
            }

            // Keep the snapshot the user is already reading instead of replacing
            // it with an empty page when nothing at all could be read.
            if reset, unique(updates).isEmpty, failures > 0, !activity.isEmpty {
                // The page did not land, so the feed must not keep asking for one.
                feedPageStalled = true
                markFeedSavedData(message: "Could not refresh the feed.",
                                  savedAt: providerFetchedAt ?? feedStatus.savedAt)
                return
            }

            if reset { friendFeedPage = 0 }
            historyCursors = cursors
            friends = refreshedFriends
            checkedFriends = start
            let sorted = sortedFriendActivity(updates)
            await resolveNames(in: sorted.map(\.title))
            guard !Task.isCancelled, accountGeneration == generation else { return }
            activity = reset ? sorted : unique(activity + sorted)
            friendFeedPage += 1
            feedPageStalled = false
            saveFriendFeed()

            // The note only says the page could not be refreshed, so a page with
            // rows never carries one: the rows are what the reader came for, and
            // a page read from the provider's older copy still draws them.
            if unique(updates).isEmpty, failures > 0 {
                markFeedSavedData(message: "Could not refresh the feed.",
                                  savedAt: providerFetchedAt ?? feedStatus.savedAt)
            } else {
                clearFeedSavedData()
            }
        } catch {
            guard !Task.isCancelled, accountGeneration == generation else { return }
            feedPageStalled = true
            // The page keeps the rows it is showing, so the note is only drawn
            // when there is no row at all to keep.
            if activity.isEmpty {
                markFeedSavedData(message: failureMessage(error), savedAt: feedStatus.savedAt)
            }
        }
    }

    private func markFeedSavedData(message: String?, savedAt: Date?) {
        var status = feedStatus
        status.isShowingSavedData = true
        status.failure = message
        status.savedAt = savedAt ?? status.savedAt
        feedStatus = status
        friendMessage = activity.isEmpty ? message : nil
        // Heal the feed on its own only while there is nothing on screen: a
        // scheduled retry reloads the first page, which would replace the page
        // the reader is in. With rows showing, the note's Retry is their call.
        guard activity.isEmpty else { return }
        schedulePublicRetry(Self.feedBackoffKey) { [weak self] in
            _ = await self?.loadFriends(reset: true, userInitiated: false)
        }
    }

    private func clearFeedSavedData() {
        feedStatus = PublicDataStatus(savedAt: Date())
        clearPublicBackoff(Self.feedBackoffKey)
    }

    private struct FriendActivityBatch {
        var updates: [FriendUpdate] = []
        var failures = 0
        var stale = false
        var fetchedAt: Date?
    }

    private func loadRecentFriendActivity(_ batch: [Friend], refresh: Bool) async -> FriendActivityBatch {
        var result = FriendActivityBatch()
        let concurrency = 6
        for start in stride(from: 0, to: batch.count, by: concurrency) {
            guard !Task.isCancelled else { return result }
            let friends = batch[start..<min(start + concurrency, batch.count)]
            await withTaskGroup(of: (updates: [FriendUpdate]?, freshness: CatalogFreshness).self) { group in
                for friend in friends {
                    // The fetch and its decode both leave the main actor, so six
                    // friends are six requests in flight rather than six tasks
                    // queueing up to parse their payloads on the main thread.
                    group.addTask {
                        // MyAnimeList's own API serves a user's public lists
                        // with the account's token, newest change first, so the
                        // feed's rows come from it; the public provider stands
                        // behind it for a list MyAnimeList will not serve.
                        do {
                            let rows = try await self.api.friendActivity(friend, refresh: refresh)
                            return (rows.updates, rows.freshness)
                        } catch {
                            do {
                                let rows = try await self.api.friendUpdates(friend, refresh: refresh)
                                return (rows.updates, rows.freshness)
                            } catch {
                                return (nil, CatalogFreshness())
                            }
                        }
                    }
                }
                for await item in group {
                    if let updates = item.updates { result.updates += updates } else { result.failures += 1 }
                    result.stale = result.stale || item.freshness.isStale
                    result.fetchedAt = item.freshness.fetchedAt ?? result.fetchedAt
                }
            }
        }
        return result
    }

    private struct OlderActivityBatch {
        var updates: [FriendUpdate] = []
        var cursors: [FriendHistoryCursor] = []
    }

    /// The next four list pages, newest first across friends. A batch nothing
    /// answered returns nil rather than consuming the cursors it did not fill, so
    /// a failure never drops a friend's older pages.
    private func loadOlderActivity(_ cursors: [FriendHistoryCursor]) async -> OlderActivityBatch? {
        let batch = Array(cursors.prefix(4))
        guard !batch.isEmpty else { return nil }
        let answered = await withTaskGroup(of: (FriendHistoryCursor, Page<FriendUpdate>?).self) { group in
            for cursor in batch {
                group.addTask { (cursor, try? await self.historyPage(cursor)) }
            }
            // Every cursor answers, with nil for a page that could not be read, so
            // the bookkeeping can tell a finished list from a failed request.
            var pages: [(cursor: FriendHistoryCursor, page: Page<FriendUpdate>?)] = []
            for await answer in group {
                pages.append((cursor: answer.0, page: answer.1))
            }
            return pages
        }
        let updatedCursors = advancedHistoryCursors(cursors, answered: answered)
        guard updatedCursors != cursors else { return nil }
        return OlderActivityBatch(updates: answered.flatMap { $0.page?.items ?? [] }, cursors: updatedCursors)
    }

    private func loadOlderFriendActivity(generation: UUID) async {
        guard let batch = await loadOlderActivity(historyCursors) else {
            guard !Task.isCancelled, accountGeneration == generation else { return }
            // Nothing answered. Keep the cursors queued for the next refresh and
            // stop the feed from asking for a page that is not coming.
            feedPageStalled = true
            friendMessage = "Could not load older activity."
            return
        }
        guard !Task.isCancelled, accountGeneration == generation else { return }
        feedPageStalled = false
        historyCursors = batch.cursors
        // The batch was consumed even when it held nothing this feed can show, so
        // the page advances and the next batch is asked for.
        friendFeedPage += 1
        let older = sortedFriendActivity(batch.updates)
        if !older.isEmpty {
            await resolveNames(in: older.map(\.title))
            guard !Task.isCancelled, accountGeneration == generation else { return }
            activity = unique(activity + older)
        }
        saveFriendFeed()
    }

    /// The feed places every row by its date, and a Jikan Edge list row often
    /// has none, so the feed's older pages keep only the rows it can place. A
    /// friend's list screen reads the pages without this filter.
    private func historyPage(_ cursor: FriendHistoryCursor) async throws -> Page<FriendUpdate> {
        let page = try await api.friendListPage(
            cursor.friend, kind: cursor.kind, page: cursor.page, limit: 50, refresh: false)
        return Page(items: page.items.filter { $0.date != nil }, more: page.more)
    }

    /// A friend's list read in batches of pages, with the English titles of the
    /// rows resolved before the batch is drawn.
    func publicListBatch(
        _ friend: Friend, kind: Kind, from page: Int, pages: Int = 4, limit: Int = 100,
        refresh: Bool = false
    ) async -> FriendListBatch {
        let batch = await loadListBatch(
            friend, kind: kind, from: page, pages: pages, limit: limit, refresh: refresh)
        guard !batch.items.isEmpty else { return batch }
        await resolveNames(in: batch.items.map(\.title))
        return batch
    }

    /// A friend's list is read in batches of pages, and the whole list is read
    /// rather than one page at a time: a page adds a hundred rows above the
    /// screen's loading row, so a batch that asked for one page per scroll left
    /// a long list at whatever page the reader had reached. A page that fails
    /// keeps the pages read before it, with the page to retry, and a page that
    /// repeats rows already read ends the batch instead of asking forever.
    private func loadListBatch(
        _ friend: Friend, kind: Kind, from page: Int, pages: Int, limit: Int, refresh: Bool
    ) async -> FriendListBatch {
        var items: [FriendUpdate] = []
        var next = page
        var total: Int? = nil
        var asked = 0
        while asked < pages {
            if Task.isCancelled {
                return FriendListBatch(items: items, nextPage: next, total: total, failure: nil)
            }
            do {
                let result = try await api.friendListPage(
                    friend, kind: kind, page: next, limit: limit, refresh: refresh)
                total = result.total ?? total
                let merged = unique(items + result.items)
                let advanced = merged.count > items.count
                items = merged
                next += 1
                asked += 1
                guard result.more, advanced else {
                    return FriendListBatch(items: items, nextPage: nil, total: total, failure: nil)
                }
            } catch {
                return FriendListBatch(
                    items: items, nextPage: next, total: total, failure: Task.isCancelled ? nil : error)
            }
        }
        return FriendListBatch(items: items, nextPage: next, total: total, failure: nil)
    }

    private func sortedFriendActivity(_ items: [FriendUpdate]) -> [FriendUpdate] {
        var dated: [(item: FriendUpdate, date: Date)] = unique(items).map { update in
            (item: update, date: activityDate(update.date))
        }
        dated.sort { lhs, rhs in
            if lhs.date == rhs.date { return lhs.item.id < rhs.item.id }
            return lhs.date > rhs.date
        }
        return dated.map { $0.item }
    }

    func fetchFriends(_ user: Account, refresh: Bool = false) async throws {
        let generation = accountGeneration
        let loaded = try await friendList(user, refresh: refresh)
        guard !Task.isCancelled, accountGeneration == generation, account == user else { return }
        friends = loaded.friends
    }

    private func friendList(_ user: Account, refresh: Bool) async throws -> (friends: [Friend], freshness: CatalogFreshness) {
        // Friends are read live first — the Jikan v4 mirror asks MyAnimeList's
        // friends page, and the page itself stands behind it — so a friend
        // added on MyAnimeList is drawn without waiting for a copy; Jikan Edge
        // stays behind both for a page the request cannot reach.
        if let scraped = try? await api.profileFriends(for: user.name) {
            return (unique(scraped.filter { $0.id != user.name.lowercased() }), CatalogFreshness())
        }
        // A pull asks the network outright. A friend added on MyAnimeList used to
        // stay hidden for the catalogue's five-minute copy, even after the reader
        // pulled, because only the activity read was told to refresh.
        let response = try await api.catalog("users/\(user.name)/friends", [], refresh: refresh)
        guard let entries: [Fields] = response.read("data") else {
            throw APIError(status: 0, message: "Could not load friends.")
        }
        return (unique(entries.compactMap(Friend.init).filter { $0.id != user.name.lowercased() }),
                CatalogFreshness(response.read("meta")))
    }

    func publicUpdates(_ friend: Friend, refresh: Bool = false) async throws -> [FriendUpdate] {
        // A friend's recent changes are read from MyAnimeList's own lists first,
        // which the account's token reads live and ordered by the moment each
        // row changed; the provider stands behind them, because its updates are
        // a copy that can be months old.
        if let rows = try? await api.friendActivity(friend, refresh: refresh).updates, !rows.isEmpty {
            return rows
        }
        return try await api.friendUpdates(friend, refresh: refresh).updates
    }

    /// Activity already cached by the friends feed, used when a friend profile
    /// cannot reach Jikan Edge.
    func savedUpdates(for friend: Friend) -> [FriendUpdate] {
        activity.filter { $0.friend.id == friend.id }
    }

    /// A title page's friend row shows a friend's recent public activity, so one
    /// `userupdates` request answers it. Walking the friend's list pages used to
    /// cost up to ten 300-row requests per friend, for rows the page never shows.
    func friendEntry(_ friend: Friend, _ title: Title) async throws -> FriendUpdate? {
        try await publicUpdates(friend).first { $0.title.id == title.id }
    }

    /// A friend's own friends, read from their public profile. The Jikan v4
    /// mirror answers the friends list for any public account, so a friend's
    /// page lists them the way the signed-in account's page does; Jikan Edge
    /// answers the same route behind it.
    func friends(of friend: Friend, refresh: Bool = false) async throws -> [Friend] {
        if let listed = try? await api.profileFriends(for: friend.name) {
            return unique(listed.filter { $0.id != friend.id })
        }
        let response = try await api.catalog("users/\(friend.name)/friends", [], refresh: refresh)
        guard let entries: [Fields] = response.read("data") else {
            throw APIError(status: 0, message: "Could not load friends.")
        }
        return unique(entries.compactMap(Friend.init).filter { $0.id != friend.id })
    }
}

/// What a batch of a friend's list pages answered: the rows, the page to ask
/// for next when there is one, the provider's total when it sent one, and the
/// page that failed, if one did.
struct FriendListBatch {
    let items: [FriendUpdate]
    let nextPage: Int?
    let total: Int?
    let failure: Error?
}

func unique<T: Identifiable>(_ values: [T]) -> [T] {
    var seen = Set<T.ID>()
    return values.filter { seen.insert($0.id).inserted }
}

/// What a failure is told as: a provider's own sentence when it wrote one, and a
/// plain fallback for a transport or decoding failure instead of the system's
/// jargon. Every screen that shows an error goes through here.
func plainMessage(_ error: Error, fallback: String) -> String {
    if let api = error as? APIError { return api.message }
    guard let failure = error as? URLError else { return fallback }
    switch failure.code {
    case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
        return "Aniswift could not reach the internet."
    case .timedOut:
        return "The request took too long. Try again."
    default:
        return fallback
    }
}

/// The formats a provider writes a date in, each with its own formatter: a
/// formatter cannot be reformatted while another row is reading it, and a row
/// used to allocate a pair of them on every call.
private enum ActivityDates {
    static let iso = ISO8601DateFormatter()
    static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter
    }()
    static let dates: [(format: String, formatter: DateFormatter)] =
        ["yyyy-MM-dd", "MMM d, yyyy", "MMM d, h:mm a", "MMM d"].map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.defaultDate = Date()
            formatter.dateFormat = format
            return (format, formatter)
        }
}

func activityDate(_ value: String?) -> Date {
    guard let value else { return .distantPast }
    if let date = ActivityDates.iso.date(from: value) { return date }
    if let date = ActivityDates.isoFractional.date(from: value) { return date }
    for entry in ActivityDates.dates {
        if let date = entry.formatter.date(from: value) {
            if !entry.format.contains("y"), date > Date() {
                return Calendar.current.date(byAdding: .year, value: -1, to: date) ?? date
            }
            return date
        }
    }
    if value.lowercased().hasPrefix("today") { return Date() }
    if value.lowercased().hasPrefix("yesterday") {
        return Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? .distantPast
    }
    return .distantPast
}

func displayDate(_ value: String?) -> String {
    guard let value, !value.isEmpty else { return "" }
    let date = activityDate(value)
    return date == .distantPast ? value : date.formatted(.dateTime.month(.abbreviated).day().year())
}
