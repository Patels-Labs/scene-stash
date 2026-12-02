import UIKit

/// Your saved line-ups.
final class LineupListViewController: UITableViewController {
    private var lineups: [Marathon] = []

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Line-ups"
        tableView.backgroundColor = Theme.bg
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "m")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            self?.navigationController?.pushViewController(LineupViewController(pieces: []), animated: true)
        })
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .NSManagedObjectContextObjectsDidChange, object: Store.shared.context)
        reload()
    }

    @objc private func reload() {
        lineups = Store.shared.marathons()
        let empty = UILabel.make(Theme.text(.body), Theme.secondary, lines: 0)
        empty.text = "No line-ups yet. Tap + to plan one, or hold any film or show and choose Add to Line-up."
        empty.textAlignment = .center
        tableView.backgroundView = lineups.isEmpty ? empty : nil
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { lineups.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "m", for: indexPath)
        let m = lineups[indexPath.row]
        let left = m.remaining
        let next = m.upcomingPlan().first { !$0.slots.isEmpty }?.slots.first?.start
        let when = next.map { "Next " + $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) } ?? "Needs a date"
        let row = LineupRow(art: left.first?.backdrop ?? m.pieces.first?.backdrop, title: m.name ?? "Line-up",
                            first: left.isEmpty ? "All watched" : "\(left.count) to go", second: left.isEmpty ? nil : when)
        cell.contentView.subviews.forEach { $0.removeFromSuperview() }
        cell.contentView.addSubview(row)
        row.pin(to: cell.contentView, inset: 12)
        cell.backgroundColor = Card.fill
        cell.accessoryType = .disclosureIndicator
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = row.accessibilityLabel
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        navigationController?.pushViewController(LineupViewController(marathon: lineups[indexPath.row]), animated: true)
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        Store.shared.context.delete(lineups[indexPath.row])
        Store.shared.save()
    }
}

/// Build a line-up: pick when it starts (and, if you like, when you need to stop by), add films and
/// episodes from anywhere, drag them into order, and set a break after any of them. The finish time
/// is worked out as you go.
final class LineupViewController: UIViewController, UICollectionViewDelegate {
    nonisolated private enum Section: Hashable { case schedule, day(Int), left, add }
    nonisolated private enum Item: Hashable { case start(Int), stop(Int), addDay, usualBreak, runOver, piece(Int), add, empty }

    private var marathon: Marathon?
    private var name: String
    private var pieces: [Piece]
    /// Already watched from a saved line-up: kept when saving, not shown.
    private let done: [Piece]
    private var days: [MarathonDay]
    private var breakMinutes: Int
    private var runOver: Bool
    private var plan: (days: [[PlannedSlot]], left: [Piece]) = ([], [])
    /// Where each piece landed: its index in `pieces` for every planned slot, day by day, then the leftovers.
    private var placed: [[Int]] = []
    private var leftover: [Int] = []

    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private let save = CapsuleButton.primary("Save Line-up")

    /// A new line-up, starting on the next quarter hour with no stop-by.
    init(name: String? = nil, pieces: [Piece]) {
        let start = Self.roundUp(.now)
        self.name = name ?? "\(start.formatted(.dateTime.weekday(.wide))) Line-up"
        self.pieces = pieces
        done = []
        days = [.open(start)]
        breakMinutes = pieces.allSatisfy(\.isEpisode) && !pieces.isEmpty ? 5 : 15
        runOver = true
        super.init(nibName: nil, bundle: nil)
    }

    /// Editing a saved one, with anything you've just chosen to add on the end.
    init(marathon: Marathon, adding: [Piece] = []) {
        self.marathon = marathon
        name = marathon.name ?? "Line-up"
        let remaining = marathon.remaining
        pieces = remaining + adding
        var left = remaining
        done = marathon.pieces.filter { p in
            guard let i = left.firstIndex(of: p) else { return true }
            left.remove(at: i)
            return false
        }
        days = marathon.daysAhead()
        breakMinutes = Int(marathon.breakMinutes)
        runOver = marathon.runOver
        super.init(nibName: nil, bundle: nil)
        if days.isEmpty { days = [.open(Self.roundUp(.now))] }
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func roundUp(_ date: Date) -> Date {
        let quarter: TimeInterval = 15 * 60
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded(.up) * quarter)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        installBackdrop()
        title = name
        navigationItem.largeTitleDisplayMode = .never
        if navigationController?.viewControllers.first == self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.close() })
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: [
            UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename() },
            UIAction(title: "Delete Line-up", image: UIImage(systemName: "trash"), attributes: marathon == nil ? .disabled : .destructive) { [weak self] _ in self?.delete() },
        ]))
        list.backgroundColor = .clear
        list.delegate = self
        list.contentInset.bottom = 90
        view.addSubview(list)
        list.pin(to: view)
        configureDataSource()
        save.configuration?.title = marathon == nil ? "Save Line-up" : "Save Changes"
        save.addAction(UIAction { [weak self] _ in self?.commit() }, for: .primaryActionTriggered)
        view.addSubview(save)
        save.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            save.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Shelf.margin),
            save.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Shelf.margin),
            save.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
        ])
        replan()
    }

    // MARK: Plan

    private func replan() {
        plan = MarathonPlan.plan(pieces, days: days, breakMinutes: breakMinutes, runOver: runOver)
        // The plan keeps order, so pieces land on it front to back.
        var next = 0
        placed = plan.days.map { slots in slots.map { _ in defer { next += 1 }; return next } }
        leftover = Array(next..<pieces.count)
        save.isEnabled = !pieces.isEmpty
        var snap = NSDiffableDataSourceSnapshot<Section, Item>()
        snap.appendSections([.schedule])
        for i in days.indices { snap.appendItems([.start(i), .stop(i)]) }
        if days.contains(where: { !$0.isOpen }) { snap.appendItems([.addDay]) }
        snap.appendItems([.usualBreak])
        if days.contains(where: { !$0.isOpen }) { snap.appendItems([.runOver]) }
        for (d, indices) in placed.enumerated() where !indices.isEmpty || d == 0 {
            snap.appendSections([.day(d)])
            snap.appendItems(indices.isEmpty ? [.empty] : indices.map(Item.piece))
        }
        if !leftover.isEmpty {
            snap.appendSections([.left])
            snap.appendItems(leftover.map(Item.piece))
        }
        snap.appendSections([.add])
        snap.appendItems([.add])
        snap.reconfigureItems(snap.itemIdentifiers)
        dataSource.apply(snap, animatingDifferences: false)
        // Section headers carry the finish times, so they need refreshing too.
        for header in list.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader) {
            guard let header = header as? UICollectionViewListCell, let ip = list.indexPath(for: header) else { continue }
            configureHeader(header, ip)
        }
    }

    private func slot(_ i: Int) -> PlannedSlot? {
        for (d, indices) in placed.enumerated() { if let k = indices.firstIndex(of: i) { return plan.days[d][k] } }
        return nil
    }

    private func isLast(_ i: Int) -> Bool { placed.last(where: { !$0.isEmpty })?.last == i }

    // MARK: Collection

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, env in
            var c = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            c.backgroundColor = .clear
            let section = self?.dataSource?.sectionIdentifier(for: index)
            if case .day = section { c.headerMode = .supplementary } else if section == .left { c.headerMode = .supplementary }
            c.trailingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipe(ip) }
            return NSCollectionLayoutSection.list(using: c, layoutEnvironment: env)
        }
    }

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [unowned self] cell, _, item in configure(cell, item) }
        let control = UICollectionView.CellRegistration<ControlRowCell, Item> { [unowned self] cell, _, item in configureControl(cell, item) }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [unowned self] h, _, ip in
            configureHeader(h, ip)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: list) { cv, ip, item in
            switch item {
            case .start, .stop, .runOver: cv.dequeueConfiguredReusableCell(using: control, for: ip, item: item)
            default: cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { cv, kind, ip in cv.dequeueConfiguredReusableSupplementary(using: header, for: ip) }
        dataSource.reorderingHandlers.canReorderItem = { if case .piece = $0 { true } else { false } }
        dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
            guard let self else { return }
            let order = transaction.finalSnapshot.itemIdentifiers.compactMap { if case .piece(let i) = $0 { i } else { nil } }
            pieces = order.map { self.pieces[$0] }
            Haptics.tap()
            DispatchQueue.main.async { self.replan() }
        }
    }

    private func configure(_ cell: UICollectionViewListCell, _ item: Item) {
        var c = UIListContentConfiguration.valueCell()
        cell.accessories = []
        switch item {
        case .addDay:
            c = .cell()
            c.text = "Add Another Day"
            c.image = UIImage(systemName: "plus.circle.fill")
            c.textProperties.color = Theme.accent
        case .usualBreak:
            c.text = "Usual break"
            c.secondaryText = breakMinutes == 0 ? "None" : "\(breakMinutes) min"
            cell.accessories = [.popUpMenu(breakMenu(current: breakMinutes, usual: nil) { [weak self] m in self?.breakMinutes = m ?? 0; self?.replan() })]
        case .piece(let i):
            let p = pieces[i]
            c = .subtitleCell()
            c.text = p.isEpisode ? "\(p.name) · \(p.code ?? "")" : p.name
            c.image = UIImage(systemName: p.isEpisode ? "tv" : "film")
            c.imageProperties.tintColor = Theme.accent
            c.secondaryTextProperties.color = Theme.secondary
            var bits: [String] = []
            if let s = slot(i) {
                bits.append("\(s.start.formatted(date: .omitted, time: .shortened)) – \(s.end.formatted(date: .omitted, time: .shortened))")
                if s.overruns { bits.append("Runs over") }
            } else {
                bits.append(DateText.runtime(p.minutes))
            }
            if p.isEpisode, let name = p.detail { bits.append(name) }
            if slot(i) != nil, !isLast(i) {
                let gap = p.breakAfter ?? breakMinutes
                bits.append(gap == 0 ? "Straight on" : "Then \(gap) min break")
            }
            c.secondaryText = bits.joined(separator: " · ")
            cell.accessories = [.popUpMenu(breakMenu(current: p.breakAfter, usual: breakMinutes) { [weak self] m in
                self?.pieces[i].breakAfter = m
                self?.replan()
            }, displayed: .always), .reorder(displayed: .always)]
        case .start, .stop, .runOver: break // ControlRowCell
        case .add:
            c = .cell()
            c.text = "Add Films or Episodes"
            c.image = UIImage(systemName: "plus.circle.fill")
            c.textProperties.color = Theme.accent
        case .empty:
            c = .subtitleCell()
            c.text = "Nothing in it yet"
            c.secondaryText = "Add films, a run of episodes, or one from here and there."
            c.secondaryTextProperties.color = Theme.secondary
        }
        cell.contentConfiguration = c
        cell.backgroundConfiguration = .listCell()
        cell.backgroundConfiguration?.backgroundColor = Card.fill
    }

    /// Rows with pickers and switches. They're laid out in the cell itself: as list accessories, date pickers
    /// size themselves wrongly and run off the edge of the card.
    private func configureControl(_ cell: ControlRowCell, _ item: Item) {
        switch item {
        case .start(let d):
            let title = days.count > 1 ? "Day \(d + 1) starts" : "Starts"
            let picker = Self.picker(.dateAndTime, days[d].start, label: title)
            picker.addAction(UIAction { [weak self, weak picker] _ in self?.setStart(d, picker?.date) }, for: .valueChanged)
            cell.set(title, detail: nil, controls: [picker])
        case .stop(let d):
            let toggle = UISwitch()
            toggle.isOn = !days[d].isOpen
            toggle.accessibilityLabel = "Stop by"
            toggle.addAction(UIAction { [weak self, weak toggle] _ in self?.setStopBy(d, on: toggle?.isOn ?? false) }, for: .valueChanged)
            var controls: [UIView] = [toggle]
            if !days[d].isOpen {
                let picker = Self.picker(.time, days[d].end, label: "Stop by")
                picker.addAction(UIAction { [weak self, weak picker] _ in self?.setEnd(d, picker?.date) }, for: .valueChanged)
                controls.insert(picker, at: 0)
            }
            cell.set("Stop by", detail: days[d].isOpen ? "Off: it finishes when it finishes" : nil, controls: controls)
        case .runOver:
            let toggle = UISwitch()
            toggle.isOn = runOver
            toggle.accessibilityLabel = "Let the last one run over"
            toggle.addAction(UIAction { [weak self, weak toggle] _ in self?.runOver = toggle?.isOn ?? true; self?.replan() }, for: .valueChanged)
            cell.set("Let the last one run over", detail: "Finish it, up to an hour late, rather than moving it to the next day.", controls: [toggle])
        default: break
        }
    }

    private func configureHeader(_ header: UICollectionViewListCell, _ ip: IndexPath) {
        var c = UIListContentConfiguration.prominentInsetGroupedHeader()
        switch dataSource.sectionIdentifier(for: ip.section) {
        case .day(let d):
            let day = days[d], slots = plan.days[d]
            let when = days.count > 1 || !Calendar.current.isDateInToday(day.start) ? day.start.formatted(.dateTime.weekday(.wide)) : "Today"
            if let last = slots.last {
                var tail = "Done by \(last.end.formatted(date: .omitted, time: .shortened))"
                if last.overruns { tail += ", \(Int(last.end.timeIntervalSince(day.end) / 60)) min over" }
                c.text = when
                c.secondaryText = tail
            } else {
                c.text = when
            }
            c.secondaryTextProperties.color = Theme.accent
            c.secondaryTextProperties.font = Theme.text(.subheadline, weight: .semibold).monospacedDigits
        case .left:
            c.text = "Doesn't Fit Yet"
            c.secondaryText = "Stop later, add another day, or let the last one run over."
            c.secondaryTextProperties.color = Theme.secondary
        default: c.text = nil
        }
        header.contentConfiguration = c
    }

    /// Break lengths, with the line-up's usual one marked. `usual` is nil for choosing the usual itself.
    private func breakMenu(current: Int?, usual: Int?, pick: @escaping (Int?) -> Void) -> UIMenu {
        var actions: [UIAction] = []
        if let usual {
            actions.append(UIAction(title: "Usual (\(usual == 0 ? "none" : "\(usual) min"))", state: current == nil ? .on : .off) { _ in pick(nil) })
        }
        for m in [0, 5, 10, 15, 20, 30, 45, 60, 90] {
            actions.append(UIAction(title: m == 0 ? "No Break" : "\(m) min", state: current == m ? .on : .off) { _ in pick(m) })
        }
        return UIMenu(title: usual == nil ? "Between each one" : "Break after this", children: actions)
    }

    private static func picker(_ mode: UIDatePicker.Mode, _ date: Date, label: String) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = mode
        picker.preferredDatePickerStyle = .compact
        picker.minuteInterval = 5
        picker.date = date
        picker.accessibilityLabel = label
        return picker
    }

    private func swipe(_ ip: IndexPath) -> UISwipeActionsConfiguration? {
        switch dataSource.itemIdentifier(for: ip) {
        case .piece(let i):
            return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
                self?.pieces.remove(at: i)
                self?.replan()
                done(true)
            }])
        case .start(let d) where days.count > 1:
            return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: "Remove Day") { [weak self] _, _, done in
                self?.days.remove(at: d)
                self?.replan()
                done(true)
            }])
        default: return nil
        }
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .add, .addDay, .piece: true
        default: false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .add: addPieces()
        case .addDay: addDay()
        default: break
        }
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let ip = indexPaths.first, case .piece(let i) = dataSource.itemIdentifier(for: ip) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Move to Top", image: UIImage(systemName: "arrow.up.to.line")) { _ in
                    guard let self else { return }
                    self.pieces.insert(self.pieces.remove(at: i), at: 0)
                    self.replan()
                },
                UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    self?.pieces.remove(at: i)
                    self?.replan()
                },
            ])
        }
    }

    // MARK: Editing

    private func setStart(_ d: Int, _ date: Date?) {
        guard let date, days.indices.contains(d) else { return }
        let day = days[d]
        // Keep the stop-by the same length of evening after the new start.
        days[d] = day.isOpen ? .open(date) : MarathonDay(start: date, end: date + max(day.end.timeIntervalSince(day.start), 3600))
        days.sort { $0.start < $1.start }
        replan()
    }

    /// The stop-by is a time on the start's day; at or before the start means after midnight.
    private func setEnd(_ d: Int, _ end: Date?) {
        guard let end, days.indices.contains(d) else { return }
        let start = days[d].start, cal = Calendar.current
        let parts = cal.dateComponents([.hour, .minute], from: end)
        var stop = cal.date(bySettingHour: parts.hour ?? 23, minute: parts.minute ?? 30, second: 0, of: start) ?? end
        if stop <= start { stop = cal.date(byAdding: .day, value: 1, to: stop) ?? stop }
        days[d] = MarathonDay(start: start, end: stop)
        replan()
    }

    private func setStopBy(_ d: Int, on: Bool) {
        guard days.indices.contains(d) else { return }
        let start = days[d].start
        // Turning it on starts at four hours after the start, rounded.
        days[d] = on ? MarathonDay(start: start, end: Self.roundUp(start + 4 * 3600)) : .open(start)
        if !on { days = Array(days.prefix(d + 1)) }
        Haptics.tap()
        replan()
    }

    private func addDay() {
        let cal = Calendar.current
        guard let last = days.last else { return }
        let start = cal.date(byAdding: .day, value: 1, to: last.start) ?? last.start
        days.append(last.isOpen ? .open(start) : MarathonDay(start: start, end: cal.date(byAdding: .day, value: 1, to: last.end) ?? last.end))
        Haptics.tap()
        replan()
    }

    private func addPieces() {
        Haptics.tap()
        let picker = LineupPickerViewController { [weak self] added in
            self?.pieces += added
            self?.replan()
        }
        let nav = UINavigationController(rootViewController: picker)
        nav.sheetPresentationController?.prefersGrabberVisible = true
        present(nav, animated: true)
    }

    private func rename() {
        let alert = UIAlertController(title: "Rename Line-up", message: nil, preferredStyle: .alert)
        alert.addTextField { [name] in $0.text = name; $0.autocapitalizationType = .words; $0.clearButtonMode = .whileEditing }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self, weak alert] _ in
            guard let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return }
            self?.name = text
            self?.title = text
        })
        present(alert, animated: true)
    }

    private func commit() {
        Haptics.success()
        if let marathon {
            marathon.name = name
            marathon.pieces = done + pieces
            marathon.days = days
            marathon.breakMinutes = Int16(breakMinutes)
            marathon.runOver = runOver
            Store.shared.save()
        } else {
            _ = Store.shared.newMarathon(name: name, pieces: pieces, days: days, breakMinutes: breakMinutes, runOver: runOver)
        }
        close()
    }

    private func delete() {
        guard let marathon else { return }
        Store.shared.context.delete(marathon)
        Store.shared.save()
        close()
    }

    /// Pushed from a list, or presented on its own from Now or a title's menu.
    private func close() {
        if navigationController?.viewControllers.first == self { dismiss(animated: true) } else { navigationController?.popViewController(animated: true) }
    }
}

extension UIViewController {
    /// Adds pieces to a line-up: straight into a new one if there are none coming up, otherwise you choose.
    /// Nothing's saved until you tap Save on the line-up.
    func addToLineup(_ pieces: [Piece]) {
        let upcoming = Store.shared.upcomingLineups()
        guard !upcoming.isEmpty else { return showLineup(LineupViewController(pieces: pieces)) }
        let sheet = UIAlertController(title: "Add to Line-up", message: nil, preferredStyle: .actionSheet)
        for m in upcoming {
            let when = m.daysAhead().first.map { " · " + $0.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()) } ?? ""
            sheet.addAction(UIAlertAction(title: (m.name ?? "Line-up") + when, style: .default) { [weak self] _ in
                self?.showLineup(LineupViewController(marathon: m, adding: pieces))
            })
        }
        sheet.addAction(UIAlertAction(title: "New Line-up", style: .default) { [weak self] _ in self?.showLineup(LineupViewController(pieces: pieces)) })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        present(sheet, animated: true)
    }

    /// A film goes straight in; a show asks which episodes first.
    func addToLineup(_ title: Title) {
        Haptics.tap()
        if title.mediaType == .tv {
            let picker = EpisodePickerViewController(show: title) { [weak self] pieces in self?.addToLineup(pieces) }
            present(UINavigationController(rootViewController: picker), animated: true)
            return
        }
        Task {
            let minutes = Int(Store.shared.tracked(title.id, .movie)?.runtime ?? 0)
            let runtime = minutes > 0 ? minutes : await TMDB.shared.runtime(title.id) ?? 120
            addToLineup([.film(title, minutes: runtime)])
        }
    }

    /// Opens a line-up on this screen's stack, or on its own if there isn't one.
    func showLineup(_ lineup: LineupViewController) {
        if let nav = navigationController { nav.pushViewController(lineup, animated: true) } else {
            present(UINavigationController(rootViewController: lineup), animated: true)
        }
    }
}

extension Piece {
    static func film(_ t: Title, minutes: Int) -> Piece {
        Piece(id: t.id, isEpisode: false, name: t.name, detail: nil, poster: t.posterPath, backdrop: t.backdropPath, minutes: minutes)
    }

    static func episode(_ e: Episode, of show: TitleDetail) -> Piece {
        Piece(id: show.id, isEpisode: true, name: show.name, detail: e.name, poster: show.posterPath, backdrop: e.stillPath ?? show.backdropPath,
              minutes: e.runtime ?? show.runtime ?? 45, season: e.seasonNumber, episode: e.episodeNumber)
    }
}

/// A list row with a title (and a quieter line under it) on the left and its controls on the right.
final class ControlRowCell: UICollectionViewListCell {
    private let title = UILabel.make(Theme.text(.body), Theme.text, lines: 0)
    private let detail = UILabel.make(Theme.text(.footnote), Theme.secondary, lines: 0)
    private let controls = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical
        text.spacing = 2
        controls.spacing = 10
        controls.alignment = .center
        controls.setContentHuggingPriority(.required, for: .horizontal)
        controls.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [text, controls])
        row.spacing = 12
        row.alignment = .center
        contentView.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        let g = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            row.topAnchor.constraint(equalTo: g.topAnchor),
            row.bottomAnchor.constraint(equalTo: g.bottomAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
        ])
        backgroundConfiguration = .listCell()
        backgroundConfiguration?.backgroundColor = Card.fill
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ title: String, detail: String?, controls views: [UIView]) {
        self.title.text = title
        self.detail.text = detail
        self.detail.isHidden = detail == nil
        controls.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach(controls.addArrangedSubview)
    }
}

/// Wide art with a title and two quieter lines beside it: a saved line-up.
private final class LineupRow: UIStackView {
    init(art path: String?, title: String, first: String?, second: String?) {
        super.init(frame: .zero)
        let art = ArtView(radius: 12)
        art.show(TMDB.imageURL(path, .hero), name: nil)
        art.widthAnchor.constraint(equalToConstant: 120).isActive = true
        art.heightAnchor.constraint(equalTo: art.widthAnchor, multiplier: 9.0 / 16).isActive = true
        let name = UILabel.make(Theme.text(.headline, weight: .semibold), Theme.text, lines: 2)
        name.text = title
        let captions = CaptionStack()
        captions.set(first, second, tint: nil)
        captions.second.numberOfLines = 0
        let text = UIStackView(arrangedSubviews: [name, captions])
        text.axis = .vertical
        text.spacing = 3
        [art, text].forEach(addArrangedSubview)
        alignment = .center
        spacing = 12
        isAccessibilityElement = true
        accessibilityLabel = [first, title, second].compactMap { $0 }.joined(separator: ", ")
    }
    required init(coder: NSCoder) { fatalError() }
}
