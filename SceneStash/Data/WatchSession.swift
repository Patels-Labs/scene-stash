import ActivityKit
import UIKit
import WidgetKit

extension Notification.Name {
    static let watchChanged = Notification.Name("watchChanged")
}

/// "Start now": keeps time against what you're actually watching, with a Live Activity on the Lock Screen and in
/// the Dynamic Island. Pause for ads or a break and the end time moves with you. Your place is saved to the film
/// as you go, so the strip on its page and Tonight stay right.
final class WatchSession {
    static let shared = WatchSession()

    /// What comes after: the next in today's line-up, or a show's next episode.
    struct Next: Codable {
        let id: Int
        let name: String
        let poster: String?
        let backdrop: String?
        let runtime: Int
        var season: Int?
        var episode: Int?
        /// Minutes between the current one ending and this starting.
        let breakMinutes: Int
        /// For a line-up: minutes from this starting to the line-up ending.
        let rest: Int?

        var key: EpisodeKey? { season.flatMap { s in episode.map { EpisodeKey(season: s, episode: $0) } } }
        var label: String { key.map { "\(name) · S\($0.season), E\($0.episode)" } ?? name }
        var title: Title { Title(id: id, mediaType: key == nil ? .movie : .tv, name: name, posterPath: poster, backdropPath: backdrop) }
    }

    struct State: Codable {
        let id: Int
        let name: String
        let poster: String?
        let backdrop: String?
        let runtime: Int
        let stinger: Bool
        let tint: String
        var startedAt: Date
        var pausedAt: Date?
        /// Set when this is an episode; `id` and `name` are then the show's.
        var season: Int?
        var episode: Int?
        var next: Next? = nil

        var key: EpisodeKey? { season.flatMap { s in episode.map { EpisodeKey(season: s, episode: $0) } } }
        var elapsed: TimeInterval { (pausedAt ?? .now).timeIntervalSince(startedAt) }
        /// When it'll be over if you carry on now; a pause pushes it back minute by minute.
        var ends: Date { Date.now.addingTimeInterval(TimeInterval(runtime * 60) - elapsed) }
        var title: Title { Title(id: id, mediaType: season == nil ? .movie : .tv, name: name, posterPath: poster, backdropPath: backdrop) }
        #if !targetEnvironment(macCatalyst)
        var content: NowShowingAttributes.ContentState {
            .init(startedAt: startedAt, pausedAt: pausedAt, next: next?.label, nextBreak: next?.breakMinutes ?? 0,
                  doneAfter: next?.rest.map { (next?.breakMinutes ?? 0) + $0 })
        }
        #endif
    }

    private static let key = "watchSession"
    private static let pendingKey = "watchNext"

    /// What was next when the last one finished, for the Lock Screen's Start Next.
    private struct Pending: Codable { let next: Next; let finishedAt: Date }
    private var pending: Pending? {
        get { SharedBox.defaults.data(forKey: Self.pendingKey).flatMap { try? JSONDecoder().decode(Pending.self, from: $0) } }
        set { SharedBox.defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.pendingKey) }
    }
    private(set) var state: State? {
        didSet {
            SharedBox.defaults.set(state.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
            NotificationCenter.default.post(name: .watchChanged, object: nil)
        }
    }

    private init() {
        state = SharedBox.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(State.self, from: $0) }
    }

    func isWatching(_ id: Int) -> Bool { state?.id == id }

    /// Wires the Live Activity's buttons to this session.
    func installHooks() {
        WatchHooks.pause = { [weak self] in await self?.pause() }
        WatchHooks.resume = { [weak self] in await self?.resume() }
        WatchHooks.finish = { [weak self] in await self?.finish() }
        WatchHooks.startNext = { [weak self] in await self?.startNext() }
    }

    func start(_ title: Title, runtime: Int, from seconds: Int, stinger: Bool, episode: EpisodeKey? = nil) async {
        // Nothing to keep time against before it's out.
        if episode == nil, title.unreleased { return }
        await stop()
        var tint = "F5B544"
        if let url = TMDB.imageURL(title.posterPath, .poster) {
            if let color = await ImageLoader.shared.tint(for: url) { tint = color.hex }
            await savePoster(url, to: SharedBox.posterURL(title.id))
        }
        state = State(id: title.id, name: title.name, poster: title.posterPath, backdrop: title.backdropPath, runtime: runtime,
                      stinger: stinger, tint: tint, startedAt: Date.now.addingTimeInterval(-TimeInterval(seconds)), pausedAt: nil,
                      season: episode?.season, episode: episode?.episode)
        Store.shared.setPosition(max(seconds, 1), for: title, runtime: runtime)
        pending = nil
        Alerts.cancelBreak()
        Haptics.thunk()
        await restoreActivity()
        // Worked out after the activity's up, as a show's next episode may need fetching.
        guard let s = state, let next = await findNext(s), state?.id == s.id, state?.key == s.key else { return }
        state?.next = next
        await update()
    }

    /// Starts what was next when the last one finished: the Lock Screen's button after Finished.
    func startNext() async {
        guard let p = pending, Date.now.timeIntervalSince(p.finishedAt) < 6 * 3600 else { return }
        let n = p.next
        var stinger = false
        if n.key == nil, let d = try? await TMDB.shared.detail(n.id, .movie) { stinger = d.midCredits || d.afterCredits }
        // A film picks up where you left it.
        let from = n.key == nil ? Int(Store.shared.tracked(n.id, .movie)?.position ?? 0) : 0
        await start(n.title, runtime: n.runtime, from: from, stinger: stinger, episode: n.key)
    }

    /// Next in today's line-up if this is in it; otherwise, for an episode, the show's next one if it's out.
    private func findNext(_ s: State) async -> Next? {
        if let (m, _, slots) = Store.shared.marathonToday(),
           let i = slots.firstIndex(where: { $0.piece.id == s.id && $0.piece.season == s.season && $0.piece.episode == s.episode }) {
            guard i + 1 < slots.count, let last = slots.last else { return nil }
            let p = slots[i + 1].piece
            return Next(id: p.id, name: p.name, poster: p.poster, backdrop: p.backdrop, runtime: p.minutes, season: p.season, episode: p.episode,
                        breakMinutes: slots[i].piece.breakAfter ?? Int(m.breakMinutes), rest: Int(last.end.timeIntervalSince(slots[i + 1].start) / 60))
        }
        guard let k = s.key, let season = try? await TMDB.shared.season(show: s.id, number: k.season) else { return nil }
        var episode = season.episodes.first { $0.episodeNumber == k.episode + 1 }
        if episode == nil { episode = (try? await TMDB.shared.season(show: s.id, number: k.season + 1))?.episodes.first }
        guard let e = episode, DateText.isPast(e.airDate) else { return nil }
        return Next(id: s.id, name: s.name, poster: s.poster, backdrop: e.stillPath ?? s.backdrop, runtime: e.runtime ?? s.runtime,
                    season: e.seasonNumber, episode: e.episodeNumber, breakMinutes: 0, rest: nil)
    }

    /// Puts the Live Activity up for the running session if there isn't one. iOS ends them when the app is
    /// updated, after hours on screen, or when swiped away, while the session itself carries on.
    func restoreActivity() async {
        #if !targetEnvironment(macCatalyst) // Live Activities are iPhone-only; the Mac preview just keeps time.
        guard let state, Activity<NowShowingAttributes>.activities.isEmpty, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // 132 px covers the Lock Screen's 44 pt poster at 3x.
        if let url = TMDB.imageURL(state.poster, .poster) { await savePoster(url, to: SharedBox.livePosterURL(state.id), width: 132) }
        guard self.state?.id == state.id, Activity<NowShowingAttributes>.activities.isEmpty else { return }
        let attributes = NowShowingAttributes(id: state.id, name: state.key.map { "\(state.name) · S\($0.season), E\($0.episode)" } ?? state.name,
                                              runtimeMinutes: state.runtime, tint: state.tint, stinger: state.stinger)
        _ = try? Activity.request(attributes: attributes, content: .init(state: state.content, staleDate: attributes.end(state.content).addingTimeInterval(3600)))
        #endif
    }

    func pause() async {
        guard var s = state, s.pausedAt == nil else { return }
        s.pausedAt = .now
        state = s
        savePosition()
        await update()
    }

    func resume() async {
        guard var s = state, let paused = s.pausedAt else { return }
        s.startedAt = s.startedAt.addingTimeInterval(Date.now.timeIntervalSince(paused))
        s.pausedAt = nil
        state = s
        await update()
    }

    /// Jumps the clock to `seconds` in, playing or paused: skipping a recap, or catching up after one.
    func seek(to seconds: Int) async {
        guard var s = state else { return }
        s.startedAt = (s.pausedAt ?? .now).addingTimeInterval(-TimeInterval(seconds))
        state = s
        savePosition()
        await update()
    }

    /// Marks the film or episode seen and lets the activity show a last "finished" frame before it goes.
    func finish() async {
        guard let s = state else { return }
        state = nil
        if let next = s.next {
            pending = Pending(next: next, finishedAt: .now)
            if next.breakMinutes >= 10 { Alerts.breakOver(next.label, at: .now + TimeInterval((next.breakMinutes - 5) * 60)) }
        }
        if let key = s.key {
            Store.shared.setWatched([key], watched: true, show: s.title, runtime: s.runtime)
        } else {
            Store.shared.track(s.title, status: .seen, runtime: s.runtime)
        }
        Haptics.success()
        #if !targetEnvironment(macCatalyst)
        var final = s.content
        final.finished = true
        for activity in Activity<NowShowingAttributes>.activities {
            // With something next, it stays up through the break so Start Next is there when you're back.
            let stay = max((s.next?.breakMinutes ?? 0) + 5, 10)
            await activity.end(.init(state: final, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(TimeInterval(stay * 60))))
        }
        #endif
    }

    /// Ends tracking without marking anything: another film started, or it left Watching (then `saving` is
    /// false, so the place isn't written back and the film doesn't slip back into Watching).
    func stop(saving: Bool = true) async {
        if saving { savePosition() }
        #if !targetEnvironment(macCatalyst)
        for activity in Activity<NowShowingAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        #endif
        state = nil
    }

    /// Saves how far in you are to the film itself. Called on pause and whenever the app comes forward.
    func savePosition() {
        guard let s = state else { return }
        let seconds = min(Int(s.elapsed), s.runtime * 60 - 60)
        Store.shared.setPosition(max(seconds, 1), for: s.title, runtime: s.runtime)
    }

    private func update() async {
        #if !targetEnvironment(macCatalyst)
        guard let s = state else { return }
        for activity in Activity<NowShowingAttributes>.activities {
            await activity.update(.init(state: s.content, staleDate: nil))
        }
        #endif
    }

    /// Saves a poster where the Live Activity and widgets can read it, `width` pixels across. WidgetKit won't
    /// draw a widget holding too large an image: it leaves the grey placeholder up instead.
    func savePoster(_ url: URL, to file: URL?, width: CGFloat = 360) async {
        guard let file, let image = await ImageLoader.shared.image(url) else { return }
        let size = CGSize(width: width, height: width * 1.5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let thumb = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        try? thumb.jpegData(compressionQuality: 0.75)?.write(to: file)
    }
}

extension UIColor {
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}
