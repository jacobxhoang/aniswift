import Foundation

enum Kind: String, CaseIterable, Identifiable, Codable {
    case anime, manga
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var unit: String { self == .anime ? "Episodes" : "Chapters" }
    var statuses: [String] {
        [self == .anime ? "watching" : "reading", "completed", "on_hold", "dropped",
         self == .anime ? "plan_to_watch" : "plan_to_read"]
    }
    /// The media types MyAnimeList reports for this kind, as a list names them.
    /// The two kinds share none of them, so a manga list has its own set.
    var formats: [String] {
        switch self {
        case .anime: ["TV", "Movie", "OVA", "ONA", "Special", "Music", "TV Special"]
        case .manga: ["Manga", "Novel", "Light Novel", "One-shot", "Doujinshi", "Manhwa", "Manhua"]
        }
    }
}

func statusLabel(_ value: String) -> String {
    value.replacingOccurrences(of: "_", with: " ").capitalized
}

// Tenrai and Jikan Edge use different keys for some of the same MAL fields.
struct Fields: Decodable {
    let values: KeyedDecodingContainer<Key>

    struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        values = try decoder.container(keyedBy: Key.self)
    }

    func read<T: Decodable>(_ names: String...) -> T? {
        for name in names {
            if let value = try? values.decode(T.self, forKey: Key(stringValue: name)) { return value }
        }
        return nil
    }

    func string(_ names: String...) -> String? {
        for name in names {
            if let value: String = read(name), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return nil
    }

    var englishTitle: String? {
        let titles: [Fields]? = read("titles")
        let alternatives: Fields? = read("alternative_titles", "alternativeTitles")
        let localized: Fields? = read("title", "titles")
        return string("title_english", "titleEnglish", "englishTitle", "english_title")
            ?? alternatives?.string("en", "english")
            ?? localized?.string("en", "english")
            ?? titles?.first(where: { $0.string("type")?.lowercased() == "english" })?.string("title", "name")
    }

    var romajiTitle: String? {
        let titles: [Fields]? = read("titles")
        let localized: Fields? = read("title", "titles")
        return string("title_romaji", "titleRomaji", "romajiTitle", "romaji")
            ?? localized?.string("romaji")
            ?? titles?.first(where: { $0.string("type")?.lowercased() == "romaji" })?.string("title", "name")
            ?? string("title", "name")
            ?? titles?.first(where: { $0.string("type")?.lowercased() == "default" })?.string("title", "name")
    }

    /// The Japanese title: MyAnimeList's `title_japanese`, AniList's `native`,
    /// or the Jikan titles row of that type. A row that carries none has no
    /// Japanese name, and its page shows the name it does have.
    var japaneseTitle: String? {
        let titles: [Fields]? = read("titles")
        let localized: Fields? = read("title", "titles")
        return string("title_japanese", "titleJapanese", "japaneseTitle", "japanese_title")
            ?? localized?.string("native", "japanese")
            ?? titles?.first(where: {
                ["japanese", "native"].contains($0.string("type")?.lowercased() ?? "")
            })?.string("title", "name")
    }

    var includesEnglishTitleField: Bool {
        ["title_english", "titleEnglish", "englishTitle", "english_title", "alternative_titles", "alternativeTitles"]
            .contains { values.contains(Key(stringValue: $0)) }
    }

    var image: URL? {
        let images: Fields? = read("images")
        let jpg: Fields? = images?.read("jpg")
        let webp: Fields? = images?.read("webp")
        let large = jpg?.string("large_image_url") ?? webp?.string("large_image_url") ?? images?.string("large")
        let standard = jpg?.string("image_url") ?? webp?.string("image_url")
        let direct = string("imageUrl", "image", "avatarUrl", "avatar", "picture")
        let mainPicture: Fields? = read("main_picture")
        return publicURL(large ?? standard ?? mainPicture?.string("large", "medium") ?? direct)
    }
}

/// Freshness reported by Jikan Edge for public user data. The proxy answers
/// with `meta = {cached, stale, refreshFailed, fetchedAt}`.
struct CatalogFreshness: Equatable {
    var isStale = false
    var fetchedAt: Date?

    init(_ meta: Fields? = nil) {
        let stale: Bool? = meta?.read("stale")
        let refreshFailed: Bool? = meta?.read("refreshFailed")
        isStale = (stale ?? false) || (refreshFailed ?? false)
        if let raw = meta?.string("fetchedAt") {
            let date = activityDate(raw)
            fetchedAt = date == .distantPast ? nil : date
        }
    }
}

enum TitleLanguage: String, CaseIterable, Identifiable {
    case english = "English"
    case romaji = "Romaji"
    /// The name the title is known by in Japan: MyAnimeList's `title_japanese`.
    case japanese = "Japanese"

    var id: String { rawValue }
}

func publicURL(_ raw: String?) -> URL? {
    guard let raw, let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
    return url
}

struct Title: Identifiable, Hashable, Codable {
    let malID: Int
    let kind: Kind
    private(set) var name: String
    let original: String
    private(set) var image: URL?
    private var english: String?
    private var japanese: String?
    private var sparseTitle: Bool?
    var englishName: String? { english ?? (name == original ? nil : name) }
    var japaneseName: String? { japanese }

    /// The name a reader should see for the stored preferred-language setting.
    func displayName(for language: String) -> String {
        if language == TitleLanguage.japanese.rawValue {
            return japanese ?? (name.isEmpty ? original : name)
        }
        if language == TitleLanguage.romaji.rawValue {
            return original.isEmpty ? name : original
        }
        return name.isEmpty ? original : name
    }
    var needsTitleLookup: Bool { sparseTitle == true && englishName == nil }
    let score: Double?
    let format: String?
    let total: Int?
    let members: Int?
    let synopsis: String?
    let genres: [String]?
    let releaseYear: Int?
    let catalogStatus: String?
    /// The weekly slot a title that is still on the air takes, the date its
    /// first episode aired and whether it is on the air: together they say
    /// which episode comes next and whether the reader is caught up.
    let slot: AiringSlot?
    let premiere: Date?
    let isAiring: Bool
    var id: String { "\(kind.rawValue)-\(malID)" }
    var malURL: URL { URL(string: "https://myanimelist.net/\(kind.rawValue)/\(malID)")! }

    init?(_ fields: Fields, kind: Kind) {
        let english = fields.englishTitle
        guard let id: Int = fields.read("mal_id", "malId", "id"), id > 0,
              let original = fields.romajiTitle ?? english else { return nil }
        malID = id
        self.kind = kind
        self.original = original
        self.english = english
        japanese = fields.japaneseTitle
        name = english ?? original
        sparseTitle = !fields.includesEnglishTitleField
        image = fields.image
        score = fields.read("score", "mean")
        format = fields.string("type", "mediaType") ?? fields.string("media_type")?.uppercased()
        let count: Int? = fields.read("episodes", "chapters", "total", "num_episodes", "num_chapters")
        total = count.flatMap { $0 > 0 ? $0 : nil }
        members = fields.read("members")
        synopsis = fields.string("synopsis")
        let genreRows: [Fields]? = fields.read("genres")
        genres = (fields.read("genres") as [String]?) ?? genreRows?.compactMap { $0.string("name") }
        let dates: Fields? = fields.read(kind == .anime ? "aired" : "published")
        let parts: Fields? = dates?.read("prop")
        let start: Fields? = parts?.read("from")
        let dateYear = (dates?.string("from") ?? fields.string("start_date")).flatMap { Int($0.prefix(4)) }
        let year = (fields.read("year") as Int?) ?? (start?.read("year") as Int?) ?? dateYear
        releaseYear = year.flatMap { $0 > 0 ? $0 : nil }
        catalogStatus = fields.string("status")
        slot = AiringSlot(fields.read("broadcast"))
        let airing: Bool? = fields.read("airing")
        let status = (catalogStatus ?? "").lowercased().replacingOccurrences(of: "_", with: " ")
        isAiring = airing == true || status == "currently airing"
        premiere = (dates?.string("from") ?? fields.string("start_date")).flatMap { raw -> Date? in
            let date = activityDate(raw)
            return date == .distantPast ? nil : date
        }
    }

    /// A title opened from a page that knows an id and a name but no full
    /// payload: the AniList mirror names a title by its MyAnimeList id, and the
    /// detail page fetches the rest. The sparse copy carries no facts of its own,
    /// so nothing is shown before the payload lands that could be wrong.
    init(malID: Int, kind: Kind, name: String, image: URL?) {
        self.malID = malID
        self.kind = kind
        self.name = name
        original = name
        self.image = image
        english = nil
        japanese = nil
        sparseTitle = false
        score = nil
        format = nil
        total = nil
        members = nil
        synopsis = nil
        genres = nil
        releaseYear = nil
        catalogStatus = nil
        slot = nil
        premiere = nil
        isAiring = false
    }

    /// The next airing of this title, while it is still on the air.
    func nextAiring(schedule: AiringSchedule? = nil, after now: Date = .now) -> AiringProgress? {
        AiringProgress.next(
            slot: slot, premiere: premiere, total: total, isAiring: isAiring, schedule: schedule,
            after: now)
    }

    func fillingEnglishName(from cachedName: String?) -> Title {
        guard englishName == nil, let cachedName else { return self }
        var result = self
        result.english = cachedName
        result.name = cachedName
        return result
    }

    func fillingTitleAndImage(from other: Title?) -> Title {
        guard let other, id == other.id else { return self }
        var result = self
        if let preferred = englishName ?? other.englishName {
            result.english = preferred
            result.name = preferred
        }
        result.image = image ?? other.image
        return result
    }
}

struct ListDetails: Codable, Equatable {
    var repeatCount = 0
    var startDate = ""
    var finishDate = ""
    var notes = ""

    func changes(from original: Self) -> ListDetailPatch? {
        guard self != original else { return nil }
        return ListDetailPatch(
            repeatCount: repeatCount == original.repeatCount ? nil : repeatCount,
            startDate: startDate == original.startDate ? nil : startDate,
            finishDate: finishDate == original.finishDate ? nil : finishDate,
            notes: notes == original.notes ? nil : notes
        )
    }
}

struct ListDetailPatch: Encodable {
    let repeatCount: Int?
    let startDate: String?
    let finishDate: String?
    let notes: String?
}

struct ListEntry: Identifiable, Codable, Equatable {
    let title: Title
    let status: String
    let progress: Int
    let rating: Int
    let updated: String
    let details: ListDetails?
    /// Whether MyAnimeList holds the entry in a rewatch or reread: it keeps that
    /// as a watching or reading entry with a flag, so the status alone cannot
    /// tell the two apart.
    var isRestarting: Bool? = nil
    var id: String { title.id }

    var restorationChange: ListChange {
        ListChange(status: status, progress: progress, rating: rating,
                   details: details?.changes(from: ListDetails()), restarts: isRestarting)
    }

    init(_ fields: Fields, title: Title, fallback: ListChange? = nil, previous: ListEntry? = nil) {
        self.title = title
        status = fields.string("status") ?? fallback?.status ?? title.kind.statuses.last!
        progress = fields.read("num_episodes_watched", "num_chapters_read") ?? fallback?.progress ?? 0
        rating = fields.read("score") ?? fallback?.rating ?? 0
        updated = fields.string("updated_at") ?? Date().ISO8601Format()
        isRestarting = fields.read("is_rewatching", "is_rereading") ?? fallback?.restarts ?? previous?.isRestarting

        let prior = previous?.details ?? ListDetails()
        let count: Int? = fields.read("num_times_rewatched", "num_times_reread")
        let start: String? = fields.read("start_date")
        let finish: String? = fields.read("finish_date")
        let notes: String? = fields.read("comments")
        details = ListDetails(
            repeatCount: count ?? fallback?.details?.repeatCount ?? prior.repeatCount,
            startDate: start ?? fallback?.details?.startDate ?? prior.startDate,
            finishDate: finish ?? fallback?.details?.finishDate ?? prior.finishDate,
            notes: notes ?? fallback?.details?.notes ?? prior.notes
        )
    }
}

struct ListChange: Encodable {
    var status: String
    var progress: Int
    var rating: Int
    var details: ListDetailPatch? = nil
    /// Whether the change starts or ends a rewatch: `nil` leaves the flag as
    /// MyAnimeList holds it, which is what every other edit does.
    var restarts: Bool? = nil
}

struct CustomTitleList: Identifiable, Codable, Hashable {
    var id = UUID()
    let name: String
    var titles: [Title] = []
}

struct ListOrganization: Codable {
    var lists: [CustomTitleList] = []
    var hidden: Set<String> = []
}

struct Account: Codable, Equatable {
    let id: Int
    let name: String
    let image: URL?
}

struct Friend: Identifiable, Hashable, Codable {
    let name: String
    let avatar: URL?
    var id: String { name.lowercased() }

    init?(_ fields: Fields) {
        guard let name = fields.string("username", "name"),
              name.range(of: #"^[A-Za-z0-9_-]{1,32}$"#, options: .regularExpression) != nil else { return nil }
        self.name = name
        avatar = fields.image
    }

    /// A friend as a profile page names them, beside their picture, so the list
    /// the page draws is the list the app already knows how to draw.
    init(name: String, avatar: URL?) {
        self.name = name
        self.avatar = avatar
    }
}

struct FriendUpdate: Identifiable, Codable {
    let friend: Friend
    let title: Title
    let status: String?
    let score: Int?
    let progress: Int?
    let total: Int?
    let date: String?
    var id: String { friend.id + title.id }

    init(friend: Friend, title: Title, fields: Fields) {
        self.friend = friend
        self.title = title
        status = fields.string("status")
        score = fields.read("score")
        progress = fields.read("progress", "episodesWatched", "chaptersRead", "watchedEpisodes", "readChapters")
        total = fields.read("total") ?? title.total
        let rawDate = fields.string("updatedAt", "updated_at", "date")
        let parsedDate = activityDate(rawDate)
        date = parsedDate == .distantPast ? rawDate : parsedDate.formatted(.iso8601)
    }

    var activityPhrase: String {
        let status = status?.lowercased().replacingOccurrences(of: "_", with: " ")
        if status == "completed" { return "completed" }
        if status?.hasPrefix("plan to") == true { return "plans to \(title.kind == .anime ? "watch" : "read")" }
        if status == "dropped" { return "dropped" }
        if status == "on hold" { return "put on hold" }
        if let progress = progress, progress > 0 {
            let unit = title.kind == .anime ? "episode" : "chapter"
            return "\(title.kind == .anime ? "watched" : "read") through \(unit) \(progress) of"
        }
        return "updated"
    }

    var activityDescription: String {
        if let status, ["completed", "dropped", "on hold", "plan to watch", "plan to read"]
            .contains(status.lowercased().replacingOccurrences(of: "_", with: " ")) {
            return statusLabel(status)
        }
        if let progress, progress > 0 {
            let count = total.flatMap { $0 > 0 ? "\(progress) / \($0)" : nil } ?? "\(progress)"
            return "\(count) \(title.kind.unit.lowercased())"
        }
        return status.map(statusLabel) ?? "Updated \(title.kind.rawValue) list"
    }

    var activityDetails: String {
        [score.flatMap { $0 > 0 ? "\($0)/10" : nil }, date.map { displayDate($0) }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct TitleReview: Identifiable, Hashable {
    let id: String
    let url: URL?
    let author: String
    let avatar: URL?
    let date: String?
    let text: String
    let tag: String?
    let rating: Int?
    let spoiler: Bool

    var ratingLabel: String? {
        rating.flatMap { (1...10).contains($0) ? "\($0)/10" : nil }
    }

    var displayedDate: String? {
        let value = displayDate(date)
        return value.isEmpty ? nil : value
    }

    init?(_ fields: Fields) {
        // Tenrai serves Jikan's shape (`review`, `mal_id`, `user`), and the Jikan
        // Edge fallback serves its own (`reviewText`, `reviewId`, `username`):
        // reading only one of them dropped every review the fallback answered,
        // so a title page showed a Reviews section with nothing in it.
        guard let text = fields.string("review", "text", "reviewText") else { return nil }
        let user: Fields? = fields.read("user")
        let tags: [String] = fields.read("tags") ?? [fields.string("tag")].compactMap { $0 }
        self.text = text
        author =
            user?.string("username", "name") ?? fields.string("username", "user")
            ?? "MyAnimeList member"
        avatar = user?.image ?? fields.image
        date = fields.string("date")
        url = publicURL(fields.string("url"))
        let malID: Int? = fields.read("mal_id", "malId", "reviewId", "id")
        id = malID.map(String.init) ?? url?.absoluteString ?? "\(author)|\(date ?? "")|\(text)"
        tag = tags.first { ["Recommended", "Mixed Feelings", "Not Recommended"].contains($0) }
        rating = fields.read("score")
        spoiler =
            (fields.read("is_spoiler", "isSpoiler") ?? false)
            || tags.contains { $0.localizedCaseInsensitiveContains("spoiler") }
    }
}

/// A MyAnimeList interest stack: a curated group of titles. Tenrai serves the
/// stacks that contain a title at `/anime/{id}/stacks` and `/manga/{id}/stacks`,
/// and one stack with all of its entries at `/stacks/{id}`.
struct InterestStack: Identifiable, Hashable {
    let id: Int
    let kind: Kind
    let name: String
    let summary: String?
    let author: String
    let authorURL: URL?
    let url: URL?
    let restacks: Int
    let entryCount: Int
    let isOfficial: Bool
    let isChallenge: Bool
    let isSpoiler: Bool
    let created: Date?

    init?(_ fields: Fields) {
        guard let id: Int = fields.read("mal_id", "malId", "id"), id > 0,
              let name = fields.string("title", "name")
        else { return nil }
        self.id = id
        self.name = name
        kind = fields.string("stack_type", "stackType")?.lowercased() == "manga" ? .manga : .anime
        summary = fields.string("description", "synopsis")
        author = fields.string("author_username", "authorUsername", "username") ?? "MyAnimeList member"
        authorURL = publicURL(fields.string("author_url", "authorUrl"))
        url = publicURL(fields.string("url"))
        restacks = fields.read("restack_count", "restackCount") ?? 0
        entryCount = fields.read("entry_count", "entryCount") ?? 0
        isOfficial = fields.read("is_official", "isOfficial") ?? false
        isChallenge = fields.read("is_challenge", "isChallenge") ?? false
        isSpoiler = fields.read("is_spoiler", "isSpoiler") ?? false
        let rawCreated = fields.string("created_at", "createdAt")
        let parsed = activityDate(rawCreated)
        created = parsed == .distantPast ? nil : parsed
    }

    /// A stack a link named only by its id. The page it opens replaces this with
    /// the stack its response describes.
    init(id: Int, kind: Kind) {
        self.id = id
        self.kind = kind
        name = "Interest Stack"
        summary = nil
        author = "MyAnimeList member"
        authorURL = nil
        url = nil
        restacks = 0
        entryCount = 0
        isOfficial = false
        isChallenge = false
        isSpoiler = false
        created = nil
    }
}

/// One title inside a stack, with the stack author's score and note for it.
struct StackEntry: Identifiable {
    let title: Title
    let position: Int
    let note: String?
    let score: Int?
    /// A stack can list the same title more than once, so the position is part
    /// of the row identity rather than the title alone.
    var id: String { "\(position)-\(title.id)" }

    init?(_ fields: Fields, kind: Kind) {
        guard let title = Title(fields, kind: kind) else { return nil }
        self.title = title
        position = fields.read("position") ?? 0
        note = fields.string("note")
        let rating: Double? = fields.read("author_score", "authorScore")
        score = rating.flatMap { (1...10).contains(Int($0)) ? Int($0) : nil }
    }
}

/// The stack a page returns: its header and its entries. The header is parsed
/// because its `stack_type` tells the entries how to decode, and because a page
/// opened from a link is pushed with an id alone and draws its header from here.
struct StackDetail {
    let stack: InterestStack
    let entries: [StackEntry]

    init?(_ response: Fields) {
        let row: Fields = response.read("data") ?? response
        guard let stack = InterestStack(row) else { return nil }
        self.stack = stack
        let rows: [Fields] = row.read("entries") ?? row.read("items") ?? []
        entries = rows.compactMap { StackEntry($0, kind: stack.kind) }
    }
}

/// A stack link inside prose. Interest stacks chain themselves with lines like
/// "Part 2: https://myanimelist.net/stacks/6746", so a description draws those
/// links as controls that open the stack they name instead of a web page.
enum StackLink {
    enum Segment: Hashable {
        case text(String)
        case stack(text: String, id: Int)
    }

    private static let pattern = #"https?://(?:www\.)?myanimelist\.net/stacks/(\d+)"#

    /// The stack a MyAnimeList URL names, when it names one.
    static func stackID(from url: URL) -> Int? {
        guard let host = url.host?.lowercased(),
              host == "myanimelist.net" || host == "www.myanimelist.net"
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 2, parts[0].lowercased() == "stacks", let id = Int(parts[1]), id > 0 else {
            return nil
        }
        return id
    }

    /// The text split so each stack link can be drawn as its own control.
    static func segments(in text: String) -> [Segment] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return [.text(text)]
        }
        var segments: [Segment] = []
        var start = text.startIndex
        for match in expression.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text),
                  let digits = Range(match.range(at: 1), in: text),
                  let id = Int(text[digits]), id > 0
            else { continue }
            if start < whole.lowerBound {
                segments.append(.text(String(text[start..<whole.lowerBound])))
            }
            segments.append(.stack(text: String(text[whole]), id: id))
            start = whole.upperBound
        }
        guard !segments.isEmpty else { return [.text(text)] }
        if start < text.endIndex {
            segments.append(.text(String(text[start...])))
        }
        return segments
    }
}

// Screens that used to be pushed with a destination closure get a value route
// instead: mixing the two navigation styles makes the next value-based push
// appear beneath the destination-pushed screen.
struct StackRoute: Hashable {
    let stack: InterestStack
}

/// The weekly slot an airing anime takes, as MyAnimeList publishes it: a
/// weekday and a time in Japan's zone, which is the one every slot is given
/// in. The title page turns the slot into the countdown it shows.
struct AiringSlot: Hashable, Codable {
    /// The weekday, numbered the way `Calendar` numbers it: 1 is Sunday.
    let weekday: Int
    let hour: Int
    let minute: Int

    private static let weekdays = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4,
        "thursday": 5, "friday": 6, "saturday": 7,
    ]
    private static let names = [
        "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
    ]

    init?(_ broadcast: Fields?) {
        guard let broadcast, let day = broadcast.string("day"), let time = broadcast.string("time") else {
            return nil
        }
        // The payload names a day in the plural ("Sundays") and sometimes in
        // the singular, so the trailing s is the only difference to read past.
        let lowered = day.lowercased()
        let name = lowered.hasSuffix("s") ? String(lowered.dropLast()) : lowered
        guard let weekday = Self.weekdays[name] else { return nil }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else {
            return nil
        }
        self.weekday = weekday
        hour = parts[0]
        minute = parts[1]
    }

    /// The slot as a reader sees it, e.g. "Sunday at 23:15 JST".
    var label: String {
        "\(Self.names[weekday - 1]) at \(String(format: "%02d:%02d", hour, minute)) JST"
    }

    /// When this slot next comes round after `now`. Japan has no daylight
    /// saving, so one fixed zone is exact for every title MyAnimeList lists.
    func next(after now: Date = .now) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        var components = DateComponents()
        components.weekday = weekday
        components.hour = hour
        components.minute = minute
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
    }
}

/// What a title's airing says right now: when its next episode is due, which
/// one that is, and how many have aired. MyAnimeList publishes neither the
/// next episode nor an aired count, so both come from the weekly slot and the
/// premiere date — exact for a run without breaks, and silent about the
/// episode once a run outlasts the length it was announced with.
struct AiringProgress: Equatable {
    let date: Date
    /// The episode that airs at `date`, when it is known.
    let episode: Int?
    /// How many episodes have aired by now, when that is known.
    let aired: Int?

    /// The line a list row and a title page draw: "Episode 9 airs in 14
    /// hours", or "Next episode in 14 hours" when the episode is not known.
    func line(relativeTo now: Date = .now) -> String {
        let away = Self.relative.localizedString(for: date, relativeTo: now)
        guard let episode else { return "Next episode \(away)" }
        return "Episode \(episode) airs \(away)"
    }

    /// One formatter for every countdown: building one per row pass is the
    /// cost a relative date would pay.
    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter
    }()

    /// When a title that is still on the air next airs, from the pieces a
    /// payload carries: its weekly slot, the date it started and the length it
    /// was announced with, or from the schedule AniList publishes for the run.
    static func next(
        slot: AiringSlot?, premiere: Date?, total: Int?, isAiring: Bool,
        schedule: AiringSchedule? = nil, after now: Date = .now
    ) -> AiringProgress? {
        // A published schedule is the run's own: it names the episode that is
        // really next and when it is really due, so a break in the middle of a
        // run no longer shifts every count after it. How many have aired is the
        // one before it.
        if isAiring, let schedule {
            return AiringProgress(date: schedule.date, episode: schedule.episode, aired: max(schedule.episode - 1, 0))
        }
        guard isAiring, let slot, let date = slot.next(after: now) else { return nil }
        guard let premiere else {
            return AiringProgress(date: date, episode: nil, aired: nil)
        }
        // One episode a week, from the first: the slot's place in the run is
        // how many have aired, and the one after it is next. The episode is
        // named only while the run fits the length it was announced with, so a
        // long run with breaks counts slots and says nothing rather than a
        // wrong number; how many aired is still known, and colours the row.
        let aired = max(Int((date.timeIntervalSince(premiere) / (7 * 24 * 60 * 60)).rounded()), 0)
        let episode = total.flatMap { aired + 1 <= $0 ? aired + 1 : nil }
        return AiringProgress(date: date, episode: episode, aired: aired)
    }
}

extension Fields {
    /// The next airing this payload describes, when the title it names is
    /// still on the air.
    func airingProgress(schedule: AiringSchedule? = nil, after now: Date = .now) -> AiringProgress? {
        let airing: Bool? = read("airing")
        let status = (string("status") ?? "").lowercased().replacingOccurrences(of: "_", with: " ")
        let dates: Fields? = read("aired") ?? read("published")
        let premiere = (dates?.string("from") ?? string("start_date")).flatMap { raw -> Date? in
            let date = activityDate(raw)
            return date == .distantPast ? nil : date
        }
        let count: Int? = read("episodes", "num_episodes", "chapters", "num_chapters")
        return AiringProgress.next(
            slot: AiringSlot(read("broadcast")), premiere: premiere,
            total: count.flatMap { $0 > 0 ? $0 : nil },
            isAiring: airing == true || status == "currently airing", schedule: schedule, after: now)
    }
}

struct TitleStacksRoute: Hashable {
    let title: Title
    let stacks: [InterestStack]
    let more: Bool
}

struct TitleCollectionRoute: Hashable {
    let label: String
    let titles: [Title]
    var notes: [String: String] = [:]
    var showsScore = false
}

struct CharactersRoute: Hashable {
    let members: [CastMember]
}

struct TitleReviewsRoute: Hashable {
    let title: Title
    let reviews: [TitleReview]?
    let more: Bool
}

struct TitleReviewRoute: Hashable {
    let title: Title
    let review: TitleReview
}

struct FriendMediaRoute: Hashable {
    let friend: Friend
    let kind: Kind
}

struct CustomListsRoute: Hashable {}

struct CustomListRoute: Hashable {
    let list: CustomTitleList
}



/// A row of MyAnimeList's news feed: the article or topic, the categories it
/// is filed under, its picture, when it was posted, who posted it and how many
/// comments it has.
struct NewsItem: Identifiable, Hashable, Codable {
    let id: Int
    let title: String
    let image: URL?
    let tags: [String]
    let time: String
    let author: String?
    let comments: String
    let url: URL
}



/// One block of a news article, as MyAnimeList's page carries it: a paragraph
/// of text — its markup kept, so the links and the italics it writes are drawn —
/// a picture, or a video the page embeds.
enum NewsBlock: Hashable {
    case text(String)
    case image(URL)
    case video(URL)
}

/// A news paragraph's markup read as styled text. The page writes only a few
/// tags — anchors, italics, bold, underlines and plain spans — so the text is
/// styled here rather than through the system's HTML importer, which spins up
/// a web view and runs the main run loop: called while a view's body is drawn,
/// it crashed the app as soon as the article's paragraphs arrived.
enum NewsMarkup {
    /// The paragraph as a reader reads it: the anchors become links, the
    /// italics and bold become emphasis, and every other tag is dropped.
    static func attributed(_ html: String) -> AttributedString {
        var result = AttributedString()
        var link: URL?
        var italic = 0
        var bold = 0
        var cursor = html.startIndex
        while cursor < html.endIndex {
            guard let open = html[cursor...].firstIndex(of: "<"),
                let close = html[open...].firstIndex(of: ">")
            else {
                append(html[cursor...], link: link, italic: italic, bold: bold, to: &result)
                break
            }
            if open > cursor {
                append(html[cursor..<open], link: link, italic: italic, bold: bold, to: &result)
            }
            let tag = html[html.index(after: open)..<close]
            if tag.hasPrefix("/") {
                switch name(tag.dropFirst()) {
                case "a": link = nil
                case "i", "em": italic = max(italic - 1, 0)
                case "b", "strong": bold = max(bold - 1, 0)
                default: break
                }
            } else {
                switch name(tag) {
                case "a": link = address(in: tag)
                case "i", "em": italic += 1
                case "b", "strong": bold += 1
                default: break
                }
            }
            cursor = html.index(after: close)
        }
        return result
    }

    /// One run of the paragraph's text, with the link and the emphasis the
    /// tags around it wrote, and the entities turned back into characters.
    private static func append(
        _ raw: Substring, link: URL?, italic: Int, bold: Int, to result: inout AttributedString
    ) {
        let text = decoded(String(raw))
        guard !text.isEmpty else { return }
        var part = AttributedString(text)
        if let link { part.link = link }
        if italic > 0 || bold > 0 {
            var intent: InlinePresentationIntent = []
            if italic > 0 { intent.insert(.emphasized) }
            if bold > 0 { intent.insert(.stronglyEmphasized) }
            part.inlinePresentationIntent = intent
        }
        result += part
    }

    /// The tag's name, without its attributes: `a href="…"` is an anchor.
    private static func name(_ tag: Substring) -> String {
        String(tag.prefix { $0.isLetter || $0.isNumber }).lowercased()
    }

    /// The address an anchor names, read from the `href` attribute: a link
    /// without a scheme is left as text rather than offered as a dead link.
    private static func address(in tag: Substring) -> URL? {
        guard let found = tag.range(of: "href", options: .caseInsensitive),
            let equals = tag[found.upperBound...].firstIndex(of: "=")
        else { return nil }
        let after = tag[equals...].dropFirst()
        guard let quote = after.firstIndex(where: { $0 == "\"" || $0 == "'" }) else { return nil }
        let value = after[after.index(after: quote)...]
        guard let end = value.firstIndex(of: after[quote]) else { return nil }
        let raw = decoded(String(value[..<end]))
        guard let url = URL(string: raw), url.scheme != nil else { return nil }
        return url
    }

    /// The text with the entities an HTML paragraph writes turned back into
    /// the characters they stand for: the named ones the page uses, and a
    /// numeric one by its code. Anything else stays as it was written.
    private static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var cursor = text.startIndex
        while cursor < text.endIndex {
            guard text[cursor] == "&", let end = text[cursor...].firstIndex(of: ";"),
                text.distance(from: cursor, to: end) <= 10
            else {
                result.append(text[cursor])
                cursor = text.index(after: cursor)
                continue
            }
            let body = text[text.index(after: cursor)..<end]
            guard let mark = mark(for: body) else {
                result.append(text[cursor])
                cursor = text.index(after: cursor)
                continue
            }
            result += mark
            cursor = text.index(after: end)
        }
        return result
    }

    /// The character an entity stands for, by name or by code, or nothing
    /// when the page wrote something that is not one.
    private static func mark(for body: Substring) -> String? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let code: UInt32?
            if digits.hasPrefix("x") || digits.hasPrefix("X") {
                code = UInt32(digits.dropFirst(), radix: 16)
            } else {
                code = UInt32(digits)
            }
            return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        return named[String(body)]
    }

    /// The named entities MyAnimeList's news paragraphs write.
    private static let named = [
        "amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": "\u{00A0}",
        "hellip": "…", "mdash": "—", "ndash": "–", "middot": "·",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
        "copy": "©", "reg": "®", "trade": "™", "deg": "°", "times": "×",
        "aacute": "á", "agrave": "à", "acirc": "â", "auml": "ä", "atilde": "ã",
        "eacute": "é", "egrave": "è", "ecirc": "ê", "euml": "ë",
        "iacute": "í", "igrave": "ì", "icirc": "î", "iuml": "ï",
        "oacute": "ó", "ograve": "ò", "ocirc": "ô", "ouml": "ö", "otilde": "õ",
        "uacute": "ú", "ugrave": "ù", "ucirc": "û", "uuml": "ü", "ntilde": "ñ",
    ]
}

/// A MyAnimeList page a news article's text links to, as the address names
/// it: the pages the app draws itself — a title, a character, a voice actor or
/// mangaka, and a reader's profile. Any other address, and an address on
/// another site, is left to open where links open.
enum MALLink: Hashable {
    case title(kind: Kind, malID: Int)
    case character(id: Int, name: String)
    case person(id: Int, name: String)
    case profile(name: String)

    init?(_ url: URL) {
        guard let host = url.host?.lowercased(),
            host == "myanimelist.net" || host == "www.myanimelist.net"
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2 else { return nil }
        switch parts[0].lowercased() {
        case "anime", "manga":
            guard let id = Int(parts[1]), id > 0 else { return nil }
            self = .title(kind: parts[0].lowercased() == "anime" ? .anime : .manga, malID: id)
        case "character":
            guard let id = Int(parts[1]), id > 0 else { return nil }
            self = .character(id: id, name: Self.slug(parts, at: 2))
        case "people":
            guard let id = Int(parts[1]), id > 0 else { return nil }
            self = .person(id: id, name: Self.slug(parts, at: 2))
        case "profile":
            let name = parts[1]
            guard name.range(of: #"^[A-Za-z0-9_-]{1,32}$"#, options: .regularExpression) != nil
            else { return nil }
            self = .profile(name: name)
        default:
            return nil
        }
    }

    /// The name an address carries after the id (`/people/31255/Rinne_Ishida`),
    /// read as a title the page can draw while its profile is still loading.
    private static func slug(_ parts: [String], at index: Int) -> String {
        guard index < parts.count else { return "" }
        let decoded = parts[index].removingPercentEncoding ?? parts[index]
        return decoded.replacingOccurrences(of: "_", with: " ")
    }
}

/// A video a news article embeds: YouTube's embed page names the video by its
/// id and the page it plays on, so the app plays it in its own player — the
/// way a title's trailer plays — instead of handing the embed to a browser,
/// where the player answers "Error 153" without the app's referrer.
enum NewsVideo {
    /// The video's id, read from an embed address or a watch or share link, or
    /// nothing when the address names no YouTube video the app can play.
    static func identifier(in url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        guard host == "youtu.be" || host.hasSuffix("youtube.com") || host.hasSuffix("youtube-nocookie.com")
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        var id: String? = host == "youtu.be" ? parts.first : nil
        if id == nil,
            let index = parts.firstIndex(where: { ["embed", "shorts", "v", "live"].contains($0.lowercased()) }),
            index + 1 < parts.count
        {
            id = parts[index + 1]
        }
        if id == nil {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            id = query?.first { $0.name == "v" }?.value
        }
        guard let id, id.range(of: #"^[A-Za-z0-9_-]{1,32}$"#, options: .regularExpression) != nil
        else { return nil }
        return id
    }

    /// The page YouTube plays the video on, for the link out of the app's own
    /// player.
    static func watchPage(for url: URL) -> URL? {
        guard let id = identifier(in: url) else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(id)")
    }
}

/// The time line MyAnimeList's news page writes for an article — "7 hours
/// ago", "Yesterday, 9:46 PM" or "Dec 15, 9:25 PM" — read back into the
/// moment it names and written again for a discussion topic, so the two are
/// drawn in one list, newest first.
enum NewsTime {
    /// The moment the line names, or nothing when the line is not one of the
    /// forms the page writes.
    static func date(from line: String, relativeTo now: Date = .now) -> Date? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let words = text.lowercased().split(separator: " ")
        if words.count == 3, words[2] == "ago", let value = Int(words[0]) {
            let unit: Calendar.Component
            switch words[1] {
            case "minute", "minutes": unit = .minute
            case "hour", "hours": unit = .hour
            case "day", "days": unit = .day
            default: return nil
            }
            return Calendar.current.date(byAdding: unit, value: -value, to: now)
        }
        let lowered = text.lowercased()
        if lowered.hasPrefix("yesterday") || lowered.hasPrefix("today") {
            let clockLine = text.split(separator: ",", maxSplits: 1).last.map(String.init) ?? ""
            guard let moment = clock.date(from: clockLine) else { return nil }
            let parts = Calendar.current.dateComponents([.hour, .minute], from: moment)
            let shift = lowered.hasPrefix("yesterday") ? -1 : 0
            let day = Calendar.current.date(byAdding: .day, value: shift, to: now) ?? now
            return Calendar.current.date(
                bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day)
        }
        guard let date = dated.date(from: text) else { return nil }
        // A day without a year that lands after today was last year's.
        if date > now.addingTimeInterval(86_400) {
            return Calendar.current.date(byAdding: .year, value: -1, to: date) ?? date
        }
        return date
    }

    /// The line a topic's moment is drawn as: "3 hours ago" or "yesterday",
    /// the way the news page writes an article's line.
    static func text(for date: Date, relativeTo now: Date = .now) -> String {
        relative.localizedString(for: date, relativeTo: now)
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter
    }()

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    private static let dated: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.defaultDate = Date()
        formatter.dateFormat = "MMM d, h:mm a"
        return formatter
    }()
}

/// A discussion topic MyAnimeList's forum lists — a chapter or an episode
/// discussion, "The Spark in Your Eyes Chapter 39 Discussion" — with the
/// day it was posted, who posted it and how many replies it has. The
/// chapter and episode boards are the forum's public pages, so the app
/// draws these in the News tab beside the articles while the reader is
/// signed in.
struct NewsTopic: Identifiable, Hashable, Codable {
    let id: Int
    let title: String
    let createdAt: Date
    let author: String?
    let posts: Int

    var url: URL { URL(string: "https://myanimelist.net/forum/?topicid=\(id)")! }

    /// Whether the topic is a chapter or an episode discussion, the two the
    /// official app draws in its news feed: its title ends with "Discussion"
    /// and names a chapter or an episode before it.
    var isDiscussion: Bool { marker != nil }

    /// The work the discussion is about, as the title opens it: the text
    /// before "Chapter 39" or "Episode 12".
    var subject: String {
        guard let marker else { return title }
        return String(title[..<marker.range.lowerBound]).trimmingCharacters(in: .whitespaces)
    }

    /// What the discussion is about: a chapter is a manga's and an episode is
    /// an anime's, so the topic looks its work up in the right catalog.
    var kind: Kind? { marker?.kind }

    /// The chapter or episode a discussion names, with the kind it makes it.
    private var marker: (range: Range<String.Index>, kind: Kind)? {
        guard title.lowercased().hasSuffix("discussion") else { return nil }
        for (name, kind) in [(" Chapter ", Kind.manga), (" Episode ", Kind.anime)] {
            if let range = title.range(of: name, options: .caseInsensitive) { return (range, kind) }
        }
        return nil
    }

    /// A discussion as a forum row names it: the topic's id and title, the
    /// day it was posted, who posted it and how many replies it has.
    init?(id: Int, title: String?, created: Date, author: String?, posts: Int) {
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let writer = author?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id > 0, !name.isEmpty, created != .distantPast else { return nil }
        self.id = id
        self.title = name
        createdAt = created
        self.author = writer.flatMap { $0.isEmpty ? nil : $0 }
        self.posts = posts
    }

    init?(_ fields: Fields) {
        let creator: Fields? = fields.read("created_by", "createdBy")
        guard let id: Int = fields.read("id") else { return nil }
        self.init(
            id: id, title: fields.string("title"),
            created: activityDate(fields.string("created_at", "createdAt")),
            author: creator?.string("name"),
            posts: fields.read("number_of_posts", "numberOfPosts", "number_of_replies") ?? 0)
    }

    /// The discussions a forum page lists: one for every topic its table
    /// carries. A row names the topic by its id and its title, who posted
    /// it, the day it was posted and how many replies it has; a row that
    /// names no topic, or no day the page writes, is left out.
    static func topics(in html: String, now: Date = .now) -> [NewsTopic] {
        // Every topic row opens with the same tag, so the page is cut at
        // that tag and each piece is one row's markup.
        html.components(separatedBy: #"<tr id="topicRow"#).dropFirst().compactMap { row in
            guard let id = API.first(#"data-topic-id="(\d+)""#, in: row).flatMap(Int.init),
                let title = API.first(#"<a href="/forum/\?topicid=\d+"\s*>(.*?)</a>"#, in: row)
            else { return nil }
            let author = API.first(
                #"forum_postusername"><a href="/profile/[^"]*">([^<]*)</a>"#, in: row)
            let replies =
                API.first(#"<td align="center" width="75"[^>]*>(\d+)</td>"#, in: row)
                .flatMap(Int.init) ?? 0
            return NewsTopic(
                id: id, title: decoded(title),
                created: day(API.first(#"<span class="lightLink">([^<]*)</span>"#, in: row), now: now),
                author: author.map(decoded), posts: replies)
        }
    }

    /// The day a forum row's date names, at its start: the page names the
    /// day a topic was posted rather than the moment, so a topic is placed
    /// with the day's news. A day written without a year — the page names
    /// this year's days alone — that lands past tomorrow was last year's,
    /// which is what a page naming its days in a zone ahead of this
    /// device's reads as around the new year.
    private static func day(_ text: String?, now: Date) -> Date {
        guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty
        else { return .distantPast }
        let calendar = Calendar.current
        if let date = datedDay.date(from: value) { return calendar.startOfDay(for: date) }
        guard let parsed = yearlessDay.date(from: value) else { return .distantPast }
        let parts = calendar.dateComponents([.month, .day], from: parsed)
        var day =
            calendar.date(
                from: DateComponents(
                    year: calendar.component(.year, from: now), month: parts.month, day: parts.day))
            ?? .distantPast
        if day > now.addingTimeInterval(86_400) {
            day = calendar.date(byAdding: .year, value: -1, to: day) ?? day
        }
        return day
    }

    /// A row's text as a reader reads it, with the entities the page writes
    /// turned back into the characters they stand for.
    private static func decoded(_ text: String) -> String {
        var value = text
        for (entity, mark) in [
            ("&#039;", "'"), ("&#39;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"),
            ("&amp;", "&"),
        ] {
            value = value.replacingOccurrences(of: entity, with: mark)
        }
        return value
    }

    /// A forum row's date written with its year: "Apr 17, 2017".
    private static let datedDay: DateFormatter = dayFormatter("MMM d, yyyy")
    /// A forum row's date for the current year, with no year: "Dec 17".
    private static let yearlessDay: DateFormatter = dayFormatter("MMM d")

    private static func dayFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.defaultDate = Date()
        formatter.dateFormat = format
        return formatter
    }
}

/// A news article as its page carries it: the title, when it was posted and who
/// wrote it, its categories, the blocks of its body, and the address it opens
/// outside the app when the reader asks for the page itself.
struct NewsArticle: Hashable {
    let id: Int
    let title: String
    let time: String
    let author: String?
    let comments: String
    let tags: [String]
    let body: [NewsBlock]
    let url: URL
}

/// The article a Feed row opens, with the row it was tapped on so the page draws
/// the title at once rather than a blank bar while the body is read.
struct NewsArticleRoute: Hashable {
    let item: NewsItem
}

/// A company MyAnimeList credits with an anime — a studio, a producer or a
/// licensor — as the catalog's producers answer for it: the logo on its page,
/// the names it is known by, the favorites it holds, the date it was
/// established, how many anime credit it and its history.
struct Company: Identifiable, Hashable {
    let id: Int
    let name: String
    let japaneseName: String?
    let synonyms: [String]
    let image: URL?
    let favorites: Int
    let established: Date?
    let about: String?
    let count: Int
    let external: [CompanyLink]

    init?(_ fields: Fields) {
        guard let id: Int = fields.read("mal_id", "malId", "id"), id > 0 else { return nil }
        let titles: [Fields] = fields.read("titles") ?? []
        let defaultName = titles.first { $0.string("type")?.lowercased() == "default" }?
            .string("title", "name")
        guard let name = defaultName ?? fields.string("name") else { return nil }
        self.id = id
        self.name = name
        let japanese = titles.first {
            ["japanese", "native"].contains($0.string("type")?.lowercased() ?? "")
        }
        japaneseName = japanese?.string("title", "name")
        synonyms = titles
            .filter { $0.string("type")?.lowercased() == "synonym" }
            .compactMap { $0.string("title", "name") }
        let images: Fields? = fields.read("images")
        let jpg: Fields? = images?.read("jpg")
        image = publicURL(jpg?.string("image_url") ?? fields.string("imageUrl", "image"))
        favorites = fields.read("favorites") ?? 0
        let founded = activityDate(fields.string("established"))
        established = founded == .distantPast ? nil : founded
        about = fields.string("about", "biography")
        count = fields.read("count") ?? 0
        let links: [Fields] = fields.read("external") ?? []
        external = links.compactMap(CompanyLink.init)
    }
}

/// A link a company's page carries: its official site, a social account or an
/// encyclopedia entry, as the catalog names it.
struct CompanyLink: Identifiable, Hashable {
    let name: String
    let url: URL
    var id: String { url.absoluteString }

    init?(_ fields: Fields) {
        guard let name = fields.string("name", "title"),
            let url = fields.string("url").flatMap(URL.init(string:))
        else { return nil }
        self.name = name
        self.url = url
    }
}

/// A manga magazine MyAnimeList lists — "Shounen Jump (Weekly)" — as the
/// catalog's magazines answer for it: the name it is published under and how
/// many manga it holds. The titles themselves are read from the catalog.
struct Magazine: Identifiable, Hashable {
    let id: Int
    let name: String
    let count: Int

    init?(_ fields: Fields) {
        guard let id: Int = fields.read("mal_id", "malId", "id"), id > 0,
            let name = fields.string("name")
        else { return nil }
        self.id = id
        self.name = name
        count = fields.read("count") ?? 0
    }
}

/// A company's page, opened from a studio or producer chip on a title: by the
/// name the chip carries, since the catalog finds the company by its name and
/// the id a title's payload carries cannot be trusted to be the company's own.
struct CompanyRoute: Hashable {
    let name: String
    let kind: Kind
}

/// A magazine's page, opened from a manga's serialization chip: by the name
/// the chip carries, which the catalog finds among the magazines.
struct MagazineRoute: Hashable {
    let name: String
}

/// The catalogue of magazines, opened from the catalog browser.
struct MagazinesRoute: Hashable {}

/// The catalogue of companies, opened from the catalog browser.
struct CompaniesRoute: Hashable {}
