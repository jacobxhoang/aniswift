import Kingfisher
import SwiftUI
import UIKit
import WebKit

private struct ListStatusGlass: ViewModifier {
    let isInteractive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(isInteractive), in: .capsule)
        } else {
            content
                .background(.thinMaterial, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(Palette.border).allowsHitTesting(false)
                }
        }
    }
}

struct ListStatusHeader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let count: Int
    let expanded: Bool
    let partial: Bool
    var isInteractive = true
    let toggle: () -> Void

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                toggle()
            }
        } label: {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(count)\(partial ? "+" : "")").monospacedDigit()
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: expanded)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(ListStatusGlass(isInteractive: isInteractive))
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .disabled(!isInteractive)
    }
}

/// The orders a list can be read in. Every order is written ascending here and
/// read the other way when the sheet asks for it, so one comparator serves both
/// directions.
enum ListSort: String, CaseIterable, Identifiable, Codable {
    case title = "Title"
    case recent = "Recently updated"
    case rating = "My rating"
    case progress = "My progress"
    case score = "Average score"

    var id: Self { self }

    /// The direction a reader wants first: names read A to Z, everything else
    /// reads newest or highest first.
    var readsDescending: Bool { self != .title }
}

/// What a list asks of an entry. Every chip that is on has to hold, so Has
/// Score with Has Notes keeps only the entries that have both.
enum ListDetailFilter: String, CaseIterable, Identifiable, Codable {
    case score = "Has Score"
    case progress = "Has Progress"
    case notes = "Has Notes"
    case rewatched = "Rewatched / Reread"
    case customLists = "Custom Lists"

    var id: Self { self }
}

/// How a list is ordered and narrowed. It is remembered per kind, so a reader
/// who sorts by score and hides finished titles finds the same list next time.
struct ListFilter: Codable, Equatable {
    var sort = ListSort.title
    var descending = false
    var statuses: Set<String>
    var formats: Set<String>
    var details: Set<ListDetailFilter> = []
    var year = ""

    /// Everything kept: every status, every format, no requirement and no year.
    /// This is what Reset returns to and what a first visit starts on.
    static func defaults(for kind: Kind) -> ListFilter {
        ListFilter(statuses: Set(kind.statuses), formats: Set(kind.formats))
    }

    /// The formats a list offers, taken from the kind itself: an anime list has
    /// TV and movies, a manga list manga and novels, and they share none.
    static func formats(for kind: Kind) -> [String] { kind.formats }

    /// Whether anything narrows the list, so the screen can say so and offer to
    /// clear it. The order the list is read in is not a filter.
    func isFiltering(for kind: Kind) -> Bool {
        statuses != Set(kind.statuses) || formats != Set(kind.formats) || !details.isEmpty
            || !year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Everything a tap in the sheet can change, without the year a reader
    /// types, so the sheet's haptic fires on a chip and not on every digit.
    var selectionKey: String {
        let statuses = statuses.sorted().joined(separator: ",")
        let formats = formats.sorted().joined(separator: ",")
        let details = details.map(\.rawValue).sorted().joined(separator: ",")
        return "\(sort.rawValue)-\(descending)-\(statuses)-\(formats)-\(details)"
    }

    /// The year a reader typed, as a number, when it is one.
    var yearNumber: Int? {
        let digits = year.trimmingCharacters(in: .whitespacesAndNewlines)
        guard digits.count == 4 else { return nil }
        return Int(digits)
    }

    /// MyAnimeList names a format its own way ("tv", "tv_special", "lightnovel"),
    /// so a chip and a title compare with every mark that is not a letter or a
    /// digit taken out: Light Novel reads as lightnovel either way.
    static func formatName(_ raw: String) -> String {
        raw.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    // MARK: Remembering

    /// The filter a list opens with: the one it was last left on, or everything
    /// kept. A saved set naming a status or a format this kind does not have is
    /// dropped rather than leaving the list empty with no chip to blame — which
    /// is also how a manga list left with anime formats starts over.
    static func remembered(_ kind: Kind) -> ListFilter {
        guard let data = UserDefaults.standard.data(forKey: key(kind)),
            let saved = try? JSONDecoder().decode(ListFilter.self, from: data),
            saved.statuses.isSubset(of: Set(kind.statuses)),
            saved.formats.isSubset(of: Set(kind.formats))
        else { return .defaults(for: kind) }
        return saved
    }

    static func remember(_ filter: ListFilter, kind: Kind) {
        guard let data = try? JSONEncoder().encode(filter) else { return }
        UserDefaults.standard.set(data, forKey: key(kind))
    }

    private static func key(_ kind: Kind) -> String { "aniswift.list.filter.\(kind.rawValue)" }
}

/// A change a list row has just made, kept for a few seconds so the bar can take
/// it back. A removal and a step both answer Undo; only the removal did.
private struct ListUndo {
    let id = UUID()
    let accountID: Int
    /// What the bar reads.
    let message: String
    /// The row as it was, which the Undo sends back.
    let entry: ListEntry
    /// The change that puts the row back the way it was.
    let restore: ListChange
}

struct ListsScreen: View {
    @Environment(Store.self) private var store
    /// The next-episode schedules AniList has published for the airing rows.
    /// Observation tracks the reads, so the singleton is held, not wrapped.
    private let schedules = AiringScheduleCache.shared
    @AppStorage(SettingKey.titleLanguage) private var titleLanguage = TitleLanguage.english.rawValue
    /// Whether a list row still names the next episode of an airing anime.
    @AppStorage(SettingKey.shows("lists.airing")) private var showsAiring = true
    let kind: Kind
    @State private var collapsed: Set<String> = []
    @State private var query = ""
    @State private var filter: ListFilter
    @State private var showingFilter = false
    @State private var paging = false
    @State private var listPageError: String?
    /// The change the list has just made, held for a few seconds so the bar can
    /// take it back: a removal and a step both answer Undo now.
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var undo: ListUndo?
    @State private var saving: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private let rowInset: CGFloat = 10

    init(kind: Kind) {
        self.kind = kind
        // The switches in Settings → Expand Sections on Launch decide which
        // groups a list starts with open, so the screen is built from them
        // instead of always opening the first and the last.
        _collapsed = State(initialValue: LaunchSection.collapsed(for: kind))
        _filter = State(initialValue: ListFilter.remembered(kind))
    }

    private var entries: [ListEntry] {
        let entries = store.lists[kind, default: []]
        let visible = searchTerm.isEmpty ? entries.filter { !store.organization.hidden.contains($0.id) } : entries
        return visible.filter(matchesFilters)
    }
    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isFiltering: Bool { filter.isFiltering(for: kind) }
    /// Whether the list is narrowed at all, by a filter or by a search, so a
    /// group with no match is not drawn and a collapsed one opens itself.
    private var isNarrowed: Bool { isFiltering || !searchTerm.isEmpty }

    /// The airing anime in the list, whose schedules are read in one request so
    /// each row can name the episode that is really next.
    private var airingIDs: [Int] {
        kind == .anime ? entries.filter { $0.title.isAiring }.map(\.title.malID).sorted() : []
    }

    /// Whether an entry survives the sheet's chips. A status chip reads the
    /// entry's own status; the rest read what its title or its row carries.
    private func matchesFilters(_ entry: ListEntry) -> Bool {
        guard filter.statuses.contains(entry.status) else { return false }
        if filter.formats != Set(kind.formats) {
            let format = ListFilter.formatName(entry.title.format ?? "")
            guard filter.formats.contains(where: { ListFilter.formatName($0) == format }) else { return false }
        }
        if let year = filter.yearNumber, entry.title.releaseYear != year { return false }
        for detail in filter.details {
            switch detail {
            case .score:
                if entry.rating <= 0 { return false }
            case .progress:
                if entry.progress <= 0 { return false }
            case .notes:
                if (entry.details?.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return false
                }
            case .rewatched:
                if (entry.details?.repeatCount ?? 0) <= 0 { return false }
            case .customLists:
                let listed = store.organization.lists.contains { list in
                    list.titles.contains { $0.id == entry.id }
                }
                if !listed { return false }
            }
        }
        return true
    }

    private func displayName(_ title: Title) -> String { title.displayName(for: titleLanguage) }

    var body: some View {
        if store.account != nil {
            list.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
                .searchRecents($query)
        } else {
            list
        }
    }

    private var list: some View {
        let filteredEntries = entries
        return List {
            if store.account != nil, store.lists[kind] != nil {
                syncStatus
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if store.checking {
                ListSkeleton(kind: kind)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if store.account == nil {
                // Signed out, the tab is still a page with a subject: one panel
                // that says what will appear here and the two ways in, the way
                // the Profile tab explains itself, instead of a bare sign-in
                // button floating in an otherwise empty list.
                signedOut
                    .listRowInsets(
                        EdgeInsets(top: 12, leading: LedgerLayout.inset, bottom: 12, trailing: LedgerLayout.inset))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if store.lists[kind] == nil, store.pendingListLoads.contains(kind) {
                ListSkeleton(kind: kind)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if store.lists[kind] == nil, let failure = store.listFailures[kind] {
                LedgerProblem(message: failure) { await store.loadLists(force: true) }
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if store.lists[kind]?.isEmpty == true, searchTerm.isEmpty, store.nextList[kind] == nil,
                !store.refreshingLists.contains(kind)
            {
                // An empty state belongs in the page, not in a row: inside a List
                // it centres against the row's insets instead of the screen. The
                // step out of it is the catalog, where a title is added.
                LedgerEmpty(
                    title: "No \(kind.label.lowercased()) yet",
                    symbol: kind == .anime ? "tv" : "books.vertical",
                    message: "Titles you add from Discover or a title page appear here."
                ) {
                    NavigationLink(value: CatalogBrowserRoute()) {
                        Label("Browse catalog", systemImage: "square.grid.2x2")
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                }
                .padding(.vertical, 20)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                // One pass over the list splits it by status. Five filters here
                // walked every entry five times on each redraw, which a refresh
                // does several of.
                let byStatus = Dictionary(grouping: filteredEntries, by: \.status)
                ForEach(kind.statuses, id: \.self) { status in
                    let group = byStatus[status] ?? []
                    let matches = visibleEntries(group)
                    if !isNarrowed || !matches.isEmpty {
                        groupHeader(status, count: isNarrowed ? matches.count : group.count)
                            .listRowInsets(EdgeInsets(top: 4, leading: rowInset, bottom: 4, trailing: rowInset))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        if !collapsed.contains(status) || isNarrowed {
                            ForEach(matches) { item in entryRow(item) }
                        }
                    }
                }
                if isNarrowed && !hasSearchMatch(filteredEntries) && store.nextList[kind] == nil {
                    noMatches
                }
                if let page = store.nextList[kind] {
                    if let listPageError {
                        LedgerProblem(message: listPageError) { await loadListPage(page) }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else if !store.refreshingLists.contains(kind), store.listFailures[kind] == nil {
                        NextPageIndicator(label: "Loading entries", page: page) { await loadListPage(page) }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                // The list says when it has read everything, so its last row is
                // the end of the list rather than the point where the reading
                // stopped. A narrowed or still-loading list makes no claim.
                if store.nextList[kind] == nil, !isNarrowed, !store.listIsSyncing(kind), store.listFailures[kind] == nil {
                    Text("Every entry is in this list.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(kind.label)
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            if store.account != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingFilter = true } label: {
                        // A dot on the icon says a filter is hiding something,
                        // so the sheet is not the only way to find out.
                        Label("Sort and filter", systemImage: "line.3.horizontal.decrease")
                            .overlay(alignment: .topTrailing) {
                                if isFiltering {
                                    Circle().fill(.tint)
                                        .frame(width: 6, height: 6)
                                        .offset(x: 3, y: -2)
                                        .accessibilityHidden(true)
                                }
                            }
                    }
                    .accessibilityValue(isFiltering ? "Filters active" : "All entries")
                    // A hardware keyboard opens the sheet as well: the sort and
                    // the filters used to be reachable by pointer alone.
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await store.loadLists(force: true)
                            listPageError = nil
                        }
                    } label: {
                        if store.refreshingLists.contains(kind) {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityLabel("Refresh")
                    .accessibilityHint("Reads your list from MyAnimeList again")
                    .disabled(store.refreshingLists.contains(kind))
                    // The pull to refresh in one press, so a reader who is not
                    // at the top of the list, and a hardware keyboard, have a
                    // way to ask again.
                    .keyboardShortcut("r", modifiers: .command)
                }
            }
        }
        .sheet(isPresented: $showingFilter) {
            ListFilterSheet(kind: kind, filter: $filter)
        }
        .onChange(of: filter) { _, value in ListFilter.remember(value, kind: kind) }
        .scrollDismissesKeyboard(.interactively)
        .prefetchingPosters(filteredEntries) { $0.title.image }
        // The airing rows name the episode that is really next once AniList's
        // schedule for them is in, so it is read in one request whenever the set
        // of airing titles changes.
        .task(id: airingIDs) { await schedules.learn(airingIDs) }
        .onChange(of: store.account?.id) { _, _ in
            query = ""
            listPageError = nil
        }
        .refreshable {
            Task { await store.loadLists(force: true) }
            listPageError = nil
            // Give the pull gesture a visible acknowledgment while pages sync in the background.
            try? await Task.sleep(for: .milliseconds(500))
        }
        // A removal or a step is a swipe and an Undo, not a question: the row
        // waits in the bar for a few seconds, then the change stands.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let undo, undo.accountID == store.account?.id {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text(undo.message)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    Button("Undo") { undoChange() }
                        .disabled(saving.contains(undo.entry.id))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Undo change to \(displayName(undo.entry.title))")
                }
                .padding(.horizontal, LedgerLayout.inset)
                .padding(.vertical, 4)
                .modifier(LedgerGlassBar())
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .contain)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: undo?.id)
    }

    @ViewBuilder
    private var syncStatus: some View {
        if store.listIsSyncing(kind) {
            // A read that is running says nothing in the list's footer: the rows
            // are already the answer, and a note over them only flickers as the
            // pages land.
            EmptyView()
        } else if let failure = store.listFailures[kind] {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sync interrupted. \(failure)")
                Button("Retry sync") { Task { await store.loadLists(force: true) } }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        } else if store.nextList[kind] != nil {
            Text("More entries available")
        }
    }

    /// What the tab says before MyAnimeList is connected: what will appear
    /// here, the way in, and the catalog for a reader who would rather look
    /// first. The Profile tab has always explained itself; this one offered a
    /// sign-in button and nothing else.
    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your \(kind.label.lowercased()) list appears here once MyAnimeList is connected.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SignInButton()
            NavigationLink(value: CatalogBrowserRoute()) {
                Label("Browse the catalog", systemImage: "square.grid.2x2")
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderless)
            .frame(minHeight: 44)
            .accessibilityHint("Finds a title to add once you are signed in")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .ledgerPanel()
    }

    private func groupHeader(_ status: String, count: Int) -> some View {
        let expanded = !collapsed.contains(status) || isNarrowed
        let partial = store.nextList[kind] != nil && !isNarrowed
        return ListStatusHeader(title: statusLabel(status), count: count, expanded: expanded,
                                partial: partial, isInteractive: !isNarrowed) {
            if expanded { collapsed.insert(status) }
            else { collapsed.remove(status) }
        }
    }

    /// A list a filter or a search has emptied: it says which one emptied it
    /// and offers the way back out of the filter.
    private var noMatches: some View {
        LedgerEmpty(
            title: "No matches in your list",
            symbol: "line.3.horizontal.decrease.circle",
            message: searchTerm.isEmpty
                ? "These filters hide every title in it."
                : "Nothing here matches the search."
        ) {
            if isFiltering {
                Button("Clear Filters") { filter = .defaults(for: kind) }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .accessibilityHint("Shows every title in your list again")
            }
        }
        .padding(.vertical, 20)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Whether a narrowed list has anything to show by its search, without
    /// sorting every entry just to ask whether one is left.
    private func hasSearchMatch(_ group: [ListEntry]) -> Bool {
        group.contains { entry in
            searchTerm.isEmpty || matchesSearch(entry.title)
        }
    }

    /// A search finds a row by any of the names it can be shown under, so a
    /// reader typing a Japanese title finds it with Japanese chosen or not.
    private func matchesSearch(_ title: Title) -> Bool {
        title.name.localizedCaseInsensitiveContains(searchTerm)
            || title.original.localizedCaseInsensitiveContains(searchTerm)
            || (title.japaneseName?.localizedCaseInsensitiveContains(searchTerm) ?? false)
    }

    private func visibleEntries(_ group: [ListEntry]) -> [ListEntry] {
        let matches = searchTerm.isEmpty ? group : group.filter { matchesSearch($0.title) }
        // Each order is written ascending, and the sheet's direction reads it
        // the other way, so one comparator serves both. A name is resolved once
        // per row rather than inside the comparison: on a list of a few thousand
        // entries the comparator asked for it tens of thousands of times per
        // redraw, and that work on the main thread is what made a pull to
        // refresh stall the screen and jump.
        let sorted: [ListEntry]
        switch filter.sort {
        case .title:
            sorted =
                matches
                .map { (entry: $0, key: displayName($0.title)) }
                .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                .map(\.entry)
        case .recent:
            sorted = matches.sorted { $0.updated < $1.updated }
        case .rating:
            sorted = matches.sorted { $0.rating == $1.rating ? $0.updated < $1.updated : $0.rating < $1.rating }
        case .progress:
            sorted = matches.sorted { $0.progress == $1.progress ? $0.updated < $1.updated : $0.progress < $1.progress }
        case .score:
            sorted =
                matches
                .map { (entry: $0, score: $0.title.score ?? 0, key: displayName($0.title)) }
                .sorted { left, right in
                    guard left.score == right.score else { return left.score < right.score }
                    return left.key.localizedStandardCompare(right.key) == .orderedAscending
                }
                .map(\.entry)
        }
        return filter.descending ? Array(sorted.reversed()) : sorted
    }

    /// When a title that is still on the air next airs, under the row's facts:
    /// amber while an episode that already aired is unwatched, green once the
    /// reader is caught up with every one of them, and the same in words for
    /// VoiceOver, which cannot see the colour.
    private func airingLine(_ airing: AiringProgress, progress: Int) -> some View {
        let behind = (airing.aired ?? 0) > progress
        let colour = airing.aired == nil
            ? Color.secondary : (behind ? Palette.airingBehind : Palette.airingCaughtUp)
        let state = airing.aired == nil ? nil : (behind ? "You are behind." : "You are caught up.")
        let label = [airing.line(), state].compactMap { $0 }.joined(separator: " ")
        return HStack(spacing: 5) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.caption)
                .accessibilityHidden(true)
            Text(airing.line()).font(.subheadline)
        }
        .foregroundStyle(colour)
        .padding(.top, 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func entryRow(_ item: ListEntry) -> some View {
        let link = NavigationLink(value: item.title) {
            HStack(alignment: .top, spacing: 8) {
                Art(url: item.title.image, symbol: kind == .anime ? "film" : "book")
                    .accessibilityHidden(true)
                    .frame(width: 80, height: 116)
                    .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName(item.title))
                        .font(.body)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    let total = item.title.total.flatMap { $0 > 0 ? String($0) : nil }
                    if item.status.hasPrefix("plan_to"), let total {
                        Text("\(total) \(kind.unit.lowercased()) total").foregroundStyle(.secondary)
                    } else if !item.status.hasPrefix("plan_to") {
                        Text("\(item.progress) / \(total ?? "?") \(kind.unit.lowercased())").foregroundStyle(.secondary)
                    }
                    if item.rating > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill").font(.caption)
                                .accessibilityHidden(true)
                            Text(item.rating.formatted()).monospacedDigit()
                        }
                        .foregroundStyle(.secondary)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("My rating \(item.rating) out of ten")
                    }
                    if showsAiring,
                        let airing = item.title.nextAiring(
                            schedule: schedules.schedule(for: item.title.malID)
                        )
                    {
                        airingLine(airing, progress: item.progress)
                    }
                }
                .font(.subheadline)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        return Group {
            if #available(iOS 26.0, *) {
                link.navigationLinkIndicatorVisibility(.hidden)
            } else {
                link
            }
        }
        .accessibilityIdentifier("list-entry-\(item.id)")
        .listRowInsets(EdgeInsets(top: 4, leading: rowInset, bottom: 4, trailing: rowInset))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                remove(item)
            } label: {
                Label("Remove", systemImage: "trash")
            }
            .tint(.red)
            .disabled(saving.contains(item.id))
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if (item.title.total ?? 0) <= 0 || item.progress < (item.title.total ?? 0) {
                Button { step(item) } label: {
                    Label(kind == .anime ? "Episode" : "Chapter", systemImage: "plus")
                }
                .tint(Palette.progress)
                .accessibilityLabel("Add one \(kind == .anime ? "episode" : "chapter") to \(displayName(item.title))")
                .disabled(saving.contains(item.id))
            }
        }
    }

    private func loadListPage(_ page: Int) async {
        guard !paging, !store.refreshingLists.contains(kind), store.nextList[kind] == page else { return }
        paging = true
        defer { paging = false }
        do {
            try await store.loadList(kind, page: page)
            listPageError = nil
        } catch {
            guard !Task.isCancelled else { return }
            if (error as? APIError)?.status == 401 { store.handle(error) }
            else { listPageError = "Could not load more entries." }
        }
    }

    private func update(_ item: ListEntry, change: ListChange?, onSuccess: @escaping () -> Void) {
        guard let accountID = store.account?.id, saving.insert(item.id).inserted else { return }
        Task {
            defer { saving.remove(item.id) }
            guard store.account?.id == accountID else { return }
            do {
                try await store.change(item.title, change)
                if store.account?.id == accountID { onSuccess() }
            } catch {
                if store.account?.id == accountID { store.handle(error) }
            }
        }
    }

    private func remove(_ item: ListEntry) {
        guard let accountID = store.account?.id else { return }
        update(item, change: nil) {
            hold(ListUndo(accountID: accountID, message: "Removed \(displayName(item.title))",
                          entry: item, restore: item.restorationChange))
        }
    }

    private func step(_ item: ListEntry) {
        guard let accountID = store.account?.id else { return }
        let restore = ListChange(status: item.status, progress: item.progress, rating: item.rating)
        var increment = restore
        increment.progress += 1
        update(item, change: increment) {
            hold(ListUndo(accountID: accountID,
                          message: "\(displayName(item.title)) · \(increment.progress) \(kind.unit.lowercased())",
                          entry: item, restore: restore))
        }
    }

    /// Keeps one change in the bar for six seconds. A second change to the same
    /// row replaces the first, so the bar always describes what Undo takes back.
    private func hold(_ change: ListUndo) {
        undo = change
        guard !voiceOverEnabled else { return }
        Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, undo?.id == change.id else { return }
            undo = nil
        }
    }

    private func undoChange() {
        guard let undo, undo.accountID == store.account?.id else { return }
        update(undo.entry, change: undo.restore) {
            if self.undo?.id == undo.id { self.undo = nil }
            store.succeeded()
        }
    }
}

/// A filter chip: one tap toggles it, and a chip that is on says so with a
/// checkmark as well as a fill, so the sheet reads in whatever accent the app is
/// set to instead of only in a shade of grey.
private struct FilterChip: View {
    let title: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 5) {
                Text(title)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .font(.subheadline)
            .foregroundStyle(isOn ? .primary : .secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .modifier(FilterChipGlass(isOn: isOn))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

/// A bar that floats above the page's edge: glass on iOS 26, a system material
/// with the app's hairline below it.
private struct LedgerGlassBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .rect(cornerRadius: LedgerLayout.panelRadius))
        } else {
            content
                .background(.regularMaterial, in: .rect(cornerRadius: LedgerLayout.panelRadius))
                .overlay(alignment: .top) { Divider().overlay(Palette.hairline) }
        }
    }
}

/// A chip is a small floating control: real glass on iOS 26, the ledger's own
/// fill and hairline below it. A chosen chip keeps its checkmark in both.
private struct FilterChipGlass: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(isOn ? .regular.interactive() : .regular, in: .capsule)
        } else {
            content
                .background(isOn ? Palette.fill : Color.clear, in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(isOn ? Palette.border : Palette.hairline)
                        .allowsHitTesting(false)
                }
        }
    }
}

/// The lists screen's order and filters in one sheet: the sort a list is read
/// in and which direction, then the status, format, entry and year chips that
/// narrow it. Every choice is written back to the list as it is made, so the
/// sheet needs no Done, and Reset returns to everything kept.
struct ListFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let kind: Kind
    @Binding var filter: ListFilter

    private var isReset: Bool { filter == ListFilter.defaults(for: kind) }
    private var directionLabel: String { filter.descending ? "Descending order" : "Ascending order" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    sortPanel
                    group("Status") {
                        ForEach(kind.statuses, id: \.self) { status in
                            FilterChip(title: statusLabel(status), isOn: filter.statuses.contains(status)) {
                                toggleStatus(status)
                            }
                        }
                    }
                    group("Format") {
                        ForEach(ListFilter.formats(for: kind), id: \.self) { format in
                            FilterChip(title: format, isOn: filter.formats.contains(format)) {
                                toggleFormat(format)
                            }
                        }
                    }
                    group("Entry Details") {
                        ForEach(ListDetailFilter.allCases) { detail in
                            FilterChip(title: detail.rawValue, isOn: filter.details.contains(detail)) {
                                toggleDetail(detail)
                            }
                        }
                    }
                    yearField
                }
                .padding(LedgerLayout.inset)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle("Sort and Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") { filter = .defaults(for: kind) }
                        .disabled(isReset)
                }
            }
            .sensoryFeedback(.selection, trigger: filter.selectionKey)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        // The sheet's cards are the app's own surface on its own canvas, so the
        // sheet sits on the black the lists are drawn on rather than on the
        // lighter sheet colour the editor uses for a system Form.
        .presentationBackground(Palette.background)
    }

    /// The order a list reads in: its sort in a menu, a round control that
    /// turns it around, and the direction spelled out under it.
    private var sortPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("Sort").font(.body)
                Spacer(minLength: 8)
                Button { filter.descending.toggle() } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        // The round control takes the 44 points of every other
                        // touch target; at 38 it was the one short one.
                        .frame(width: 44, height: 44)
                        .ledgerGlassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(directionLabel)
                .accessibilityHint("Turns the order around")
                Menu {
                    Picker("Sort", selection: $filter.sort) {
                        ForEach(ListSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: 4) {
                        Text(filter.sort.rawValue).font(.body)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityLabel("Sort by \(filter.sort.rawValue)")
            }
            HStack {
                Spacer(minLength: 8)
                Text(directionLabel).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .ledgerFlatPanel()
        // A sort that reads newest or highest first starts the other way, so
        // choosing it does not land the reader on the quietest rows.
        .onChange(of: filter.sort) { _, sort in filter.descending = sort.readsDescending }
    }

    private func group<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            FlowLayout { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ledgerFlatPanel()
        }
    }

    private var yearField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Year".uppercased())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Text("Released in").font(.body)
                Spacer(minLength: 12)
                TextField("Any year", text: $filter.year)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .frame(maxWidth: 110)
                    .accessibilityLabel("Released in")
                if !filter.year.isEmpty {
                    Button { filter.year = "" } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear the year")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .ledgerFlatPanel()
        }
        .onChange(of: filter.year) { _, value in
            let digits = String(value.filter(\.isNumber).prefix(4))
            if digits != value { filter.year = digits }
        }
    }

    private func toggleStatus(_ status: String) {
        if filter.statuses.contains(status) { filter.statuses.remove(status) }
        else { filter.statuses.insert(status) }
    }

    private func toggleFormat(_ format: String) {
        if filter.formats.contains(format) { filter.formats.remove(format) }
        else { filter.formats.insert(format) }
    }

    private func toggleDetail(_ detail: ListDetailFilter) {
        if filter.details.contains(detail) { filter.details.remove(detail) }
        else { filter.details.insert(detail) }
    }
}

enum DiscoverShelf: String, CaseIterable, Identifiable {
    case airing = "Currently airing anime"
    case current = "Current season"
    case upcoming = "Upcoming season"
    case animeRank = "Top ranked anime"
    case movies = "Top ranked movies"
    case animePopular = "Popular anime"
    case mangaPublishing = "Popular publishing manga"
    case mangaRank = "Top ranked manga"
    case mangaPopular = "Popular manga"
    case manhwa = "Popular manhwa"

    var id: Self { self }
    var heading: String {
        guard self == .current || self == .upcoming else { return rawValue }
        let calendar = Calendar(identifier: .gregorian)
        let today = Date()
        let date = self == .upcoming ? (calendar.date(byAdding: .month, value: 3, to: today) ?? today) : today
        let names = ["Winter", "Spring", "Summer", "Fall"]
        let name = names[(calendar.component(.month, from: date) - 1) / 3]
        let year = calendar.component(.year, from: date)
        return "\(rawValue) – \(name) \(year)"
    }

    var kind: Kind {
        switch self {
        case .mangaPublishing, .mangaRank, .mangaPopular, .manhwa: .manga
        default: .anime
        }
    }
    var path: String {
        switch self {
        case .current: "seasons/now"
        case .upcoming: "seasons/upcoming"
        default: "top/\(kind.rawValue)"
        }
    }
    var query: [URLQueryItem] {
        switch self {
        case .airing: [URLQueryItem(name: "filter", value: "airing")]
        case .movies: [URLQueryItem(name: "type", value: "movie")]
        case .animePopular, .mangaPopular: [URLQueryItem(name: "filter", value: "bypopularity")]
        case .mangaPublishing: [URLQueryItem(name: "filter", value: "publishing")]
        case .manhwa: [URLQueryItem(name: "type", value: "manhwa"), URLQueryItem(name: "filter", value: "bypopularity")]
        default: []
        }
    }

    @MainActor
    func page(_ page: Int, api: any APIClient, refresh: Bool = false) async throws -> Page<Title> {
        let pageQuery = [URLQueryItem(name: "page", value: String(page))]
        do {
            return catalogPage(try await api.catalog(path, query + pageQuery, refresh: refresh), kind: kind)
        } catch {
            try Task.checkCancellation()
            guard self == .manhwa else { throw error }
            let fallback = [URLQueryItem(name: "type", value: "manhwa"),
                            URLQueryItem(name: "order_by", value: "members"), URLQueryItem(name: "sort", value: "desc")]
            return catalogPage(try await api.catalog("manga", fallback + pageQuery, refresh: refresh), kind: kind)
        }
    }
}

struct PosterShelf<Trailing: View>: View {
    @Environment(Store.self) private var store
    let heading: String
    let titles: [Title]
    var isDiscoverShelf = false
    let trailing: Trailing
    /// The dupes are dropped once per page instead of on every body pass.
    @State private var items: [Title]

    init(heading: String, titles: [Title], isDiscoverShelf: Bool = false,
         @ViewBuilder trailing: () -> Trailing) {
        self.heading = heading
        self.titles = titles
        self.isDiscoverShelf = isDiscoverShelf
        self.trailing = trailing()
        _items = State(initialValue: unique(titles))
    }

    /// The poster follows Dynamic Type the way the names beside it do, and stops
    /// growing at the accessibility sizes so a shelf keeps its shape.
    @ScaledMetric(relativeTo: .subheadline) private var scaledPosterWidth: CGFloat = LedgerLayout.posterWidth
    @ScaledMetric(relativeTo: .subheadline) private var scaledDetailWidth: CGFloat = LedgerLayout.detailPosterWidth

    private var posterWidth: CGFloat {
        if isDiscoverShelf { return min(scaledDetailWidth, LedgerLayout.detailPosterWidth * 1.4) }
        return min(scaledPosterWidth, LedgerLayout.posterWidth * 1.4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isDiscoverShelf ? 6 : 12) {
            HStack {
                if isDiscoverShelf {
                    Text(heading.uppercased()).font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    LedgerSectionTitle(heading)
                }
                Spacer()
                trailing
            }.padding(.horizontal, LedgerLayout.inset)
            LedgerShelf(spacing: isDiscoverShelf ? 8 : LedgerLayout.gap, inset: LedgerLayout.inset) {
                ForEach(items) { title in
                    VStack(alignment: .leading, spacing: 3) {
                        CoverTile(
                            title: title, showsScore: false, reservesCaptionSpace: false,
                            posterWidth: posterWidth)
                        if let entry = store.entries[title.kind]?[title.id] {
                            Text(statusLabel(entry.status)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(width: posterWidth)
                    // One tile reads as one row, name and status together.
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .onChange(of: titles) { _, new in items = unique(new) }
    }
}

struct DiscoverScreen: View {
    @Environment(Store.self) private var store
    @State private var shelves: [DiscoverShelf: [Title]] = [:]
    @State private var search = ""
    @State private var loading = true
    @State private var finishedLoadingShelves = false
    @State private var failedShelves: Set<DiscoverShelf> = []
    @State private var searchKind: Kind = .anime
    /// The shelves Settings → Hide Sections leaves out, read when they change.
    @State private var preferences = SectionsPreferences()
    @Environment(\.dynamicTypeSize) private var typeSize

    private var searchTerm: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            if searchTerm.isEmpty {
                browse
            } else {
                PosterResults(name: "Search results", shelf: nil, query: searchTerm, kind: searchKind)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Discover")
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !searchTerm.isEmpty {
                Picker("Search category", selection: $searchKind) {
                    ForEach(Kind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: searchKind)
                .padding(.horizontal, LedgerLayout.inset)
                .padding(.vertical, 6)
                .background(Palette.background)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
        .searchRecents($search)
        .toolbar {
            // The shelves are read again from here as well as by a pull, so a
            // reader who is not at the top of the page has the same way in.
            if searchTerm.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadShelves(refresh: true) }
                    } label: {
                        if loading {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityLabel("Refresh")
                    .accessibilityHint("Reads the shelves from the catalog again")
                    .disabled(loading)
                    .keyboardShortcut("r", modifiers: .command)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: CatalogBrowserRoute()) {
                    Label("Browse catalog", systemImage: "square.grid.2x2")
                }
            }
        }
        .task { if !finishedLoadingShelves { await loadShelves() } }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            preferences = SectionsPreferences()
        }
    }

    private var browse: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if loading && shelves.isEmpty {
                    DiscoverSkeleton()
                } else {
                    let visible = DiscoverShelf.allCases.filter {
                        preferences.shows("discover.\($0.rawValue)")
                    }
                    ForEach(visible) { shelf in
                        if let titles = shelves[shelf], !titles.isEmpty {
                            PosterShelf(
                                heading: shelf.heading, titles: Array(titles.prefix(14)), isDiscoverShelf: true
                            ) {
                                NavigationLink(value: CatalogResultsRoute(
                                    name: shelf.heading, shelf: shelf, query: "", kind: shelf.kind)) {
                                    LedgerViewAll(section: shelf.rawValue.lowercased())
                                }
                            }
                        }
                    }
                    if visible.isEmpty {
                        LedgerEmpty(
                            title: "Discover hidden", symbol: "eye.slash",
                            message: "Turn shelves back on in Settings → Hide Sections."
                        )
                    } else if loading {
                        DiscoverSkeleton()
                    } else if shelves.values.allSatisfy(\.isEmpty) {
                        LedgerEmpty(
                            title: "Catalog unavailable", symbol: "safari",
                            message: "Discover could not reach the catalog. Check your connection and try again."
                        ) {
                            Button("Retry") { Task { await loadShelves(refresh: true) } }
                        }
                    } else if !failedShelves.isEmpty {
                        let count = failedShelves.count
                        LedgerProblem(
                            message: count == 1 ? "One shelf did not load." : "\(count) shelves did not load."
                        ) {
                            await loadShelves()
                        }
                        .padding(.horizontal, LedgerLayout.inset)
                    }
                }
            }
            .padding(.vertical, 10)
        }
        .refreshable { await loadShelves(refresh: true) }
    }

    private func loadShelves(refresh: Bool = false) async {
        loading = true
        defer { loading = false }
        let pending = DiscoverShelf.allCases.filter {
            preferences.shows("discover.\($0.rawValue)")
                && (refresh || shelves[$0] == nil || failedShelves.contains($0))
        }
        let api = store.api
        let batchSize = 3
        for start in stride(from: 0, to: pending.count, by: batchSize) {
            guard !Task.isCancelled else { return }
            let batch = pending[start..<min(start + batchSize, pending.count)]
            await withTaskGroup(of: (DiscoverShelf, [Title]?).self) { group in
                for shelf in batch {
                    group.addTask {
                        let page = try? await shelf.page(1, api: api, refresh: refresh)
                        return (shelf, page?.items)
                    }
                }
                for await (shelf, titles) in group {
                    guard !Task.isCancelled else { break }
                    if let titles {
                        shelves[shelf] = titles
                        failedShelves.remove(shelf)
                    } else {
                        failedShelves.insert(shelf)
                    }
                }
            }
        }
        if !Task.isCancelled { finishedLoadingShelves = true }
    }
}

enum CatalogFacetSort: String, CaseIterable, Identifiable {
    case catalog = "Default"
    case highestRated = "Highest rated"
    case mostPopular = "Most popular"
    case newest = "Newest first"
    case oldest = "Oldest first"

    var id: Self { self }

    var queryItems: [URLQueryItem] {
        let field: String
        let direction: String
        switch self {
        case .catalog: return []
        case .highestRated: (field, direction) = ("score", "desc")
        case .mostPopular: (field, direction) = ("popularity", "asc")
        case .newest: (field, direction) = ("start_date", "desc")
        case .oldest: (field, direction) = ("start_date", "asc")
        }
        var items = [
            URLQueryItem(name: "order_by", value: field),
            URLQueryItem(name: "sort", value: direction)
        ]
        if self == .oldest { items.append(URLQueryItem(name: "nulls", value: "last")) }
        return items
    }
}

/// A genre or theme a title is classified under, as its chip opens it: the
/// catalog's own genre and theme index, with the chip the title page draws. A
/// studio or producer is not one of these — its chip opens the company's page,
/// which lists the anime the company is credited with as a company page does.
struct CatalogFacet: Hashable, Identifiable {
    enum Category: String {
        case genre, theme, studio, producer
    }

    let name: String
    let malID: Int?
    let category: Category
    let kind: Kind
    var id: String { name.lowercased() }

    @MainActor
    func page(_ page: Int, query: String, sort: CatalogFacetSort, api: any APIClient,
              refresh: Bool = false) async throws -> Page<Title> {
        let id: Int
        if let malID, malID > 0 {
            id = malID
        } else {
            id = try await resolveID(api: api)
        }
        var filters = [
            URLQueryItem(name: "genres", value: String(id)),
            URLQueryItem(name: "page", value: String(page))
        ] + sort.queryItems
        if !query.isEmpty { filters.append(URLQueryItem(name: "q", value: query)) }
        return catalogPage(try await api.catalog(kind.rawValue, filters, refresh: refresh), kind: kind)
    }

    /// A genre the catalog indexes by name alone is found in its own list, the
    /// one the kind names: the id it carries there is the filter it answers to.
    @MainActor
    private func resolveID(api: any APIClient) async throws -> Int {
        let filter = category == .theme ? "themes" : "genres"
        let response = try await api.catalog("genres/\(kind.rawValue)", [
            URLQueryItem(name: "filter", value: filter)
        ], refresh: false)
        let entries: [Fields] = response.read("data") ?? []
        for entry in entries {
            let aliases: [Fields] = entry.read("titles") ?? []
            let names = [entry.string("name")].compactMap { $0 } + aliases.compactMap { $0.string("title", "name") }
            if names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }),
               let id: Int = entry.read("mal_id", "malId", "id"), id > 0 {
                return id
            }
        }
        throw APIError(status: 404, message: "Could not find \(name) in the catalog.")
    }
}

struct CatalogFacetScreen: View {
    let facet: CatalogFacet
    @State private var sort = CatalogFacetSort.catalog

    var body: some View {
        PosterResults(name: facet.name, shelf: nil, query: "", kind: facet.kind, facet: facet, sort: sort)
            .navigationTitle(facet.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort titles", selection: $sort) {
                            ForEach(CatalogFacetSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .sensoryFeedback(.selection, trigger: sort)
                    } label: {
                        Label("Sort titles", systemImage: "arrow.up.arrow.down")
                    }
                    .accessibilityValue(sort.rawValue)
                }
            }
    }
}

/// A company MyAnimeList credits with an anime — a studio, a producer or a
/// licensor — as its page draws it: the logo, the names it is known by, its
/// favorites, when it was established, its history, the links it carries and the
/// anime it is credited with. A studio or producer chip on a title opens it by
/// the name the chip carries; the catalog finds the company's own page.
struct CompanyScreen: View {
    @Environment(Store.self) private var store
    let route: CompanyRoute

    @State private var company: Company?
    @State private var loading = false
    @State private var failed = false
    @State private var generation = UUID()
    @State private var titles: [Title] = []
    @State private var page = 1
    @State private var more = false
    @State private var loadingTitles = false
    @State private var loadedTitles = false
    @State private var titlesMessage: String?
    @State private var titlesGeneration = UUID()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: LedgerLayout.sectionGap) {
                if let company {
                    header(company).padding(.horizontal, LedgerLayout.inset)
                    if let about = company.about, !about.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            LedgerSectionTitle("Information")
                            Text(about)
                                .font(.subheadline)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, LedgerLayout.inset)
                    }
                    if !company.external.isEmpty { links(company.external) }
                    HStack(spacing: 8) {
                        LedgerSectionTitle("Titles")
                        Spacer(minLength: 0)
                        if company.count > 0 {
                            Text("All (\(company.count.formatted()))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 16) {
                        ForEach(titles) { CoverTile(title: $0) }
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                    if let titlesMessage {
                        LedgerProblem(message: titlesMessage) { await loadTitles(reset: true) }
                            .padding(.horizontal, LedgerLayout.inset)
                    } else if more {
                        NextPageIndicator(label: "Loading more titles", page: page) {
                            if !loadingTitles { await loadTitles() }
                        }
                    } else if loadingTitles || !loadedTitles {
                        CoverGridSkeleton(label: "Loading titles")
                    } else if titles.isEmpty {
                        LedgerEmpty(
                            title: "No titles", symbol: "book",
                            message: "No anime credit \(company.name) yet."
                        )
                    }
                } else if failed {
                    LedgerProblem(message: "The company page could not be loaded.") {
                        await load(refresh: true)
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                } else {
                    DetailSkeleton(label: "Loading company").padding(.horizontal, LedgerLayout.inset)
                }
            }
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(company?.name ?? route.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load(refresh: true) }
    }

    private func header(_ company: Company) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Art(url: company.image, symbol: "building.2")
                .frame(width: 104, height: 104)
                .clipShape(.rect(cornerRadius: LedgerLayout.posterRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: LedgerLayout.posterRadius, style: .continuous)
                        .strokeBorder(Palette.hairline)
                        .allowsHitTesting(false)
                }
            VStack(alignment: .leading, spacing: 6) {
                Text(company.name)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                if let japanese = company.japaneseName, japanese != company.name {
                    Text(japanese)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !company.synonyms.isEmpty {
                    Text(company.synonyms.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let facts = Self.facts(company)
                if !facts.isEmpty {
                    Text(facts)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func facts(_ company: Company) -> String {
        var parts: [String] = []
        if company.favorites > 0 { parts.append("\(company.favorites.formatted()) favorites") }
        if let established = company.established {
            parts.append("Established \(established.formatted(.dateTime.month(.abbreviated).year()))")
        }
        if company.count > 0 { parts.append("\(company.count.formatted()) anime") }
        return parts.joined(separator: " · ")
    }

    private func links(_ links: [CompanyLink]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LedgerSectionTitle("Links").padding(.horizontal, LedgerLayout.inset)
            FlowLayout {
                ForEach(links) { link in
                    Link(destination: link.url) {
                        HStack(spacing: 4) {
                            Text(link.name)
                            Image(systemName: "arrow.up.right")
                                .font(.caption2)
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .modifier(LedgerControlGlass(capsule: true))
                    }
                }
            }
            .padding(.horizontal, LedgerLayout.inset)
        }
    }

    private func load(refresh: Bool = false) async {
        guard !loading else { return }
        let current = UUID()
        generation = current
        loading = true
        failed = false
        defer { if generation == current { loading = false } }
        do {
            let id = try await resolveID(refresh: refresh)
            let response = try await store.api.catalog("producers/\(id)/full", [], refresh: refresh)
            guard !Task.isCancelled, generation == current else { return }
            let fields: Fields = response.read("data") ?? response
            guard let loaded = Company(fields) else {
                failed = true
                return
            }
            company = loaded
            await loadTitles(reset: true)
        } catch {
            guard !Task.isCancelled, generation == current else { return }
            failed = true
        }
    }

    /// The company the chip names: the producers list is searched for the name
    /// and matched against every name a company carries, so the page's own id
    /// comes from the catalog rather than from the title's payload.
    private func resolveID(refresh: Bool) async throws -> Int {
        let response = try await store.api.catalog("producers", [
            URLQueryItem(name: "q", value: route.name),
            URLQueryItem(name: "limit", value: "25"),
        ], refresh: refresh)
        let entries: [Fields] = response.read("data") ?? []
        for entry in entries {
            let titles: [Fields] = entry.read("titles") ?? []
            let names = [entry.string("name")].compactMap { $0 }
                + titles.compactMap { $0.string("title", "name") }
            if names.contains(where: { $0.caseInsensitiveCompare(route.name) == .orderedSame }),
                let id: Int = entry.read("mal_id", "malId", "id"), id > 0
            {
                return id
            }
        }
        throw APIError(status: 404, message: "Could not find \(route.name) in the catalog.")
    }

    private func loadTitles(reset: Bool = false) async {
        guard let company, !loadingTitles else { return }
        let current = UUID()
        titlesGeneration = current
        loadingTitles = true
        titlesMessage = nil
        if reset {
            page = 1
            more = false
        }
        let requestedPage = reset ? 1 : page
        defer { if titlesGeneration == current { loadingTitles = false } }
        do {
            let response = try await store.api.catalog(route.kind.rawValue, [
                URLQueryItem(name: "producers", value: String(company.id)),
                URLQueryItem(name: "page", value: String(requestedPage)),
            ], refresh: false)
            guard !Task.isCancelled, titlesGeneration == current else { return }
            let result = catalogPage(response, kind: route.kind)
            titles = unique(reset ? result.items : titles + result.items)
            page = requestedPage + 1
            more = result.more
            loadedTitles = true
        } catch {
            guard !Task.isCancelled, titlesGeneration == current else { return }
            titlesMessage = plainMessage(error, fallback: "Could not load the titles.")
        }
    }
}

/// A manga magazine MyAnimeList lists — "Shounen Jump (Weekly)" — as its page
/// draws it: the magazine's name, how many manga it publishes, and the manga
/// themselves, a page at a time. A serialization chip on a manga opens it; the
/// catalog finds the magazine's own id by the name the chip carries.
struct MagazineScreen: View {
    @Environment(Store.self) private var store
    let route: MagazineRoute

    @State private var magazine: Magazine?
    @State private var loading = false
    @State private var failed = false
    @State private var generation = UUID()
    @State private var titles: [Title] = []
    @State private var page = 1
    @State private var more = false
    @State private var loadingTitles = false
    @State private var loadedTitles = false
    @State private var titlesMessage: String?
    @State private var titlesGeneration = UUID()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: LedgerLayout.sectionGap) {
                if let magazine {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(magazine.name)
                            .font(.title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        if magazine.count > 0 {
                            Text("\(magazine.count.formatted()) manga")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 16) {
                        ForEach(titles) { CoverTile(title: $0) }
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                    if let titlesMessage {
                        LedgerProblem(message: titlesMessage) { await loadTitles(reset: true) }
                            .padding(.horizontal, LedgerLayout.inset)
                    } else if more {
                        NextPageIndicator(label: "Loading more titles", page: page) {
                            if !loadingTitles { await loadTitles() }
                        }
                    } else if loadingTitles || !loadedTitles {
                        CoverGridSkeleton(label: "Loading manga")
                    } else if titles.isEmpty {
                        LedgerEmpty(
                            title: "No manga", symbol: "book",
                            message: "No manga are published in \(magazine.name) yet."
                        )
                    }
                } else if failed {
                    LedgerProblem(message: "The magazine page could not be loaded.") {
                        await load(refresh: true)
                    }
                    .padding(.horizontal, LedgerLayout.inset)
                } else {
                    DetailSkeleton(label: "Loading magazine").padding(.horizontal, LedgerLayout.inset)
                }
            }
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(magazine?.name ?? route.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load(refresh: true) }
    }

    private func load(refresh: Bool = false) async {
        guard !loading else { return }
        let current = UUID()
        generation = current
        loading = true
        failed = false
        defer { if generation == current { loading = false } }
        do {
            let magazine = try await find(refresh: refresh)
            guard !Task.isCancelled, generation == current else { return }
            self.magazine = magazine
            await loadTitles(reset: true)
        } catch {
            guard !Task.isCancelled, generation == current else { return }
            failed = true
        }
    }

    /// The magazine the chip names, found in the catalog's list of magazines by
    /// its name: the list answers the magazine's own id and how many manga it
    /// publishes, and the manga themselves are read under that id.
    private func find(refresh: Bool) async throws -> Magazine {
        let response = try await store.api.catalog("magazines", [
            URLQueryItem(name: "q", value: route.name),
            URLQueryItem(name: "limit", value: "25"),
        ], refresh: refresh)
        let entries: [Fields] = response.read("data") ?? []
        let magazines = entries.compactMap(Magazine.init)
        if let match = magazines.first(where: { $0.name.caseInsensitiveCompare(route.name) == .orderedSame }) {
            return match
        }
        throw APIError(status: 404, message: "Could not find \(route.name) in the catalog.")
    }

    private func loadTitles(reset: Bool = false) async {
        guard let magazine, !loadingTitles else { return }
        let current = UUID()
        titlesGeneration = current
        loadingTitles = true
        titlesMessage = nil
        if reset {
            page = 1
            more = false
        }
        let requestedPage = reset ? 1 : page
        defer { if titlesGeneration == current { loadingTitles = false } }
        do {
            let response = try await store.api.catalog("manga", [
                URLQueryItem(name: "magazines", value: String(magazine.id)),
                URLQueryItem(name: "page", value: String(requestedPage)),
            ], refresh: false)
            guard !Task.isCancelled, titlesGeneration == current else { return }
            let result = catalogPage(response, kind: .manga)
            titles = unique(reset ? result.items : titles + result.items)
            page = requestedPage + 1
            more = result.more
            loadedTitles = true
        } catch {
            guard !Task.isCancelled, titlesGeneration == current else { return }
            titlesMessage = plainMessage(error, fallback: "Could not load the titles.")
        }
    }
}

/// Every manga magazine the catalog lists, the one with the most manga first:
/// each row names the magazine and how many it publishes, and opens the
/// magazine's page with the manga it holds.
struct MagazinesScreen: View {
    @Environment(Store.self) private var store
    @State private var magazines: [Magazine] = []
    @State private var page = 1
    @State private var more = false
    @State private var loading = false
    @State private var loaded = false
    @State private var message: String?
    @State private var search = ""
    @State private var generation = UUID()

    private var searchTerm: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(magazines) { magazine in
                    NavigationLink(value: MagazineRoute(name: magazine.name)) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(magazine.name)
                                .font(.body)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            if magazine.count > 0 {
                                Text("\(magazine.count.formatted())")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, LedgerLayout.inset)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline).padding(.horizontal, LedgerLayout.inset)
                }
                if let message {
                    LedgerProblem(message: message) { await load(reset: true) }
                        .padding(LedgerLayout.inset)
                } else if more {
                    NextPageIndicator(label: "Loading more magazines", page: page) {
                        if !loading { await load() }
                    }
                } else if !loaded || loading {
                    TextRowsSkeleton(label: "Loading magazines")
                } else if magazines.isEmpty {
                    LedgerEmpty(
                        title: "No magazines", symbol: "book.closed",
                        message: "No magazine matches this search."
                    ) {
                        if !searchTerm.isEmpty { Button("Clear Search") { search = "" } }
                    }
                    .padding(LedgerLayout.inset)
                }
            }
            .padding(.vertical, 6)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Magazines")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search magazines")
        .scrollDismissesKeyboard(.interactively)
        .task(id: searchTerm) { await load(reset: true) }
    }

    private func load(reset: Bool = false) async {
        guard !loading else { return }
        let current = UUID()
        generation = current
        loading = true
        message = nil
        if reset {
            page = 1
            more = false
            magazines = []
            loaded = false
        }
        let requestedPage = reset ? 1 : page
        defer { if generation == current { loading = false } }
        do {
            if reset, !searchTerm.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            var params = [
                URLQueryItem(name: "page", value: String(requestedPage)),
                URLQueryItem(name: "order_by", value: "count"),
                URLQueryItem(name: "sort", value: "desc"),
                URLQueryItem(name: "limit", value: "50"),
            ]
            if !searchTerm.isEmpty { params.append(URLQueryItem(name: "q", value: searchTerm)) }
            let response = try await store.api.catalog("magazines", params, refresh: false)
            guard !Task.isCancelled, generation == current else { return }
            let result = magazinePage(response)
            magazines = unique(reset ? result.items : magazines + result.items)
            page = requestedPage + 1
            more = result.more
            loaded = true
        } catch {
            guard !Task.isCancelled, generation == current else { return }
            message = plainMessage(error, fallback: "Could not load the magazines.")
        }
    }
}

/// Every company the catalog credits with an anime — a studio, a producer or a
/// licensor — the most favorited first: each row draws its logo, its name, its
/// favorites and how many anime credit it, and opens the company's page.
struct CompaniesScreen: View {
    @Environment(Store.self) private var store
    @State private var companies: [Company] = []
    @State private var page = 1
    @State private var more = false
    @State private var loading = false
    @State private var loaded = false
    @State private var message: String?
    @State private var search = ""
    @State private var generation = UUID()

    private var searchTerm: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(companies) { company in
                    NavigationLink(value: CompanyRoute(name: company.name, kind: .anime)) {
                        HStack(alignment: .top, spacing: 12) {
                            Art(url: company.image, symbol: "building.2")
                                .frame(width: 46, height: 46)
                                .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(company.name)
                                    .font(.body)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                let facts = Self.facts(company)
                                if !facts.isEmpty {
                                    Text(facts)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.top, 2)
                            Spacer(minLength: 8)
                        }
                        .padding(.horizontal, LedgerLayout.inset)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline).padding(.horizontal, LedgerLayout.inset)
                }
                if let message {
                    LedgerProblem(message: message) { await load(reset: true) }
                        .padding(LedgerLayout.inset)
                } else if more {
                    NextPageIndicator(label: "Loading more companies", page: page) {
                        if !loading { await load() }
                    }
                } else if !loaded || loading {
                    TextRowsSkeleton(label: "Loading companies")
                } else if companies.isEmpty {
                    LedgerEmpty(
                        title: "No companies", symbol: "building.2",
                        message: "No company matches this search."
                    ) {
                        if !searchTerm.isEmpty { Button("Clear Search") { search = "" } }
                    }
                    .padding(LedgerLayout.inset)
                }
            }
            .padding(.vertical, 6)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Companies")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search companies")
        .scrollDismissesKeyboard(.interactively)
        .task(id: searchTerm) { await load(reset: true) }
    }

    private static func facts(_ company: Company) -> String {
        var parts: [String] = []
        if company.favorites > 0 { parts.append("\(company.favorites.formatted()) favorites") }
        if company.count > 0 { parts.append("\(company.count.formatted()) anime") }
        return parts.joined(separator: " · ")
    }

    private func load(reset: Bool = false) async {
        guard !loading else { return }
        let current = UUID()
        generation = current
        loading = true
        message = nil
        if reset {
            page = 1
            more = false
            companies = []
            loaded = false
        }
        let requestedPage = reset ? 1 : page
        defer { if generation == current { loading = false } }
        do {
            if reset, !searchTerm.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            var params = [
                URLQueryItem(name: "page", value: String(requestedPage)),
                URLQueryItem(name: "order_by", value: "favorites"),
                URLQueryItem(name: "sort", value: "desc"),
                URLQueryItem(name: "limit", value: "50"),
            ]
            if !searchTerm.isEmpty { params.append(URLQueryItem(name: "q", value: searchTerm)) }
            let response = try await store.api.catalog("producers", params, refresh: false)
            guard !Task.isCancelled, generation == current else { return }
            let result = companyPage(response)
            companies = unique(reset ? result.items : companies + result.items)
            page = requestedPage + 1
            more = result.more
            loaded = true
        } catch {
            guard !Task.isCancelled, generation == current else { return }
            message = plainMessage(error, fallback: "Could not load the companies.")
        }
    }
}

/// The magazines one page of the catalog carries, and whether a page after it
/// is offered.
private func magazinePage(_ result: Fields) -> Page<Magazine> {
    let rows: [Fields] = result.read("data") ?? []
    let pagination: Fields? = result.read("pagination")
    return Page(items: rows.compactMap(Magazine.init),
                more: pagination?.read("has_next_page") ?? false)
}

/// The companies one page of the catalog carries, and whether a page after it
/// is offered.
private func companyPage(_ result: Fields) -> Page<Company> {
    let rows: [Fields] = result.read("data") ?? []
    let pagination: Fields? = result.read("pagination")
    return Page(items: rows.compactMap(Company.init),
                more: pagination?.read("has_next_page") ?? false)
}

/// The Feed's bottom sentinel. A `task` on this row would fire as soon as the
/// screen opened, so the first page would load the whole feed before the reader
/// scrolled; the sentinel waits for its row to appear, then asks for the next page.
private struct FeedLoadMore: View {
    let load: () async -> Void
    @Environment(Store.self) private var store
    @State private var requested: Int?

    var body: some View {
        // The row sits below the current page's rows, so `onAppear` is the
        // moment the reader scrolls to it. One request per page counter, even
        // if a layout pass shows the row more than once.
        FeedSkeleton(rows: 1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .opacity(store.hasMoreFriendActivity ? 1 : 0)
            .onAppear {
                let page = store.friendFeedPage
                guard store.hasMoreFriendActivity, requested != page else { return }
                requested = page
                Task { await load() }
            }
            .accessibilityLabel("Loading more friend activity")
    }
}

struct NextPageIndicator: View {
    let label: String
    let page: Int
    let load: () async -> Void
    /// A page request that answers without advancing its counter would otherwise
    /// leave this row spinning for as long as the screen is open.
    @State private var finished = false

    var body: some View {
        Group {
            if finished {
                EmptyView()
            } else {
                SkeletonLoadRow(label: label)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .task(id: page) {
            finished = false
            await load()
            finished = true
        }
    }
}

private struct SearchResultCard: View {
    let title: Title
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var posterWidth: CGFloat = 96

    /// The card is as tall as its poster, so the text beside it stops there
    /// instead of stretching the row past the artwork.
    private var posterHeight: CGFloat { posterWidth / LedgerLayout.posterRatio }

    private var summary: String {
        var values = [title.format ?? title.kind.label]
        if let total = title.total {
            let unit = title.kind == .anime ? "episode" : "chapter"
            values.append("\(total) \(total == 1 ? unit : unit + "s")")
        }
        if let score = title.score, score > 0 {
            values.append(score.ledgerDecimal(2...2))
        }
        return values.joined(separator: " · ")
    }

    var body: some View {
        PreferredTitle(title: title) { item, name in
            NavigationLink(value: item) {
                let stacked = typeSize.isAccessibilitySize
                let layout = stacked
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    poster(item)
                    details(item, name: name)
                        .frame(height: stacked ? nil : posterHeight, alignment: .top)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ledgerFlatPanel()
                .contentShape(.rect(cornerRadius: LedgerLayout.panelRadius))
            }
            .buttonStyle(.plain)
        }
    }

    private func poster(_ item: Title) -> some View {
        PosterArt(url: item.image, symbol: item.kind == .anime ? "film" : "book", width: posterWidth)
            .clipShape(.rect(cornerRadius: LedgerLayout.posterRadius))
    }

    /// The name, its facts and its genres around a summary that takes the room
    /// left between them: a long one is cut at the poster's edge rather than
    /// growing the card.
    private func details(_ item: Title, name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.headline).lineLimit(2)
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            if let synopsis = item.synopsis {
                Text(synopsis)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .clipped()
            }
            if let genres = item.genres, !genres.isEmpty {
                FlowLayout {
                    ForEach(Array(genres.prefix(3)), id: \.self) { genre in
                        Text(genre).font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Palette.fill, in: .capsule)
                            .overlay { Capsule().strokeBorder(Palette.border) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PosterResults: View {
    @Environment(Store.self) private var store
    let name: String
    let shelf: DiscoverShelf?
    let query: String
    let kind: Kind
    var facet: CatalogFacet? = nil
    var sort = CatalogFacetSort.catalog
    @State private var titles: [Title] = []
    @State private var page = 1
    @State private var more = false
    @State private var loading = true
    @State private var failed = false
    @State private var retryRefresh = false
    @State private var generation = UUID()
    @State private var activeRequest: String?
    @State private var visibleResult: String?
    /// The request a diagnostic line would name, kept outside the page: an empty
    /// state says what the reader can do next, and About names the failed request.
    @State private var lastRequest: String?
    /// What a failed request said, word for word: a page that cannot load has to
    /// say why rather than guess at it.
    @State private var failureMessage: String?

    private var requestKey: String { answerKey }
    /// What this screen asks for, named by the page it asks rather than by the
    /// kind alone: two genres share a kind, a sort and an empty search, so their
    /// answers are kept apart.
    private var answerKey: String {
        let source = facet.map { "facet:\($0.category):\($0.malID ?? 0):\($0.name)" }
            ?? shelf.map { "shelf:\($0.rawValue)" } ?? "catalog"
        return "\(kind.rawValue)-\(source)-\(sort.rawValue)-\(query)"
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                if query.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 16) {
                        ForEach(titles) { CoverTile(title: $0) }
                    }
                } else {
                    ForEach(titles) { SearchResultCard(title: $0) }
                }
                if failed {
                    LedgerProblem(message: failureMessage ?? "Could not load \(name.lowercased()).") {
                        await load(refresh: retryRefresh)
                    }
                } else if more {
                    NextPageIndicator(label: "Loading more titles", page: page) {
                        if !loading { await load() }
                    }
                } else if loading {
                    PosterRowsSkeleton(rows: 3, label: "Loading \(name)")
                } else if titles.isEmpty {
                    LedgerEmpty(
                        title: "No titles found", symbol: "magnifyingglass",
                        message: query.isEmpty
                            ? "Nothing here yet. Pull down to refresh."
                            : "Try another search or section."
                    ) {
                        if let search = Self.searchURL(query, kind: kind) {
                            Link("Search MyAnimeList", destination: search)
                        }
                    }
                }
            }
            .scrollTargetLayout(isEnabled: !query.isEmpty)
            .padding(.horizontal, LedgerLayout.inset)
            .padding(.vertical, 18)
            .frame(maxWidth: 900).frame(maxWidth: .infinity)
        }
        .scrollPosition(id: $visibleResult)
        .background(Palette.background.ignoresSafeArea())
        .refreshable {
            // The rows stay while the pull runs: a refresh that cannot reach the
            // provider used to empty the page and then report the failure, which
            // read as the page having broken rather than the pull.
            generation = UUID()
            visibleResult = nil
            await load(refresh: true)
        }
        .task(id: requestKey) {
            if activeRequest != requestKey {
                generation = UUID()
                activeRequest = requestKey
                titles = []
                visibleResult = nil
                page = 1
                more = false
                failed = false
            }
            // A page the store already holds is drawn before the request goes
            // out, so a screen rebuilt while its request was in flight keeps the
            // rows that arrived for it.
            if titles.isEmpty, let answered = store.catalogAnswer("\(answerKey)-1") {
                titles = answered.items
            }
            if page == 1 && !failed { await load() }
        }
    }

    private func load(refresh: Bool = false) async {
        let current = UUID()
        generation = current
        let requestedPage = refresh ? 1 : page
        let cacheKey = "\(answerKey)-\(requestedPage)"
        loading = true
        failed = false
        defer { if current == generation { loading = false } }

        func request(_ force: Bool) async throws -> Page<Title> {
            if let shelf {
                lastRequest = "shelf \(shelf.rawValue) · page \(requestedPage)"
                return try await shelf.page(requestedPage, api: store.api, refresh: force)
            }
            if let facet {
                lastRequest = "genres · \(facet.name) · page \(requestedPage) · \(sort.rawValue)"
                return try await facet.page(requestedPage, query: query, sort: sort, api: store.api, refresh: force)
            }
            let filters = [
                URLQueryItem(name: "page", value: String(requestedPage)),
                URLQueryItem(name: "q", value: query)
            ]
            lastRequest = "\(kind.rawValue)?page=\(requestedPage)&q=\(query)"
            return catalogPage(try await store.api.catalog(kind.rawValue, filters, refresh: force), kind: kind)
        }

        func apply(_ result: Page<Title>) {
            titles = unique(requestedPage == 1 ? result.items : titles + result.items)
            page = requestedPage + 1
            more = result.more
            if let asked = lastRequest, store.account != nil {
                store.lastCatalogRequest = asked + " · \(result.items.count) rows"
            }
        }

        do {
            if requestedPage == 1, !query.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
            var result = try await request(refresh)
            guard !Task.isCancelled, current == generation else { return }
            if refresh, result.items.isEmpty {
                result = try await request(false)
                guard !Task.isCancelled, current == generation else { return }
            }
            store.remember(result, key: cacheKey)
            apply(result)
        } catch {
            guard !Task.isCancelled, current == generation else { return }
            if !refresh, let cached = store.catalogAnswer(cacheKey) {
                apply(cached)
            } else {
                retryRefresh = refresh
                failureMessage = plainMessage(error, fallback: "Could not load \(name.lowercased()).")
                failed = true
            }
        }
    }

    /// A MyAnimeList search for the query, so an empty result still leads
    /// somewhere useful instead of a dead end.
    private static func searchURL(_ query: String, kind: Kind) -> URL? {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return nil }
        var components = URLComponents(string: "https://myanimelist.net/\(kind.rawValue).php")
        components?.queryItems = [URLQueryItem(name: "q", value: term)]
        return components?.url
    }
}

private enum BrowseMode: String, CaseIterable, Identifiable {
    case popular = "Top rated", season = "Seasonal", airing = "Airing", upcoming = "Upcoming"
    var id: Self { self }
}

struct CatalogBrowserRoute: Hashable {}

struct CatalogResultsRoute: Hashable {
    let name: String
    let shelf: DiscoverShelf
    let query: String
    let kind: Kind
}

struct CatalogBrowser: View {
    @Environment(Store.self) private var store
    @State private var kind: Kind = .anime
    @State private var mode: BrowseMode = .popular
    @State private var search = ""
    @State private var season = ["winter", "spring", "summer", "fall"][(Calendar.current.component(.month, from: Date()) - 1) / 3]
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var titles: [Title] = []
    @State private var loading = true
    @State private var message: String?
    @State private var page = 1
    @State private var next = false
    @State private var activeQuery = UUID()
    @State private var retryRefresh = false
    @State private var reload = 0
    @State private var loadedRequest: String?

    private var requestKey: String { "\(kind)-\(mode)-\(search)-\(year)-\(season)-\(reload)" }
    private var searchTerm: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Picker("Media type", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: kind)
                if searchTerm.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 12)], spacing: 14) {
                        ForEach(titles) { CoverTile(title: $0) }
                    }
                } else {
                    ForEach(titles) { SearchResultCard(title: $0) }
                }
                if let message {
                    LedgerProblem(message: message) {
                        if retryRefresh { await load(reset: true, refresh: true) }
                        else if page == 1 { reload += 1 }
                        else { await load(reset: false) }
                    }
                } else if next {
                    NextPageIndicator(label: "Loading more titles", page: page) {
                        if !loading { await load(reset: false) }
                    }
                } else if loading {
                    PosterRowsSkeleton(rows: 3, label: "Loading titles")
                } else if titles.isEmpty {
                    LedgerEmpty(
                        title: "No matching titles", symbol: "magnifyingglass",
                        message: "Adjust the filters or search for another title."
                    ) {
                        // The step out of an empty result: the query first,
                        // then the filters back to the top rated shelf.
                        if !search.isEmpty {
                            Button("Clear Search") { search = "" }
                        } else if kind == .anime && mode != .popular {
                            Button("Show Top Rated") { mode = .popular }
                        }
                    }
                }
            }
            .padding(.horizontal, LedgerLayout.inset)
            .padding(.vertical, 18)
        }
        .navigationTitle("Browse catalog")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search anime or manga")
        .searchRecents($search)
        // Mode, season and year live in one toolbar menu: three rows of pickers
        // above the grid used a third of the first screen for controls.
        .toolbar {
            if searchTerm.isEmpty && kind == .anime {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Catalog", selection: $mode) {
                            ForEach(BrowseMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        if mode == .season {
                            Picker("Season", selection: $season) {
                                ForEach(["winter", "spring", "summer", "fall"], id: \.self) { season in
                                    Text(season.capitalized).tag(season)
                                }
                            }
                            Picker("Year", selection: $year) {
                                ForEach(
                                    (1917...(Calendar.current.component(.year, from: Date()) + 2)).reversed(),
                                    id: \.self
                                ) { year in
                                    Text(String(year)).tag(year)
                                }
                            }
                        }
                    } label: {
                        Label("Catalog filters", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityValue(mode.rawValue)
                }
            }
            // Magazines and companies are catalogued the way genres are: a
            // magazine lists the manga it publishes and a company the anime it
            // is credited with, so each opens its own page from here.
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NavigationLink(value: CompaniesRoute()) {
                        Label("Companies", systemImage: "building.2")
                    }
                    NavigationLink(value: MagazinesRoute()) {
                        Label("Magazines", systemImage: "book.closed")
                    }
                } label: {
                    Label("Browse companies and magazines", systemImage: "building.2")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: mode)
        .sensoryFeedback(.selection, trigger: season)
        .sensoryFeedback(.selection, trigger: year)
        .background(Palette.background.ignoresSafeArea())
        .refreshable { await load(reset: true, refresh: true) }
        .task(id: requestKey) {
            guard loadedRequest != requestKey else { return }
            await load(reset: true)
        }
    }

    private func load(reset: Bool, refresh: Bool = false) async {
        let request = UUID()
        let key = requestKey
        activeQuery = request
        loading = true
        message = nil
        if reset && !refresh {
            loadedRequest = nil
            page = 1
            titles = []
            next = false
        }
        let requestedPage = reset ? 1 : page
        let selected = kind
        let query = searchTerm
        var params = [URLQueryItem(name: "page", value: String(requestedPage))]
        let path: String
        if !query.isEmpty {
            path = selected.rawValue
            params.append(URLQueryItem(name: "q", value: query))
        } else if selected == .anime && mode == .season {
            path = "seasons/\(year)/\(season)"
        } else {
            path = "top/\(selected.rawValue)"
            if selected == .anime && mode == .airing { params.append(URLQueryItem(name: "filter", value: "airing")) }
            if selected == .anime && mode == .upcoming { params.append(URLQueryItem(name: "filter", value: "upcoming")) }
        }
        defer { if activeQuery == request { loading = false } }
        do {
            if !query.isEmpty { try await Task.sleep(for: .milliseconds(350)) }
            let response: Fields
            do { response = try await store.api.catalog(path, params, refresh: refresh) }
            catch {
                try Task.checkCancellation()
                guard query.isEmpty, selected == .anime, mode == .upcoming else { throw error }
                response = try await store.api.catalog("seasons/upcoming", [params[0]], refresh: refresh)
            }
            guard !Task.isCancelled, activeQuery == request else { return }
            let result = catalogPage(response, kind: selected)
            titles = unique(reset ? result.items : titles + result.items)
            loadedRequest = key
            next = result.more
            page = requestedPage + 1
        } catch {
            if !Task.isCancelled && activeQuery == request {
                retryRefresh = refresh
                message = plainMessage(error, fallback: "Could not load the catalog.")
            }
        }
    }
}

struct FriendsScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    /// Which of the Feed's two lists is drawn: the reader's friends, or
    /// MyAnimeList's news, which the official app opens its home feed on.
    @State private var section = FeedSection.friends
    /// The Feed's lists Settings → Hide Sections leaves out, read when they
    /// change, so a hidden list is left out of the picker and its pages.
    @State private var preferences = SectionsPreferences()

    private var visibleSections: [FeedSection] {
        FeedSection.allCases.filter { preferences.shows("feed.\($0.rawValue)") }
    }

    /// The list the Feed draws: the chosen one while it still shows, else the
    /// first one that does.
    private var shownSection: FeedSection {
        let sections = visibleSections
        return sections.contains(section) ? section : (sections.first ?? .friends)
    }

    var body: some View {
        // A ScrollView, not a List: List resolves a row that contains links as a
        // single tap target, so tapping the poster could open the friend profile
        // instead of the title. Plain links own their hit areas here.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let sections = visibleSections
                if sections.count > 1 {
                    Picker("Feed", selection: $section) {
                        ForEach(sections) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal, LedgerLayout.inset)
                    .padding(.vertical, 10)
                }
                if sections.isEmpty {
                    LedgerEmpty(
                        title: "Feed hidden", symbol: "eye.slash",
                        message: "Turn Friends or News back on in Settings → Hide Sections."
                    )
                    .padding(rowInsets)
                } else {
                    switch shownSection {
                    case .friends:
                        friendsContent
                    case .news:
                        newsContent
                            // The discussions are read and drawn in the News
                            // tab alone, so they are asked for when that tab is
                            // shown and never while the friends feed loads.
                            .task(id: store.account?.id) { await store.loadNewsTopics() }
                    }
                }
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Feed")
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await refresh() } } label: {
                    if isRefreshing {
                        ProgressView()
                    } else {
                        Label(shownSection == .friends ? "Refresh friends feed" : "Refresh news",
                              systemImage: "arrow.clockwise")
                    }
                }
                .accessibilityLabel(shownSection == .friends ? "Refresh friends feed" : "Refresh news")
                .disabled(isRefreshing)
                // The same press and the same shortcut as the list and
                // Discover, so the three tabs answer a keyboard alike.
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        .task(id: store.account?.id) { await store.openFeed() }
        .task { await store.loadNews() }
        .prefetchingPosters(store.activity) { $0.title.image }
        .refreshable { await refresh() }
    }

    /// Friends draws nothing to a signed-out reader: its panel names the way in.
    @ViewBuilder
    private var friendsContent: some View {
        if store.checking {
            FeedSkeleton().padding(rowInsets)
        } else if store.account == nil {
            // Signed out, the Feed explains itself in the same panel as
            // the lists and the Profile, with the way in: it was the one
            // tab that said it in bare text.
            VStack(alignment: .leading, spacing: 14) {
                Text("See what your MyAnimeList friends are watching and reading.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SignInButton()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .ledgerPanel()
            .padding(rowInsets)
        } else {
            if store.feedStatus.isShowingSavedData, !store.activity.isEmpty {
                SavedDataNote(savedAt: store.feedStatus.savedAt, message: store.feedStatus.failure,
                              isBusy: store.loadingFriends) {
                    await store.loadFriends(reset: true)
                }
                .padding(rowInsets)
            } else if let message = store.friendMessage {
                LedgerProblem(message: message) { await store.loadFriends(reset: true) }
                    .padding(rowInsets)
            }
            ForEach(store.activity) { item in
                PreferredTitle(title: store.named(item.title), showsLoadingTitle: false) { title, name in
                    feedRow(item, title: title, name: name)
                }
                .padding(rowInsets)
                Divider().overlay(Palette.hairline)
                    .padding(.horizontal, LedgerLayout.inset)
            }
            // A sentinel below the rows, not a task that fires as soon as
            // the view opens: each page is read when this row is scrolled
            // into view, and appended rows push it down for the next one.
            FeedLoadMore { await store.loadFriends() }
                .padding(rowInsets)
            if store.activity.isEmpty,
                store.loadingFriends
                    || (store.friendFeedPage == 0 && store.friendMessage == nil)
            {
                FeedSkeleton().padding(rowInsets)
            } else if store.activity.isEmpty, store.friendMessage == nil {
                // The page says which nothing it is showing: a feed with no
                // friends to read is not a feed whose friends have been
                // quiet, and telling the two apart is what says which read
                // to look at.
                LedgerEmpty(
                    title: store.friends.isEmpty ? "No friends yet" : "No friend activity yet",
                    symbol: "person.2",
                    message: store.friends.isEmpty
                        ? "The people you follow on MyAnimeList appear here."
                        : "Recent updates from your MyAnimeList friends appear here."
                ) {
                    Button("Refresh") { Task { await store.loadFriends(reset: true) } }
                }
                .padding(rowInsets)
            }
        }
    }

    /// MyAnimeList's news, which the official app's home feed draws: the page
    /// is public, so the tab is the same signed in or out. Each article names
    /// its category, its title, its time, who posted it and its comments.
    /// Signed in, the chapter and episode discussions of the reader's own
    /// anime and manga are drawn in the same list, newest first, the way the
    /// official app mixes them; the feed keeps the ones posted in the last
    /// week.
    @ViewBuilder
    private var newsContent: some View {
        let entries = newsEntries
        if entries.isEmpty, store.loadingNews || (store.newsPages == 0 && store.newsMessage == nil) {
            NewsSkeleton().padding(rowInsets)
        } else if entries.isEmpty, let message = store.newsMessage {
            LedgerProblem(message: message) { await store.loadNews(reset: true, refresh: true) }
                .padding(rowInsets)
        } else if entries.isEmpty {
            LedgerEmpty(
                title: "No news yet",
                symbol: "newspaper",
                message: "MyAnimeList's news appears here."
            ) {
                Button("Refresh") { Task { await store.loadNews(reset: true, refresh: true) } }
            }
            .padding(rowInsets)
        } else {
            if let message = store.newsMessage {
                LedgerProblem(message: message) {
                    await store.loadNews(reset: true, refresh: true)
                }
                .padding(rowInsets)
            }
            ForEach(entries) { entry in
                switch entry {
                case .article(let item):
                    newsRow(item).padding(rowInsets)
                case .topic(let topic):
                    topicRow(topic).padding(rowInsets)
                }
                Divider().overlay(Palette.hairline)
                    .padding(.horizontal, LedgerLayout.inset)
            }
            if store.newsMore {
                NewsLoadMore { await store.loadNews() }.padding(rowInsets)
            }
        }
    }

    /// The articles and the discussions in one list, newest first: an article
    /// is placed by the time its line names, and a discussion by when it was
    /// posted, so the two interleave the way the official app draws them.
    /// The discussions are the reader's own anime and manga's — the topics
    /// the official app draws for the titles on the reader's lists — so a
    /// thread about a work the reader does not keep is left out.
    private var newsEntries: [NewsFeedEntry] {
        let now = Date()
        var entries = store.news.map { NewsFeedEntry.article($0) }
        entries += store.newsTopics
            .filter { store.newsTopicIsMine($0) }
            .map { NewsFeedEntry.topic($0) }
        return entries.sorted { $0.date(relativeTo: now) > $1.date(relativeTo: now) }
    }

    private var isRefreshing: Bool {
        shownSection == .friends ? store.loadingFriends : store.loadingNews
    }

    private func refresh() async {
        switch shownSection {
        case .friends:
            guard store.account != nil else { return }
            await store.loadFriends(reset: true)
        case .news:
            await store.loadNews(reset: true, refresh: true)
            await store.loadNewsTopics()
        }
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: 9, leading: LedgerLayout.inset, bottom: 9, trailing: LedgerLayout.inset)
    }

    private func feedRow(_ item: FriendUpdate, title: Title, name: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            NavigationLink(value: item.friend) {
                Art(url: item.friend.avatar, symbol: "person.fill")
                    .frame(width: 46, height: 46)
                    .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(item.friend.name)’s profile")

            VStack(alignment: .leading, spacing: 5) {
                NavigationLink(value: item.friend) {
                    Text(item.friend.name).font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens their profile")

                NavigationLink(value: title) {
                    Text("\(item.activityPhrase) \(Text(name).bold())")
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !item.activityDetails.isEmpty {
                    Text(item.activityDetails).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            NavigationLink(value: title) {
                Art(url: title.image).frame(width: 48, height: 68)
                    .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(name)")
        }
    }

    /// A news row as the official app draws its home feed: the first category
    /// in the accent, the title, the time, who posted it and the comments, and
    /// the other categories as chips under them. Tapping it opens the article
    /// in the app, with the page itself one press away in its bar.
    private func newsRow(_ item: NewsItem) -> some View {
        NavigationLink(value: NewsArticleRoute(item: item)) {
            HStack(alignment: .top, spacing: 12) {
                Art(url: item.image, symbol: "newspaper")
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                VStack(alignment: .leading, spacing: 4) {
                    if let tag = item.tags.first {
                        Text(tag.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    let caption = newsMeta(item)
                    if !caption.isEmpty {
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if item.tags.count > 1 {
                        FlowLayout {
                            ForEach(item.tags.dropFirst(), id: \.self) { tag in
                                Text(tag)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .overlay { Capsule().strokeBorder(Palette.hairline) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LedgerTileButtonStyle())
        .accessibilityElement(children: .combine)
    }

    private func newsMeta(_ item: NewsItem) -> String {
        var parts: [String] = []
        if !item.time.isEmpty { parts.append(item.time) }
        if let author = item.author, !author.isEmpty { parts.append("by \(author)") }
        if !item.comments.isEmpty { parts.append(item.comments) }
        return parts.joined(separator: " · ")
    }

    /// A chapter or an episode discussion the official app draws in its news
    /// feed, shown while the reader is signed in: the work's poster, its name,
    /// the topic under "New topic", when it was posted, who posted it and how
    /// many posts it has, with the work's score when the catalog knows it.
    /// Tapping it opens the topic in the app's web view, so the page opens
    /// inside Aniswift.
    private func topicRow(_ topic: NewsTopic) -> some View {
        Button {
            openURL(topic.url)
        } label: {
            let title = store.newsTopicTitle(topic)
            HStack(alignment: .top, spacing: 12) {
                Art(url: title?.image, symbol: "bubble.left.and.bubble.right")
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: LedgerLayout.rowRadius))
                VStack(alignment: .leading, spacing: 4) {
                    Text(topic.subject)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("New topic: \(topic.title)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if let score = title?.score, score > 0 {
                            scoreChip(score)
                        }
                        let caption = topicMeta(topic)
                        if !caption.isEmpty {
                            Text(caption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LedgerTileButtonStyle())
        .task { await store.loadNewsTopicTitle(topic) }
        .accessibilityElement(children: .combine)
    }

    /// The work's score as the list rows draw it: a star and the mean, so a
    /// discussion carries the same figure its own title page does.
    private func scoreChip(_ score: Double) -> some View {
        let value = score.ledgerDecimal(0...1)
        return HStack(spacing: 3) {
            Image(systemName: "star.fill").font(.caption2).accessibilityHidden(true)
            Text(value).monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .overlay { Capsule().strokeBorder(Palette.hairline) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score \(value) out of ten")
    }

    private func topicMeta(_ topic: NewsTopic) -> String {
        var parts: [String] = []
        let when = NewsTime.text(for: topic.createdAt)
        if !when.isEmpty { parts.append(when) }
        if let author = topic.author, !author.isEmpty { parts.append("by \(author)") }
        parts.append(topic.posts == 1 ? "1 Post" : "\(topic.posts) Posts")
        return parts.joined(separator: " · ")
    }
}

/// One row of the News tab: an article MyAnimeList published, or a chapter
/// or an episode discussion its recent topics list carries. Each names the
/// moment it was posted, so the two are drawn in one list, newest first.
private enum NewsFeedEntry: Identifiable {
    case article(NewsItem)
    case topic(NewsTopic)

    var id: String {
        switch self {
        case .article(let item): "article-\(item.id)"
        case .topic(let topic): "topic-\(topic.id)"
        }
    }

    /// The moment the row was posted: an article's line is read back into
    /// its moment, and a discussion carries the moment MyAnimeList gave it.
    func date(relativeTo now: Date) -> Date {
        switch self {
        case .article(let item): NewsTime.date(from: item.time, relativeTo: now) ?? .distantPast
        case .topic(let topic): topic.createdAt
        }
    }
}

/// The two lists the Feed tab holds: the reader's friends' activity, and
/// MyAnimeList's news, which the official app opens its home feed on.
enum FeedSection: String, CaseIterable, Identifiable {
    case friends
    case news

    var id: String { rawValue }

    var label: String {
        switch self {
        case .friends: "Friends"
        case .news: "News"
        }
    }
}

/// A news article before its body answers: the tag, a two-line title and the
/// meta over the rule, then a paragraph and the frame one of its pictures
/// fills — the header and the body the article itself draws.
private struct ArticleSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                SkeletonBlock(height: 11, width: 60)
                SkeletonBlock(height: 26, width: 280)
                SkeletonBlock(height: 26, width: 200)
                SkeletonBlock(height: 12, width: 150)
            }
            Divider().overlay(Palette.hairline)
            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(height: 15)
                SkeletonBlock(height: 15)
                SkeletonBlock(height: 15, width: 240)
            }
            SkeletonBlock(height: 196, radius: LedgerLayout.panelRadius)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading article")
    }
}

/// News rows before the first page of MyAnimeList's news answers.
private struct NewsSkeleton: View {
    var rows = 4

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                if index > 0 { Divider().overlay(Palette.hairline) }
                HStack(alignment: .top, spacing: 12) {
                    SkeletonBlock(height: 64, width: 64, radius: 7)
                    VStack(alignment: .leading, spacing: 7) {
                        SkeletonBlock(height: 10, width: 70)
                        SkeletonBlock(height: 14, width: 220)
                        SkeletonBlock(height: 14, width: 150)
                        SkeletonBlock(height: 11, width: 110)
                    }
                    .padding(.top, 2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, LedgerLayout.inset)
                .padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading news")
    }
}

/// The News tab's bottom sentinel: the next page is asked for when the reader
/// scrolls to its row, one request per page counter.
private struct NewsLoadMore: View {
    let load: () async -> Void
    @Environment(Store.self) private var store
    @State private var requested: Int?

    var body: some View {
        NewsSkeleton(rows: 1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .opacity(store.newsMore ? 1 : 0)
            .onAppear {
                let page = store.newsPages
                guard store.newsMore, requested != page else { return }
                requested = page
                Task { await load() }
            }
            .accessibilityLabel("Loading more news")
    }
}

/// A news article, read in the app: the title, when it was posted and who wrote
/// it, its categories, and the body the page carries — the paragraphs with the
/// links and the italics they write, the pictures it draws and a video it
/// embeds. A MyAnimeList link in the text opens the app's own page, a picture
/// opens full screen, and the video plays in the app's own player. The page
/// itself opens outside the app from the bar, so the reader can still reach
/// the comments the page writes around its body.
struct NewsArticleScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @AppStorage(SettingKey.accent) private var accent = AccentChoice.white.rawValue
    let item: NewsItem
    /// The picture or video the reader opened over the page.
    @State private var cover: ArticleCover?
    /// The MyAnimeList page a link in the text opened, drawn in the app.
    @State private var opened: NewsLinkPage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                Divider().overlay(Palette.hairline)
                bodyContent
                    .environment(
                        \.openURL,
                        OpenURLAction { url in
                            // A link to a page the app draws opens its own
                            // page in a sheet of the app's stack; every other
                            // link opens where links open.
                            guard let link = MALLink(url) else {
                                openURL(url)
                                return .handled
                            }
                            opened = NewsLinkPage(link: link)
                            return .handled
                        })
            }
            .padding(.horizontal, LedgerLayout.inset)
            .padding(.vertical, 14)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(item.tags.first ?? "News")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Link(destination: item.url) {
                    Image(systemName: "safari")
                }
                .accessibilityLabel("Open the article on MyAnimeList")
            }
        }
        .sheet(item: $opened) { page in
            NavigationStack {
                NewsLinkScreen(link: page.link)
                    .ledgerDestinations(store: store)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close") { opened = nil }
                        }
                    }
            }
            .environment(store)
        }
        .fullScreenCover(item: $cover) { cover in
            switch cover {
            case .photo(let url):
                PosterScreen(url: url, symbol: "photo", label: "Picture")
            case .video(let id, let page):
                TrailerScreen(videoID: id, pageURL: page, pageLabel: "video")
            }
        }
        .task { await store.loadNewsBody(item) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tag = item.tags.first {
                Text(tag.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            Text(item.title)
                .font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)
            Text(meta)
                .font(.caption)
                .foregroundStyle(.secondary)
            if item.tags.count > 1 {
                FlowLayout {
                    ForEach(item.tags.dropFirst(), id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .overlay { Capsule().strokeBorder(Palette.hairline) }
                    }
                }
            }
        }
    }

    private var meta: String {
        var parts: [String] = []
        if !item.time.isEmpty { parts.append(item.time) }
        if let author = item.author, !author.isEmpty { parts.append("by \(author)") }
        if !item.comments.isEmpty { parts.append(item.comments) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var bodyContent: some View {
        if let blocks = store.newsBodies[item.id] {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let html):
                    Text(attributed(html))
                        .font(.body)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                case .image(let url):
                    Button { cover = .photo(url) } label: {
                        NewsPicture(url: url)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Picture")
                    .accessibilityHint("Shows the picture full screen")
                case .video(let url):
                    videoCard(url)
                }
            }
        } else if let message = store.newsBodyMessages[item.id] {
            LedgerProblem(message: message) { await store.loadNewsBody(item) }
        } else {
            ArticleSkeleton()
        }
    }

    /// A video the article embeds: YouTube's player in the app's own player,
    /// which carries the app's referrer — the embed page in a browser answers
    /// "Error 153" without one. A video the app cannot play opens where every
    /// other link opens.
    @ViewBuilder
    private func videoCard(_ url: URL) -> some View {
        if let id = NewsVideo.identifier(in: url) {
            Button { cover = .video(id: id, page: NewsVideo.watchPage(for: url)) } label: {
                videoCardLabel(showsWayOut: false)
            }
            .buttonStyle(LedgerTileButtonStyle())
            .accessibilityLabel("Play the video")
            .accessibilityHint("Plays the video in Aniswift")
        } else {
            Link(destination: url) {
                videoCardLabel(showsWayOut: true)
            }
            .buttonStyle(LedgerTileButtonStyle())
        }
    }

    private func videoCardLabel(showsWayOut: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "play.rectangle.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            Text("Watch the video")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            if showsWayOut {
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .ledgerPanel()
        .contentShape(Rectangle())
    }

    /// The paragraph's markup read as text, with its links drawn the way the
    /// app draws every other link: the chosen accent under a rule, so a link
    /// is seen for one even when the accent is white on the black canvas.
    private func attributed(_ html: String) -> AttributedString {
        var text = NewsMarkup.attributed(html)
        let mark = (AccentChoice(rawValue: accent) ?? .white).color
        let links = text.runs.compactMap { $0.link == nil ? nil : $0.range }
        for range in links {
            text[range].foregroundColor = mark
            text[range].underlineStyle = .single
        }
        return text
    }
}

/// A picture a news article draws: the whole picture at the article's width,
/// its own proportions kept rather than cropped into a fixed 16:9 frame, so a
/// tall chart and a wide banner both show everything the page put there. While
/// it loads, or when it cannot be loaded, a 16:9 frame on the card's surface
/// holds its place so the page keeps its shape.
private struct NewsPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let url: URL

    var body: some View {
        KFImage.url(url)
            .placeholder { placeholder }
            .onFailureView { placeholder }
            .cancelOnDisappear(true)
            .fade(duration: reduceMotion ? 0 : 0.18)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: LedgerLayout.panelRadius))
            .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Rectangle()
            .fill(Palette.surface)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Image(systemName: "photo").font(.title2).foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
    }
}

/// What the article opens over its page: a picture at full screen, or a video
/// in the app's own player. Its id tells the two apart, so each tap shows the
/// cover it asked for once.
private enum ArticleCover: Identifiable {
    case photo(URL)
    case video(id: String, page: URL?)

    var id: String {
        switch self {
        case .photo(let url): "photo-\(url.absoluteString)"
        case .video(let id, _): "video-\(id)"
        }
    }
}

/// The MyAnimeList page a link in the text opened, with an id of its own so
/// the sheet is shown once per tap.
private struct NewsLinkPage: Identifiable {
    let id = UUID()
    let link: MALLink
}

/// A MyAnimeList page a news article links to, opened in the app's own sheet:
/// a title the catalog answers for, a character, a voice actor or mangaka, or a
/// reader's profile. The sheet carries a stack of its own with the tabs'
/// destinations, so a page pushed from it opens the page a row would.
private struct NewsLinkScreen: View {
    @Environment(Store.self) private var store
    let link: MALLink

    @State private var title: Title?
    @State private var message: String?

    var body: some View {
        Group {
            switch link {
            case .title(let kind, let id):
                if let title {
                    TitleScreen(title: title)
                } else if let message {
                    LedgerProblem(message: message) { await load() }
                        .padding(LedgerLayout.inset)
                } else {
                    DetailSkeleton(label: "Loading title")
                        .padding(LedgerLayout.inset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(Palette.background.ignoresSafeArea())
                }
            case .character(let id, let name):
                CharacterScreen(character: CharacterReference(id: id, name: name))
            case .person(let id, let name):
                PersonScreen(person: PersonReference(id: id, name: name))
            case .profile(let name):
                FriendProfileScreen(friend: Friend(name: name, avatar: nil))
            }
        }
        .task { await load() }
    }

    /// A title link reads the title the catalog answers for, which is what
    /// its page needs; every other link names its page by id alone, and the
    /// page reads its own profile.
    private func load() async {
        guard case .title(let kind, let id) = link, title == nil else { return }
        message = nil
        do {
            let body = try await store.api.catalog("\(kind.rawValue)/\(id)", [], refresh: false)
            let fields: Fields = body.read("data") ?? body
            guard let loaded = Title(fields, kind: kind) else {
                message = "The title could not be opened."
                return
            }
            title = loaded
        } catch {
            message = plainMessage(error, fallback: "The title could not be opened.")
        }
    }
}

/// A MyAnimeList page the app does not draw itself — a forum topic, a stack,
/// a review — opened in a web view inside the app. MyAnimeList answers the
/// app's plain requests with its acceptance page, so the page is drawn by the
/// browser engine the site is written for: the web view brings a browser's
/// network stack, its cookies and its JavaScript, and the bar names the page
/// the reader is on.
struct WebPageScreen: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var page = WebPageState()

    var body: some View {
        NavigationStack {
            WebPageView(page: $page, url: url)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    if page.loading {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .padding(.horizontal, LedgerLayout.inset)
                    }
                }
                .navigationTitle(page.title ?? "MyAnimeList")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Close") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            UIApplication.shared.open(page.url ?? url)
                        } label: {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel("Open the page in Safari")
                    }
                }
        }
    }
}

/// Opens the page in a web view inside the app, over whatever the reader is
/// looking at. The page is presented on the view the app is showing, the way
/// the Safari sheet is, so a link inside a sheet opens over that sheet
/// rather than being dropped behind it.
@MainActor
enum WebPage {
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
        let page = UIHostingController(rootView: WebPageScreen(url: url))
        page.modalPresentationStyle = .pageSheet
        top.present(page, animated: true)
        return true
    }
}

/// What the web page knows of itself as it loads: the page's title, the
/// address a link inside it moved to, and whether it is still loading.
struct WebPageState {
    var title: String?
    var url: URL?
    var loading = true
}

/// The page in a web view: a link the page opens in a new window is loaded
/// in the same view, and the back swipe walks the pages the reader followed
/// inside it, so the sheet holds the whole trail they took.
private struct WebPageView: UIViewRepresentable {
    @Binding var page: WebPageState
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(page: $page) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = UIColor(Palette.background)
        web.scrollView.backgroundColor = UIColor(Palette.background)
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let page: Binding<WebPageState>

        init(page: Binding<WebPageState>) {
            self.page = page
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            page.wrappedValue.loading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            page.wrappedValue.loading = false
            page.wrappedValue.title = webView.title
            page.wrappedValue.url = webView.url
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            page.wrappedValue.loading = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            page.wrappedValue.loading = false
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let link = navigationAction.request.url {
                webView.load(URLRequest(url: link))
            }
            return nil
        }
    }
}

/// First-load placeholders so a list paints its shape instead of a spinner.
private struct ListSkeleton: View {
    let kind: Kind

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                SkeletonBlock(height: 15, width: 90)
                Spacer(minLength: 8)
                SkeletonBlock(height: 14, width: 28)
                SkeletonBlock(height: 12, width: 10, radius: 3)
            }
            .padding(.horizontal, LedgerLayout.inset)
            .frame(minHeight: 44)
            ForEach(0..<7, id: \.self) { index in
                if index > 0 { Divider().padding(.leading, 96) }
                HStack(alignment: .top, spacing: 8) {
                    SkeletonBlock(height: 116, width: 80, radius: LedgerLayout.rowRadius)
                    VStack(alignment: .leading, spacing: 5) {
                        SkeletonBlock(height: 17, width: 200)
                        SkeletonBlock(height: 14, width: 100)
                        SkeletonBlock(height: 13, width: 56)
                    }
                    .padding(.top, 4)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading \(kind.label.lowercased())")
    }
}

/// The Discover page before its first shelf batch answers: a heading for each
/// shelf and the posters a shelf shows across the width — three whole and the
/// next one peeking in at the edge, clipped as the shelf itself clips it.
private struct DiscoverSkeleton: View {
    private var posterWidth: CGFloat { LedgerLayout.detailPosterWidth }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        SkeletonBlock(height: 14, width: 150)
                        Spacer(minLength: 0)
                        SkeletonBlock(height: 14, width: 70)
                    }
                    .frame(height: 44)
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 6) {
                                SkeletonBlock(
                                    height: posterWidth / LedgerLayout.posterRatio, width: posterWidth,
                                    radius: LedgerLayout.posterRadius)
                                SkeletonBlock(height: 12, width: posterWidth - 18)
                                SkeletonBlock(height: 12, width: posterWidth - 52)
                            }
                            .frame(width: posterWidth)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                }
            }
        }
        .padding(.horizontal, LedgerLayout.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading Discover")
    }
}

/// Feed rows before the first batch of friend activity answers.
private struct FeedSkeleton: View {
    var rows = 4

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                if index > 0 { Divider().overlay(Palette.hairline) }
                HStack(alignment: .top, spacing: 10) {
                    SkeletonBlock(height: 46, width: 46, radius: LedgerLayout.rowRadius)
                    VStack(alignment: .leading, spacing: 5) {
                        SkeletonBlock(height: 16, width: 110)
                        SkeletonBlock(height: 14, width: 190)
                        SkeletonBlock(height: 12, width: 90)
                    }
                    .padding(.top, 3)
                    Spacer(minLength: 0)
                    SkeletonBlock(height: 68, width: 48, radius: LedgerLayout.rowRadius)
                }
                .padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading friend activity")
    }
}

/// Search cards before a search answers, each the panel `SearchResultCard`
/// draws: a 96-point poster beside its name, facts, summary and chips.
private struct PosterRowsSkeleton: View {
    var rows = 3
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(alignment: .top, spacing: 12) {
                    SkeletonBlock(
                        height: 96 / LedgerLayout.posterRatio, width: 96, radius: LedgerLayout.posterRadius)
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(height: 17, width: 180)
                        SkeletonBlock(height: 12, width: 130)
                        SkeletonBlock(height: 14, width: 220)
                        SkeletonBlock(height: 14, width: 200)
                        HStack(spacing: 6) {
                            SkeletonBlock(height: 22, width: 56, radius: 11)
                            SkeletonBlock(height: 22, width: 48, radius: 11)
                            SkeletonBlock(height: 22, width: 60, radius: 11)
                        }
                    }
                    .padding(.top, 2)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .ledgerFlatPanel()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Plain rows before a catalogue answers, each the one line and its count the
/// magazines and companies rows draw.
private struct TextRowsSkeleton: View {
    var rows = 6
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                if index > 0 {
                    Divider().overlay(Palette.hairline).padding(.horizontal, LedgerLayout.inset)
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    SkeletonBlock(height: 17, width: 170)
                    Spacer(minLength: 8)
                    SkeletonBlock(height: 14, width: 34)
                }
                .padding(.horizontal, LedgerLayout.inset)
                .padding(.vertical, 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// The grid of cover tiles before a studio's or a magazine's titles answer:
/// the adaptive columns `LazyVGrid` lays out, each cell a poster with the two
/// caption lines a cover tile draws under it.
private struct CoverGridSkeleton: View {
    let label: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 16) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(height: 108 / LedgerLayout.posterRatio, radius: LedgerLayout.posterRadius)
                    SkeletonBlock(height: 14, width: 90)
                    SkeletonBlock(height: 14, width: 60)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// A studio's or a magazine's page before its payload lands: the 104-point
/// header block and the grid of titles below it.
private struct DetailSkeleton: View {
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                SkeletonBlock(height: 104, width: 104, radius: LedgerLayout.posterRadius)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(height: 24, width: 180)
                    SkeletonBlock(height: 15, width: 120)
                    SkeletonBlock(height: 12, width: 90)
                    SkeletonBlock(height: 13, width: 150)
                }
                .padding(.top, 2)
                Spacer(minLength: 0)
            }
            CoverGridSkeleton(label: label)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
