import Foundation
import Testing

@testable import Aniswift

/// A stand-in for the catalog and MyAnimeList client, so the store's sync,
/// paging and failure paths run without a network or a signed-in session.
@MainActor
private final class StubAPI: APIClient {
    var hasSession = true
    var configuredClientID: String?
    var hasCachedCatalog = false
    var account = Account(id: 1, name: "tester", image: nil)

    /// Thrown by every request while it is set.
    var failure: Error?
    /// The English names a batch answers, by MAL id. A missing key answers
    /// nothing, like a title whose batch did not name it.
    var beforeTitleNames: (() async throws -> Void)?
    var titleNameAnswer: [Int: String] = [:]
    /// Every batch a screen asked for, so the batching itself can be checked.
    private(set) var titleNameRequests: [(kind: Kind, ids: [Int])] = []
    /// The names a batch already taught the stub, which is what a resolved
    /// title reads before it asks: a name in `titleNameAnswer` is not known
    /// until the batch that answers it has run.
    private var knownTitleNames: [String: String] = [:]

    /// The changes the store sent, in order.
    private(set) var savedChanges: [ListChange?] = []

    static func fields(_ json: String) throws -> Fields {
        try JSONDecoder().decode(Fields.self, from: Data(json.utf8))
    }

    func session() async throws -> Account? {
        if let failure { throw failure }
        return account
    }

    func profileStatistics(for name: String) async throws -> ProfileStats {
        if let failure { throw failure }
        return ProfileStats(
            animeCount: 0, mangaCount: 0, daysWatched: 0, chaptersRead: 0,
            animeDetails: nil, mangaDetails: nil)
    }

    func friendActivity(
        _ friend: Friend, refresh: Bool
    ) async throws -> (updates: [FriendUpdate], freshness: CatalogFreshness) {
        if let failure { throw failure }
        return ([], CatalogFreshness())
    }

    func myStatistics() async throws -> ProfileStats {
        if let failure { throw failure }
        return ProfileStats(
            animeCount: 0, mangaCount: 0, daysWatched: 0, chaptersRead: 0,
            animeDetails: nil, mangaDetails: nil)
    }

    func myMangaStats() async throws -> ProfileStats? {
        if let failure { throw failure }
        return nil
    }

    func newsPage(_ page: Int, refresh: Bool) async throws -> (items: [NewsItem], more: Bool) {
        if let failure { throw failure }
        return ([], false)
    }

    func newsBody(_ id: Int) async throws -> [NewsBlock] {
        if let failure { throw failure }
        return []
    }

    func forumTopics() async throws -> [NewsTopic] {
        if let failure { throw failure }
        return []
    }

    func profileFriends(for name: String) async throws -> [Friend] {
        if let failure { throw failure }
        return []
    }

    func profileFavorites(for name: String) async throws -> ProfileFavoritesPage {
        if let failure { throw failure }
        return ProfileFavoritesPage()
    }

    func signIn(clientID: String) async throws -> Account { account }

    func signOut() throws { hasSession = false }

    func list(_ kind: Kind, page: Int) async throws -> Page<ListEntry> {
        if let failure { throw failure }
        if let listAnswer { return try listAnswer(kind, page) }
        return Page(items: [], more: false)
    }

    func listEntry(_ title: Title) async throws -> ListEntry? {
        if let failure { throw failure }
        return nil
    }

    func save(_ title: Title, change: ListChange?) async throws -> Fields? {
        if let failure { throw failure }
        savedChanges.append(change)
        guard change != nil else { return nil }
        return try Self.fields("{}")
    }

    func catalog(_ path: String, _ query: [URLQueryItem], refresh: Bool) async throws -> Fields {
        if let failure { throw failure }
        return try Self.fields(#"{"data": []}"#)
    }

    func friendUpdates(
        _ friend: Friend, refresh: Bool
    ) async throws -> (updates: [FriendUpdate], freshness: CatalogFreshness) {
        if let failure { throw failure }
        return ([], CatalogFreshness())
    }

    /// The pages a stub list request answers, by kind and page, instead of an
    /// empty list.
    var listAnswer: ((Kind, Int) throws -> Page<ListEntry>)?
    /// The pages a stub list request answers, by page, instead of an empty list.
    var listPageAnswer: ((Int) throws -> Page<FriendUpdate>)?

    func friendListPage(
        _ friend: Friend, kind: Kind, page: Int, limit: Int, refresh: Bool
    ) async throws -> Page<FriendUpdate> {
        if let failure { throw failure }
        if let listPageAnswer { return try listPageAnswer(page) }
        return Page(items: [], more: false)
    }

    func titleNames(_ ids: [Int], kind: Kind) async -> [Int: String] {
        if let hook = beforeTitleNames {
            beforeTitleNames = nil
            do { try await hook() } catch { Issue.record("Edit during name lookup failed: \(error)") }
        }
        titleNameRequests.append((kind, ids))
        let answer = titleNameAnswer.filter { ids.contains($0.key) }
        for (id, name) in answer { knownTitleNames["\(kind.rawValue)-\(id)"] = name }
        return answer
    }

    func resolveTitle(_ title: Title) async -> Title? { nil }

    func cachedTitle(_ title: Title) -> Title? {
        knownTitleNames[title.id].map { title.fillingEnglishName(from: $0) }
    }

    func isNameResolved(_ title: Title) -> Bool { knownTitleNames[title.id] != nil }

    func cachedDetail(_ title: Title) -> Fields? { nil }

    func savedDetail(_ title: Title) -> (fields: Fields, savedAt: Date)? { nil }

    func clearCatalogCache() { hasCachedCatalog = false }

    func interestStacks(for title: Title, page: Int, refresh: Bool) async throws -> Page<InterestStack> {
        Page(items: [], more: false)
    }

    func stackDetail(_ id: Int) async throws -> StackDetail {
        throw APIError(status: 404, message: "No stack.")
    }

    func titleReviews(_ title: Title, page: Int, refresh: Bool) async throws -> Page<TitleReview> {
        Page(items: [], more: false)
    }
}

@Suite("Store sync")
@MainActor
struct StoreTests {
    private func account() -> Account { Account(id: 7, name: "reader", image: nil) }

    private func title(_ id: Int) throws -> Title {
        let fields = try StubAPI.fields("{\"mal_id\": \(id), \"title\": \"Show \(id)\", \"episodes\": 12}")
        return try #require(Title(fields, kind: .anime))
    }

    @Test("Undo removal restores the entry details and rewatch flag")
    func removalRestoresDetails() throws {
        let fields = try StubAPI.fields("""
            {"status":"watching","num_episodes_watched":4,"score":8,"comments":"Watch again",
             "num_times_rewatched":2,"start_date":"2025-01-01","finish_date":"2025-01-12","is_rewatching":true}
            """)
        let item = try title(1)
        let original = ListEntry(fields, title: item)
        let empty = try StubAPI.fields("{}")
        let restored = ListEntry(empty, title: item, fallback: original.restorationChange)
        #expect(restored.status == original.status)
        #expect(restored.progress == 4)
        #expect(restored.rating == 8)
        #expect(restored.details == original.details)
        #expect(restored.isRestarting == true)
        let updated = ListEntry(empty, title: item,
                                fallback: ListChange(status: "watching", progress: 5, rating: 8),
                                previous: restored)
        #expect(updated.isRestarting == true)
    }

    @Test("Tracking survives a failed edit and an offline relaunch for both media types")
    func trackingSurvivesDisconnect() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        store.account = api.account
        let fields = try StubAPI.fields(#"{"mal_id":42,"title":"Example"}"#)
        var snapshots: [Kind: SavedList] = [:]
        for kind in Kind.allCases {
            let item = try #require(Title(fields, kind: kind))
            let added = ListChange(status: kind == .anime ? "watching" : "reading", progress: 0, rating: 7)
            try await store.change(item, added)
            var advanced = added
            advanced.progress = 1
            try await store.change(item, advanced)
            api.failure = URLError(.notConnectedToInternet)
            do {
                try await store.change(item, added)
                Issue.record("An offline save unexpectedly succeeded")
            } catch {
                #expect(store.entries[kind]?[item.id]?.progress == 1)
            }
            api.failure = nil
            try await store.change(item, added)
            let rows = try #require(store.lists[kind])
            #expect(rows.count == 1)
            #expect(rows.first?.progress == 0)
            snapshots[kind] = SavedList(items: rows, page: 1, more: false)
        }
        let data = try JSONEncoder().encode(ListCache(account: api.account, lists: snapshots))
        let cache = try JSONDecoder().decode(ListCache.self, from: data)
        api.failure = URLError(.notConnectedToInternet)
        let reopened = Store(api: api)
        await reopened.restore(cache: cache)
        for kind in Kind.allCases {
            let item = try #require(Title(fields, kind: kind))
            #expect(reopened.lists[kind]?.count == 1)
            #expect(reopened.entries[kind]?[item.id]?.progress == 0)
            #expect(reopened.entries[kind]?[item.id]?.rating == 7)
        }
    }

    @Test("A list refresh preserves an edit made during name resolution")
    func editDuringNameResolution() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        store.account = api.account
        let item = try title(17)
        var remote = ListEntry(try StubAPI.fields(#"{"status":"watching","num_episodes_watched":1}"#), title: item)
        api.listAnswer = { kind, _ in Page(items: kind == .anime ? [remote] : [], more: false) }
        api.beforeTitleNames = {
            let edit = ListChange(status: "watching", progress: 2, rating: 8)
            try await store.change(item, edit)
            remote = ListEntry(try StubAPI.fields("{}"), title: item, fallback: edit)
        }
        await store.loadLists(force: true)
        #expect(store.entries[.anime]?[item.id]?.progress == 2)
        #expect(store.lists[.anime]?.count == 1)
    }

    @Test("A saved progress change lands in the list")
    func changeAppliesOptimistically() async throws {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = account()

        try await store.change(try title(1), ListChange(status: "watching", progress: 3, rating: 0))

        let entry = try #require(store.lists[.anime]?.first)
        #expect(entry.progress == 3)
        #expect(entry.status == "watching")
        #expect(api.savedChanges.count == 1)
        ListCache.remove()
    }

    @Test("Removing an entry takes it out of the list")
    func removalDropsEntry() async throws {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = account()
        let item = try title(2)

        try await store.change(item, ListChange(status: "watching", progress: 1, rating: 0))
        #expect(store.lists[.anime]?.count == 1)

        try await store.change(item, nil)
        #expect(store.lists[.anime]?.isEmpty == true)
        ListCache.remove()
    }

    @Test("A failed list sync is reported and cleared by a successful retry")
    func listFailureSurfaces() async {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = account()

        api.failure = APIError(status: 500, message: "Catalog unavailable.")
        await store.loadLists()
        #expect(store.listFailures[.anime] != nil)
        #expect(store.lists[.anime] == nil)

        api.failure = nil
        await store.loadLists(force: true)
        #expect(store.listFailures[.anime] == nil)
        #expect(store.lists[.anime]?.isEmpty == true)
        ListCache.remove()
    }
}

@Suite("Friend feed cursors")
struct FriendHistoryTests {
    private func friend(_ name: String) throws -> Friend {
        let fields = try JSONDecoder().decode(Fields.self, from: Data("{\"username\": \"\(name)\"}".utf8))
        return try #require(Friend(fields))
    }

    @Test("A cursor whose page failed stays queued for a retry")
    func failedCursorIsKept() throws {
        let ana = try friend("ana")
        let ben = try friend("ben")
        let answered = FriendHistoryCursor(friend: ana, kind: .anime, page: 1)
        let unanswered = FriendHistoryCursor(friend: ben, kind: .anime, page: 1)

        let advanced = advancedHistoryCursors(
            [answered, unanswered],
            answered: [
                (cursor: answered, page: Page<FriendUpdate>(items: [], more: true)),
                (cursor: unanswered, page: nil),
            ])

        #expect(advanced.contains(FriendHistoryCursor(friend: ana, kind: .anime, page: 2)))
        #expect(advanced.contains(unanswered))
        #expect(!advanced.contains(answered))
    }

    @Test("A finished list retires its cursor")
    func finishedListIsDropped() throws {
        let ana = try friend("ana")
        let cursor = FriendHistoryCursor(friend: ana, kind: .manga, page: 4)

        let advanced = advancedHistoryCursors(
            [cursor], answered: [(cursor: cursor, page: Page<FriendUpdate>(items: [], more: false))])

        #expect(advanced.isEmpty)
    }
}

@Suite("Friend list batches")
@MainActor
struct FriendListBatchTests {
    private func friend() throws -> Friend {
        let fields = try StubAPI.fields(#"{"username": "ana"}"#)
        return try #require(Friend(fields))
    }

    private func row(_ id: Int, friend: Friend) throws -> FriendUpdate {
        let fields = try StubAPI.fields("{\"mal_id\": \(id), \"title\": \"Show \(id)\"}")
        let title = try #require(Title(fields, kind: .anime))
        return FriendUpdate(friend: friend, title: title, fields: fields)
    }

    @Test("A batch reads every page up to the one that reports no more")
    func batchReadsToTheEnd() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        let friend = try friend()
        let rows = try (1...3).map { try row($0, friend: friend) }
        api.listPageAnswer = { page in
            switch page {
            case 1: Page(items: [rows[0]], more: true, total: 3)
            case 2: Page(items: [rows[1]], more: true, total: 3)
            default: Page(items: [rows[2]], more: false, total: 3)
            }
        }

        let batch = await store.publicListBatch(friend, kind: .anime, from: 1)

        #expect(batch.items.map(\.title.malID) == [1, 2, 3])
        #expect(batch.nextPage == nil)
        #expect(batch.total == 3)
        #expect(batch.failure == nil)
    }

    @Test("A batch stops at the number of pages it was given")
    func batchStopsAtItsPageCount() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        let friend = try friend()
        let rows = try (1...3).map { try row($0, friend: friend) }
        api.listPageAnswer = { page in Page(items: [rows[page - 1]], more: true, total: 9) }

        let batch = await store.publicListBatch(friend, kind: .anime, from: 1, pages: 2)

        #expect(batch.items.count == 2)
        #expect(batch.nextPage == 3)
    }

    @Test("A page that fails keeps the rows before it and the page to retry")
    func failedPageKeepsEarlierRows() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        let friend = try friend()
        let first = try row(1, friend: friend)
        api.listPageAnswer = { page in
            guard page == 1 else { throw APIError(status: 500, message: "Catalog unavailable.") }
            return Page(items: [first], more: true, total: 3)
        }

        let batch = await store.publicListBatch(friend, kind: .anime, from: 1)

        #expect(batch.items.count == 1)
        #expect(batch.nextPage == 2)
        #expect((batch.failure as? APIError)?.status == 500)
    }

    @Test("A page that repeats rows already read ends the batch")
    func repeatingPageEndsBatch() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        let friend = try friend()
        let first = try row(1, friend: friend)
        api.listPageAnswer = { _ in Page(items: [first], more: true, total: 9) }

        let batch = await store.publicListBatch(friend, kind: .anime, from: 1)

        #expect(batch.items.count == 1)
        #expect(batch.nextPage == nil)
        #expect(batch.failure == nil)
    }
}

@Suite("English titles")
@MainActor
struct TitleNameTests {
    private func row(_ id: Int, kind: Kind) throws -> Title {
        let fields = try StubAPI.fields("{\"mal_id\": \(id), \"title\": \"Show \(id)\"}")
        return try #require(Title(fields, kind: kind))
    }

    @Test("A page of rows is named in one request per kind")
    func pageNamesInOneRequestPerKind() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        api.titleNameAnswer = [1: "Show One", 2: "Show Two", 3: "Book Three"]
        let anime = try [1, 2].map { try row($0, kind: .anime) }
        let manga = try [3].map { try row($0, kind: .manga) }

        await store.resolveNames(in: anime + manga)

        #expect(api.titleNameRequests.count == 2)
        #expect(store.named(anime[0]).englishName == "Show One")
        #expect(store.named(manga[0]).englishName == "Book Three")
    }

    @Test("Rows already named cost no request the next time")
    func namedRowsSkipTheLookup() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        api.titleNameAnswer = [4: "Show Four"]
        let rows = [try row(4, kind: .anime)]

        await store.resolveNames(in: rows)
        await store.resolveNames(in: rows)

        #expect(api.titleNameRequests.count == 1)
    }

    @Test("A row that already carries its English title asks for nothing")
    func namedRowAsksForNothing() async throws {
        let api = StubAPI()
        let store = Store(api: api)
        let fields = try StubAPI.fields(
            #"{"mal_id": 5, "title": "Shingeki no Kyojin", "alternative_titles": {"en": "Attack on Titan"}}"#)
        let title = try #require(Title(fields, kind: .anime))

        await store.resolveNames(in: [title])

        #expect(api.titleNameRequests.isEmpty)
        #expect(store.named(title).englishName == "Attack on Titan")
    }
}

@Suite("Whole list loading")
@MainActor
struct WholeListTests {
    private func entry(_ id: Int) throws -> ListEntry {
        let titleFields = try StubAPI.fields("{\"mal_id\": \(id), \"title\": \"Show \(id)\"}")
        let title = try #require(Title(titleFields, kind: .anime))
        let status = try StubAPI.fields("{\"status\": \"watching\", \"num_episodes_watched\": \(id)}")
        return ListEntry(status, title: title)
    }

    /// The list's remaining pages are read by a task the store starts rather
    /// than awaits, so a test waits for them the way a reader waits for rows.
    private func settle(_ store: Store, until condition: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test("A list reads every page on its own")
    func readsEveryPage() async throws {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = Account(id: 7, name: "reader", image: nil)
        let rows = try (1...3).map { try entry($0) }
        api.listAnswer = { kind, page in
            guard kind == .anime else { return Page(items: [], more: false) }
            switch page {
            case 1: return Page(items: [rows[0]], more: true)
            case 2: return Page(items: [rows[1]], more: true)
            default: return Page(items: [rows[2]], more: false)
            }
        }

        await store.loadLists(force: true)
        let finished = await settle(store) { store.nextList[.anime] == nil }

        #expect(finished)
        #expect(store.lists[.anime]?.map(\.title.malID) == [1, 2, 3])
        ListCache.remove()
    }

    @Test("A page that fails keeps the rows before it and the page to retry")
    func failedPageLeavesTheRetry() async throws {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = Account(id: 7, name: "reader", image: nil)
        let rows = try (1...3).map { try entry($0) }
        api.listAnswer = { kind, page in
            guard kind == .anime else { return Page(items: [], more: false) }
            guard page < 3 else { throw APIError(status: 500, message: "Catalog unavailable.") }
            return Page(items: [rows[page - 1]], more: true)
        }

        await store.loadLists(force: true)
        _ = await settle(store) { (store.lists[.anime]?.count ?? 0) == 2 }

        #expect(store.lists[.anime]?.count == 2)
        #expect(store.nextList[.anime] == 3)
        let reported = await settle(store) { store.listFailures[.anime] != nil }
        #expect(reported)
        #expect(store.lastListSync(.anime) == nil)
        api.listAnswer = { _, _ in Page(items: rows, more: false) }
        await store.loadLists(force: true)
        #expect(store.listFailures[.anime] == nil)
        #expect(store.lastListSync(.anime) != nil)
        ListCache.remove()
    }

    @Test("A page that repeats the rows already read ends the run")
    func repeatingPageEndsTheRun() async throws {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = Account(id: 7, name: "reader", image: nil)
        let first = try entry(1)
        api.listAnswer = { kind, _ in
            guard kind == .anime else { return Page(items: [], more: false) }
            return Page(items: [first], more: true)
        }

        await store.loadLists(force: true)
        let stopped = await settle(store) { store.nextList[.anime] == nil }

        #expect(stopped)
        #expect(store.lists[.anime]?.count == 1)
        ListCache.remove()
    }
}

@Suite("News markup")
struct NewsMarkupTests {
    private struct Run {
        let text: String
        let link: URL?
        let intent: InlinePresentationIntent?
    }

    private func runs(_ text: AttributedString) -> [Run] {
        text.runs.map { run in
            Run(
                text: String(text[run.range].characters), link: run.link,
                intent: run.inlinePresentationIntent)
        }
    }

    @Test("An anchor's italics carry the link and the emphasis together")
    func anchorItalics() {
        let text = NewsMarkup.attributed(
            #"The site for <a href="https://myanimelist.net/anime/61968/" rel="nofollow"><i>Monogatari</i></a>"#
                + " revealed.")
        #expect(String(text.characters) == "The site for Monogatari revealed.")
        let parts = runs(text)
        #expect(parts.count == 3)
        #expect(parts[0].link == nil)
        #expect(parts[0].intent == nil)
        #expect(parts[1].text == "Monogatari")
        #expect(parts[1].link == URL(string: "https://myanimelist.net/anime/61968/"))
        #expect(parts[1].intent == .emphasized)
        #expect(parts[2].link == nil)
        #expect(parts[2].intent == nil)
    }

    @Test("Bold inside a span keeps its text and drops the span")
    func boldInsideSpan() {
        let text = NewsMarkup.attributed(
            #"A note <span style="font-size: 80%;"><span style="color: red"><b>NEW</b></span></span> cast."#)
        #expect(String(text.characters) == "A note NEW cast.")
        let parts = runs(text)
        #expect(parts.count == 3)
        #expect(parts[1].text == "NEW")
        #expect(parts[1].intent == .stronglyEmphasized)
        #expect(parts[1].link == nil)
    }

    @Test("Entities are read back into the characters they stand for")
    func entities() {
        let text = NewsMarkup.attributed(
            "Off &amp; on, it&#039;s &quot;Fool Night&quot; &times; 2 &eacute;t&eacute;.")
        #expect(String(text.characters) == "Off & on, it's \"Fool Night\" × 2 été.")
    }

    @Test("A tag that names no link leaves its text unlinked")
    func deadAnchor() {
        let text = NewsMarkup.attributed(#"<a name="top">Top</a> and <u></u>more."#)
        #expect(String(text.characters) == "Top and more.")
        #expect(text.runs.allSatisfy { $0.link == nil })
    }
}

@Suite("News links")
struct NewsLinkTests {
    @Test("A MyAnimeList address names the page the app draws")
    func malLinks() throws {
        let anime = try #require(URL(string: "https://myanimelist.net/anime/61968/"))
        let manga = try #require(URL(string: "https://myanimelist.net/manga/119643/Matsurika_Kanriden"))
        let person = try #require(URL(string: "https://myanimelist.net/people/31255/Rinne_Ishida"))
        let character = try #require(URL(string: "https://myanimelist.net/character/417/Lelouch_Lamperouge"))
        let profile = try #require(URL(string: "https://myanimelist.net/profile/nirererin"))
        #expect(MALLink(anime) == .title(kind: .anime, malID: 61968))
        #expect(MALLink(manga) == .title(kind: .manga, malID: 119643))
        #expect(MALLink(person) == .person(id: 31255, name: "Rinne Ishida"))
        #expect(MALLink(character) == .character(id: 417, name: "Lelouch Lamperouge"))
        #expect(MALLink(profile) == .profile(name: "nirererin"))
    }

    @Test("An address the app does not draw is left to open where links open")
    func otherLinks() throws {
        let news = try #require(URL(string: "https://myanimelist.net/news/75064057"))
        let forum = try #require(URL(string: "https://myanimelist.net/forum/?topicid=2290162"))
        let site = try #require(URL(string: "https://natalie.mu/comic/news/702593"))
        let bare = try #require(URL(string: "https://myanimelist.net/anime/"))
        #expect(MALLink(news) == nil)
        #expect(MALLink(forum) == nil)
        #expect(MALLink(site) == nil)
        #expect(MALLink(bare) == nil)
    }

    @Test("A YouTube embed names its video and the page it plays on")
    func videos() throws {
        let embed = try #require(URL(string: "https://www.youtube-nocookie.com/embed/81NKxsWgdvM?rel=1"))
        let share = try #require(URL(string: "https://youtu.be/81NKxsWgdvM"))
        let watch = try #require(URL(string: "https://www.youtube.com/watch?v=81NKxsWgdvM"))
        let other = try #require(URL(string: "https://example.com/embed/81NKxsWgdvM"))
        #expect(NewsVideo.identifier(in: embed) == "81NKxsWgdvM")
        #expect(NewsVideo.watchPage(for: embed) == URL(string: "https://www.youtube.com/watch?v=81NKxsWgdvM"))
        #expect(NewsVideo.identifier(in: share) == "81NKxsWgdvM")
        #expect(NewsVideo.identifier(in: watch) == "81NKxsWgdvM")
        #expect(NewsVideo.identifier(in: other) == nil)
    }
}

@Suite("News topics")
@MainActor
struct NewsTopicTests {
    @Test("A chapter discussion names the work it is about")
    func chapterDiscussion() throws {
        let fields = try StubAPI.fields(
            """
            {"id": 2290162, "title": "The Spark in Your Eyes Chapter 39 Discussion",
             "created_at": "2026-12-17T11:00:00+00:00", "number_of_posts": 0,
             "created_by": {"id": 1, "name": "nirererin", "forum_avator": ""}}
            """)
        let topic = try #require(NewsTopic(fields))
        #expect(topic.isDiscussion)
        #expect(topic.subject == "The Spark in Your Eyes")
        #expect(topic.kind == .manga)
        #expect(topic.posts == 0)
        #expect(topic.author == "nirererin")
    }

    @Test("An episode discussion is an anime's, and a question is no discussion")
    func episodeAndQuestion() throws {
        let episode = try StubAPI.fields(
            #"{"id": 12, "title": "Frieren Episode 7 Discussion", "created_at": "2026-12-17T10:00:00+00:00"}"#)
        #expect(NewsTopic(episode)?.subject == "Frieren")
        #expect(NewsTopic(episode)?.kind == .anime)
        #expect(NewsTopic(episode)?.posts == 0)
        let question = try StubAPI.fields(
            """
            {"id": 13, "title": "What chapter of Frieren should I read?",
             "created_at": "2026-12-17T10:00:00+00:00"}
            """)
        #expect(NewsTopic(question)?.isDiscussion == false)
    }

    @Test("A forum page lists each discussion with its day and its replies")
    func forumPage() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-17T13:00:00Z"))
        let html = #"""
            <table border="0" cellpadding="0" cellspacing="0" width="100%" id="forumTopics"><tr class="forum-table-header"><td>Topic</td></tr><tr id="topicRow1" data-topic-id="2290186">
                     <td class="forum_boardrow2" style="border-width: 0px 1px 1px 1px;" width="25" align="center" id="topicrow1"><a href="https://myanimelist.net/login.php"><img data-src="https://cdn.myanimelist.net/images/watch_n.gif" title="Topic is not being watched"></a></td>
                     <td class="forum_boardrow1 " style="border-width: 0px 1px 1px 0px;">Poll:  <a href="/forum/?topicid=2290186" >The Spark in Your Eyes Chapter 39 Discussion</a> <small></small><br><i><a href="/forum/?mangaid=139629">The Spark in Your Eyes</a></i> - <span class="forum_postusername"><a href="/profile/d2rkest">d2rkest</a></span> - <span class="lightLink">Dec 17</span></td>
                  <td align="center" width="75" class="forum_boardrow2" style="border-width: 0px 1px 1px 0px;">4</td><td align="right" width="130" class="forum_boardrow1" style="border-width: 0px 1px 1px 0px;" nowrap>by <a href="/profile/S1arburst">S1arburst</a> <a href="/forum/?topicid=2290186&goto=lastpost" title="Go to the Last Post">&raquo;&raquo;</a><br>11 minutes ago</td>
                </tr><tr id="topicRow2" data-topic-id="2290185">
                     <td class="forum_boardrow2" style="border-width: 0px 1px 1px 1px;" width="25" align="center" id="topicrow2"><a href="https://myanimelist.net/login.php"><img data-src="https://cdn.myanimelist.net/images/watch_n.gif" title="Topic is not being watched"></a></td>
                     <td class="forum_boardrow1 " style="border-width: 0px 1px 1px 0px;">Poll:  <a href="/forum/?topicid=2290185" >Koori no Jouheki 2nd Season Episode 12 Discussion</a> <small> ( <a href="/forum/?topicid=2290185&show=0">1</a> <a href="/forum/?topicid=2290185&show=50">2</a> ) </small><br><i><a href="/forum/?animeid=64534">Koori no Jouheki 2nd Season</a></i> - <span class="forum_postusername"><a href="/profile/Stark700">Stark700</a></span> - <span class="lightLink">Dec 17</span></td>
                  <td align="center" width="75" class="forum_boardrow2" style="border-width: 0px 1px 1px 0px;">51</td><td align="right" width="130" class="forum_boardrow1" style="border-width: 0px 1px 1px 0px;" nowrap>by <a href="/profile/TwintelleLia">TwintelleLia</a> <a href="/forum/?topicid=2290185&goto=lastpost" title="Go to the Last Post">&raquo;&raquo;</a><br>2 minutes ago</td>
                </tr><tr id="topicRow3" data-topic-id="1608148">
                     <td class="forum_boardrow2" style="border-width: 0px 1px 1px 1px;" width="25" align="center" id="topicrow3"><a href="https://myanimelist.net/login.php"><img data-src="https://cdn.myanimelist.net/images/watch_n.gif" title="Topic is not being watched"></a></td>
                     <td class="forum_boardrow1 " style="border-width: 0px 1px 1px 0px;">Poll:  <a href="/forum/?topicid=1608148" >Akira Chapter 120 Discussion</a> <small></small><br><i><a href="/forum/?mangaid=664">Akira</a></i> - <span class="forum_postusername"><a href="/profile/linkjoker">linkjoker</a></span> - <span class="lightLink">Apr 17, 2017</span></td>
                  <td align="center" width="75" class="forum_boardrow2" style="border-width: 0px 1px 1px 0px;">20</td><td align="right" width="130" class="forum_boardrow1" style="border-width: 0px 1px 1px 0px;" nowrap>by <a href="/profile/pauldeee">pauldeee</a> <a href="/forum/?topicid=1608148&goto=lastpost" title="Go to the Last Post">&raquo;&raquo;</a><br>11 minutes ago</td>
                </tr></table>
            """#
        let topics = NewsTopic.topics(in: html, now: now)
        #expect(topics.count == 3)
        let spark = try #require(topics.first)
        #expect(spark.id == 2_290_186)
        #expect(spark.title == "The Spark in Your Eyes Chapter 39 Discussion")
        #expect(spark.subject == "The Spark in Your Eyes")
        #expect(spark.kind == .manga)
        #expect(spark.author == "d2rkest")
        #expect(spark.posts == 4)
        let calendar = Calendar.current
        #expect(spark.createdAt == calendar.startOfDay(for: spark.createdAt))
        let day = calendar.dateComponents([.year, .month, .day], from: spark.createdAt)
        #expect(day.year == 2026)
        #expect(day.month == 12)
        #expect(day.day == 17)
        let episode = try #require(topics.dropFirst().first)
        #expect(episode.subject == "Koori no Jouheki 2nd Season")
        #expect(episode.kind == .anime)
        #expect(episode.posts == 51)
        let old = try #require(topics.last)
        let oldDay = calendar.dateComponents([.year, .month, .day], from: old.createdAt)
        #expect(oldDay.year == 2017)
        #expect(oldDay.month == 4)
        #expect(oldDay.day == 17)
        let rolled = NewsTopic.topics(
            in: html,
            now: try #require(
                ISO8601DateFormatter().date(from: "2027-01-01T13:00:00Z")))
        let lastYear = calendar.dateComponents([.year], from: try #require(rolled.first).createdAt)
        #expect(lastYear.year == 2026)
    }

    @Test("A discussion is the reader's own when its work is on their list")
    func ownTopics() async throws {
        ListCache.remove()
        let api = StubAPI()
        let store = Store(api: api)
        store.account = Account(id: 7, name: "reader", image: nil)
        let fields = try StubAPI.fields(#"{"mal_id": 42, "title": "The Spark in Your Eyes"}"#)
        let title = try #require(Title(fields, kind: .manga))
        let entry = ListEntry(
            try StubAPI.fields(#"{"status": "reading", "num_chapters_read": 3}"#), title: title)
        api.listAnswer = { kind, _ in
            Page(items: kind == .manga ? [entry] : [], more: false)
        }
        await store.loadLists(force: true)
        let mine = try #require(
            NewsTopic(
                id: 1, title: "The Spark in Your Eyes Chapter 39 Discussion",
                created: .now, author: nil, posts: 0))
        let other = try #require(
            NewsTopic(id: 2, title: "Frieren Episode 7 Discussion", created: .now, author: nil, posts: 0))
        let question = try #require(
            NewsTopic(id: 3, title: "What chapter should I read?", created: .now, author: nil, posts: 0))
        #expect(store.newsTopicIsMine(mine))
        #expect(store.newsTopicIsMine(other) == false)
        #expect(store.newsTopicIsMine(question) == false)
        ListCache.remove()
    }

    @Test("A news line is read back into the moment it names")
    func newsTimes() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-17T13:00:00Z"))
        let hours = try #require(NewsTime.date(from: "7 hours ago", relativeTo: now))
        #expect(now.timeIntervalSince(hours) == 7 * 3600)
        let yesterday = try #require(NewsTime.date(from: "Yesterday, 9:46 PM", relativeTo: now))
        #expect(yesterday < now)
        #expect(now.timeIntervalSince(yesterday) > 3 * 3600)
        #expect(now.timeIntervalSince(yesterday) < 30 * 3600)
        let dated = try #require(NewsTime.date(from: "Dec 15, 9:25 PM", relativeTo: now))
        #expect(dated < now)
        #expect(NewsTime.date(from: "today", relativeTo: now) == nil)
    }
}

@Suite("Catalog companies and magazines")
@MainActor
struct CatalogCompanyTests {
    @Test("A company page names the studio, its names, its favorites and its history")
    func companyPage() throws {
        let fields = try StubAPI.fields(
            """
            {"mal_id": 1, "url": "https://myanimelist.net/anime/producer/1/Studio_Pierrot",
             "titles": [{"type": "Default", "title": "Studio Pierrot"},
                        {"type": "Japanese", "title": "スタジオぴえろ"},
                        {"type": "Synonym", "title": "Pierrot"}],
             "images": {"jpg": {"image_url": "https://cdn.myanimelist.net/s/common/company_logos/x.jpg"}},
             "favorites": 6667, "established": "1979-05-01T00:00:00+00:00",
             "about": "Pierrot is a Japanese animation studio.", "count": 335,
             "external": [{"name": "Official Site", "url": "https://pierrot.jp/"}]}
            """)
        let company = try #require(Company(fields))
        #expect(company.id == 1)
        #expect(company.name == "Studio Pierrot")
        #expect(company.japaneseName == "スタジオぴえろ")
        #expect(company.synonyms == ["Pierrot"])
        #expect(company.image == URL(string: "https://cdn.myanimelist.net/s/common/company_logos/x.jpg"))
        #expect(company.favorites == 6667)
        #expect(company.established != nil)
        #expect(company.count == 335)
        #expect(company.external.first?.url == URL(string: "https://pierrot.jp/"))
    }

    @Test("A magazine names itself and how many manga it publishes")
    func magazinePage() throws {
        let fields = try StubAPI.fields(
            """
            {"mal_id": 83, "name": "Shounen Jump (Weekly)",
             "url": "https://myanimelist.net/manga/magazine/83/Shounen_Jump_Weekly", "count": 829}
            """)
        let magazine = try #require(Magazine(fields))
        #expect(magazine.id == 83)
        #expect(magazine.name == "Shounen Jump (Weekly)")
        #expect(magazine.count == 829)
        let empty = try StubAPI.fields(#"{"mal_id": 0, "name": "None"}"#)
        #expect(Magazine(empty) == nil)
    }
}
