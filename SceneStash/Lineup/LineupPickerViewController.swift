import UIKit

/// What to add to a line-up: shows you're watching and films ready to go, or anything from search.
/// Tick as many as you like; a show asks which episodes. Add hands the lot back in the order picked.
final class LineupPickerViewController: UIViewController, UICollectionViewDelegate, UISearchResultsUpdating {
    nonisolated private enum Section: Hashable { case shows, films, results }

    private let onAdd: ([Piece]) -> Void
    private var picked: [Piece] = [] { didSet { updateAdd() } }
    private var shows: [Title] = []
    private var films: [Tracked] = []
    private var results: [Title]?
    private var searchTask: Task<Void, Never>?
    private let search = UISearchController()
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: {
        var c = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        c.backgroundColor = .clear
        c.headerMode = .supplementary
        return UICollectionViewCompositionalLayout.list(using: c)
    }())
    private var dataSource: UICollectionViewDiffableDataSource<Section, Title>!

    init(onAdd: @escaping ([Piece]) -> Void) {
        self.onAdd = onAdd
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Add to Line-up"
        installBackdrop()
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Add", primaryAction: UIAction { [weak self] _ in self?.finish() })
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search films and shows"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        list.backgroundColor = .clear
        list.delegate = self
        list.keyboardDismissMode = .onDrag
        view.addSubview(list)
        list.pin(to: view)

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Title> { [unowned self] cell, _, t in
            var c = UIListContentConfiguration.subtitleCell()
            c.text = t.name
            c.image = UIImage(systemName: t.mediaType == .tv ? "tv" : "film")
            c.imageProperties.tintColor = Theme.accent
            c.secondaryTextProperties.color = Theme.secondary
            let mine = picked.filter { $0.id == t.id && $0.isEpisode == (t.mediaType == .tv) }
            if t.mediaType == .tv {
                c.secondaryText = mine.isEmpty ? "Choose episodes" : mine.count == 1 ? mine[0].code : "\(mine.count) episodes"
                cell.accessories = mine.isEmpty ? [.disclosureIndicator()] : [.checkmark(), .disclosureIndicator()]
            } else {
                let tracked = films.first { Int($0.tmdbID) == t.id }
                c.secondaryText = tracked.map { $0.status == .watching ? "Watching" : "Watchlist" }.map { "\($0) · Film" } ?? "Film"
                cell.accessories = mine.isEmpty ? [] : [.checkmark()]
            }
            cell.contentConfiguration = c
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [unowned self] h, _, ip in
            var c = UIListContentConfiguration.prominentInsetGroupedHeader()
            switch dataSource.sectionIdentifier(for: ip.section) {
            case .shows: c.text = "Shows You're Watching"
            case .films: c.text = "Films"
            case .results, nil: c.text = "Results"
            }
            h.contentConfiguration = c
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: list) { cv, ip, t in cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: t) }
        dataSource.supplementaryViewProvider = { cv, _, ip in cv.dequeueConfiguredReusableSupplementary(using: header, for: ip) }

        shows = Store.shared.all(.watching).filter { $0.mediaType == .tv }.map(\.title)
        films = (Store.shared.all(.watching) + Store.shared.all(.watchlist)).filter {
            $0.mediaType == .movie && ($0.releaseDate.map { DateText.isPast($0) } ?? true)
        }
        updateAdd()
        applySnapshot()
    }

    private func applySnapshot() {
        var snap = NSDiffableDataSourceSnapshot<Section, Title>()
        if let results {
            if !results.isEmpty { snap.appendSections([.results]); snap.appendItems(Self.unique(results)) }
        } else {
            if !shows.isEmpty { snap.appendSections([.shows]); snap.appendItems(Self.unique(shows)) }
            let filmTitles = Self.unique(films.map(\.title)).filter { !shows.contains($0) }
            if !filmTitles.isEmpty { snap.appendSections([.films]); snap.appendItems(filmTitles) }
        }
        snap.reconfigureItems(snap.itemIdentifiers)
        dataSource.apply(snap, animatingDifferences: false)
        var empty = UIContentUnavailableConfiguration.search()
        if results == nil {
            empty = .empty()
            empty.text = "Search for anything"
            empty.secondaryText = "Films and shows you're watching or have on your watchlist show up here too."
        }
        contentUnavailableConfiguration = snap.numberOfItems == 0 ? empty : nil
    }

    /// Diffable data sources can't hold the same title twice.
    private static func unique(_ titles: [Title]) -> [Title] {
        var seen = Set<Title>()
        return titles.filter { seen.insert($0).inserted }
    }

    private func updateAdd() {
        navigationItem.rightBarButtonItem?.title = picked.isEmpty ? "Add" : "Add \(picked.count)"
        navigationItem.rightBarButtonItem?.isEnabled = !picked.isEmpty
    }

    private func refreshRow(_ t: Title) {
        var snap = dataSource.snapshot()
        guard snap.indexOfItem(t) != nil else { return }
        snap.reconfigureItems([t])
        dataSource.apply(snap, animatingDifferences: false)
    }

    private func finish() {
        Haptics.success()
        let pieces = picked
        dismiss(animated: true) { [onAdd] in onAdd(pieces) }
    }

    func updateSearchResults(for searchController: UISearchController) {
        searchTask?.cancel()
        let text = searchController.searchBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !text.isEmpty else {
            results = nil
            applySnapshot()
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let found = (try? await TMDB.shared.search(text)) ?? []
            guard !Task.isCancelled else { return }
            results = found.filter { !$0.unreleased }
            applySnapshot()
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let t = dataSource.itemIdentifier(for: indexPath) else { return }
        Haptics.tap()
        if t.mediaType == .tv {
            let picker = EpisodePickerViewController(show: t, chosen: picked.filter { $0.isEpisode && $0.id == t.id }) { [weak self] episodes in
                guard let self else { return }
                picked = picked.filter { !($0.isEpisode && $0.id == t.id) } + episodes
                refreshRow(t)
            }
            navigationController?.pushViewController(picker, animated: true)
            return
        }
        // A film toggles; its running time comes from what's saved, or TMDB.
        if let i = picked.firstIndex(where: { !$0.isEpisode && $0.id == t.id }) {
            picked.remove(at: i)
            refreshRow(t)
            return
        }
        Task {
            let saved = Int(Store.shared.tracked(t.id, .movie)?.runtime ?? 0)
            let minutes = saved > 0 ? saved : await TMDB.shared.runtime(t.id) ?? 120
            picked.append(.film(t, minutes: minutes))
            refreshRow(t)
        }
    }
}

/// Pick episodes of a show: a season at a time, tick the ones you want. Opens on the next one you haven't seen.
final class EpisodePickerViewController: UIViewController, UICollectionViewDelegate {
    private let show: Title
    private let onAdd: ([Piece]) -> Void
    private var detail: TitleDetail?
    private var season = 1
    private var episodes: [Episode] = []
    /// Ticked, in watching order.
    private var chosen: [Piece]
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: {
        var c = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        c.backgroundColor = .clear
        return UICollectionViewCompositionalLayout.list(using: c)
    }())
    private var dataSource: UICollectionViewDiffableDataSource<Int, Int>!
    private let seasonButton = UIButton(configuration: .gray())

    init(show: Title, season: Int? = nil, chosen: [Piece] = [], onAdd: @escaping ([Piece]) -> Void) {
        self.show = show
        self.onAdd = onAdd
        self.chosen = chosen
        if let season { self.season = season }
        super.init(nibName: nil, bundle: nil)
        startSeason = season
    }
    required init?(coder: NSCoder) { fatalError() }
    private var startSeason: Int?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = show.name
        installBackdrop()
        navigationItem.largeTitleDisplayMode = .never
        if navigationController?.viewControllers.first == self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Add", primaryAction: UIAction { [weak self] _ in self?.finish() })
        seasonButton.configuration?.cornerStyle = .capsule
        seasonButton.showsMenuAsPrimaryAction = true
        seasonButton.isHidden = true
        let restButton = UIButton(configuration: .gray())
        restButton.configuration?.cornerStyle = .capsule
        restButton.configuration?.title = "Tick the Rest"
        restButton.addAction(UIAction { [weak self] _ in self?.tickRest() }, for: .primaryActionTriggered)
        let bar = UIStackView(arrangedSubviews: [seasonButton, UIView(), restButton])
        bar.isLayoutMarginsRelativeArrangement = true
        bar.directionalLayoutMargins = .init(top: 8, leading: Shelf.margin, bottom: 0, trailing: Shelf.margin)
        list.backgroundColor = .clear
        list.delegate = self
        [bar, list].forEach { view.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.topAnchor.constraint(equalTo: bar.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        let watched = Store.shared.watched(show: show.id)
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { [unowned self] cell, _, i in
            let e = episodes[i]
            var c = UIListContentConfiguration.subtitleCell()
            c.text = "\(e.episodeNumber). \(e.name)"
            var bits = [e.runtime.map(DateText.runtime) ?? "", watched.contains(EpisodeKey(season: e.seasonNumber, episode: e.episodeNumber)) ? "Watched" : ""]
            if !DateText.isPast(e.airDate) { bits.append("Not out yet") }
            c.secondaryText = bits.filter { !$0.isEmpty }.joined(separator: " · ")
            c.secondaryTextProperties.color = Theme.secondary
            cell.contentConfiguration = c
            cell.accessories = isChosen(e) ? [.checkmark()] : []
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: list) { cv, ip, i in cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: i) }
        updateAdd()
        Task { await load() }
    }

    private func load() async {
        guard let detail = try? await TMDB.shared.detail(show.id, .tv) else { return }
        self.detail = detail
        let seasons = Dictionary(uniqueKeysWithValues: detail.mainSeasons.map { ($0.seasonNumber, $0.episodeCount) })
        let aired = detail.lastEpisodeToAir.map { EpisodeKey(season: $0.seasonNumber, episode: $0.episodeNumber) }
        let next = Progress.nextUp(seasons: seasons, watched: Store.shared.watched(show: show.id), aired: aired)
        await open(startSeason ?? next?.season ?? detail.mainSeasons.first?.seasonNumber ?? 1, tick: chosen.isEmpty ? next : nil)
        seasonButton.isHidden = detail.mainSeasons.count < 2
    }

    /// Shows a season, ticking `tick` if it's in it.
    private func open(_ number: Int, tick: EpisodeKey? = nil) async {
        guard let detail, let s = try? await TMDB.shared.season(show: show.id, number: number) else { return }
        season = number
        episodes = s.episodes
        if let tick, let e = episodes.first(where: { $0.seasonNumber == tick.season && $0.episodeNumber == tick.episode }) { chosen.append(.episode(e, of: detail)) }
        seasonButton.configuration?.title = "Season \(number)"
        seasonButton.configuration?.image = UIImage(systemName: "chevron.down")
        seasonButton.configuration?.imagePlacement = .trailing
        seasonButton.configuration?.imagePadding = 6
        seasonButton.menu = UIMenu(children: detail.mainSeasons.map { s in
            UIAction(title: s.name, state: s.seasonNumber == number ? .on : .off) { [weak self] _ in Task { await self?.open(s.seasonNumber) } }
        })
        var snap = NSDiffableDataSourceSnapshot<Int, Int>()
        snap.appendSections([0])
        snap.appendItems(Array(episodes.indices))
        snap.reconfigureItems(snap.itemIdentifiers)
        await dataSource.apply(snap, animatingDifferences: false)
        updateAdd()
    }

    private func isChosen(_ e: Episode) -> Bool { chosen.contains { $0.season == e.seasonNumber && $0.episode == e.episodeNumber } }

    private func updateAdd() {
        navigationItem.rightBarButtonItem?.title = chosen.isEmpty ? "Add" : "Add \(chosen.count)"
        navigationItem.rightBarButtonItem?.isEnabled = !chosen.isEmpty
    }

    /// Everything out and not yet seen in this season, from the first one ticked (or the start).
    private func tickRest() {
        guard let detail else { return }
        Haptics.tap()
        let watched = Store.shared.watched(show: show.id)
        let from = episodes.firstIndex(where: isChosen) ?? 0
        for e in episodes[from...] where !isChosen(e) && DateText.isPast(e.airDate) && !watched.contains(EpisodeKey(season: e.seasonNumber, episode: e.episodeNumber)) {
            chosen.append(.episode(e, of: detail))
        }
        sortChosen()
        var snap = dataSource.snapshot()
        snap.reconfigureItems(snap.itemIdentifiers)
        dataSource.apply(snap, animatingDifferences: false)
        updateAdd()
    }

    private func sortChosen() { chosen.sort { ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0) } }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let detail, let i = dataSource.itemIdentifier(for: indexPath) else { return }
        let e = episodes[i]
        Haptics.tap()
        if isChosen(e) { chosen.removeAll { $0.season == e.seasonNumber && $0.episode == e.episodeNumber } } else { chosen.append(.episode(e, of: detail)) }
        sortChosen()
        var snap = dataSource.snapshot()
        snap.reconfigureItems([i])
        dataSource.apply(snap, animatingDifferences: false)
        updateAdd()
    }

    private func finish() {
        Haptics.success()
        let pieces = chosen
        if navigationController?.viewControllers.first == self {
            dismiss(animated: true) { [onAdd] in onAdd(pieces) }
        } else {
            onAdd(pieces)
            navigationController?.popViewController(animated: true)
        }
    }
}
