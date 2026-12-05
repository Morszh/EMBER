import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

@MainActor final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var current: Track?
    @Published private(set) var playing = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published var importing = false
    @Published var notice: String?
    private let library = Library()
    private var audio: AVAudioPlayer?
    private var queue = PlayQueue()
    private var original: [UUID] = []
    private var timer: AnyCancellable?
    private var artworkTask: Task<Void, Never>?
    private var resumeAfterInterruption = false
    @Published private(set) var artwork: UIImage?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var notifications: [NSObjectProtocol] = []

    override init() {
        super.init()
        do { try library.prepare(); tracks = try library.load() } catch { notice = error.localizedDescription }
        shuffle = UserDefaults.standard.bool(forKey: "shuffle")
        repeatMode = RepeatMode(rawValue: UserDefaults.standard.string(forKey: "repeat") ?? "") ?? .off
        configureRemote()
        let center = NotificationCenter.default
        notifications.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in self?.interrupted(type: type, options: options) }
        })
        notifications.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { Task { @MainActor in self?.pause() } }
        })
        timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            guard let self, let audio = self.audio, self.playing else { return }
            self.elapsed = audio.currentTime
        }
    }
    func importFiles(_ urls: [URL]) {
        guard !importing else { return }; importing = true
        let existing = tracks, store = library
        Task {
            let (newTracks, errors) = await store.importURLs(urls, existing: existing)
            tracks = newTracks; importing = false
            let count = newTracks.count - existing.count
            notice = "Imported \(count) track(s)." + (errors.isEmpty ? "" : "\n" + errors.prefix(8).joined(separator: "\n"))
        }
    }
    func remove(_ track: Track) {
        guard !importing else { return }
        var updated = tracks; updated.removeAll { $0.id == track.id }
        do { try library.save(updated) } catch { notice = error.localizedDescription; return }
        tracks = updated; original.removeAll { $0 == track.id }
        if current?.id == track.id { stop(); queue = PlayQueue() }
        else if let id = current?.id { queue.reset(original, selected: id, shuffle: shuffle) }
        do { try FileManager.default.removeItem(at: library.url(track)) } catch { notice = error.localizedDescription }
    }
    func select(_ track: Track, from list: [Track]) {
        original = list.map(\.id); queue.reset(original, selected: track.id, shuffle: shuffle); start(track.id)
    }
    private func start(_ id: UUID) {
        guard let track = tracks.first(where: { $0.id == id }) else { return }
        audio?.stop(); playing = false; current = track; elapsed = 0; duration = track.duration; artwork = nil; artworkTask?.cancel()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioPlayer(contentsOf: library.url(track)); next.delegate = self; next.prepareToPlay(); audio = next; duration = next.duration
            playing = next.play(); if !playing { notice = "Unable to start playback." }
            publishNowPlaying()
            let url = library.url(track)
            artworkTask = Task { [weak self] in
                let metadata = (try? await AVURLAsset(url: url).load(.commonMetadata)) ?? []
                for item in metadata where item.commonKey == .commonKeyArtwork {
                    if let data = try? await item.load(.dataValue), let image = UIImage(data: data), !Task.isCancelled, self?.current?.id == id {
                        self?.artwork = image; self?.publishNowPlaying(); break
                    }
                }
            }
        } catch { audio = nil; notice = error.localizedDescription; publishNowPlaying() }
    }
    func toggle() {
        if playing { pause() } else if audio != nil { resume() } else if let first = tracks.first { select(first, from: tracks) }
    }
    func pause() { audio?.pause(); playing = false; elapsed = audio?.currentTime ?? elapsed; publishNowPlaying() }
    func resume() {
        guard let audio else { return }
        do { try AVAudioSession.sharedInstance().setActive(true); if audio.currentTime >= audio.duration { audio.currentTime = 0 }; playing = audio.play(); elapsed = audio.currentTime; publishNowPlaying() }
        catch { notice = error.localizedDescription }
    }
    func seek(_ seconds: Double) {
        guard let audio, seconds.isFinite else { return }
        audio.currentTime = max(0, min(seconds, audio.duration)); elapsed = audio.currentTime; publishNowPlaying()
    }
    func restart() { seek(0) }
    func previous() { if elapsed > 3 { restart() } else if let id = queue.previous() { if id == current?.id { restart() } else { start(id) } } }
    func next(automatic: Bool = false) {
        if let id = queue.advance(mode: repeatMode, automatic: automatic) { start(id) }
        else if automatic { playing = false; elapsed = duration; publishNowPlaying() }
    }
    func toggleShuffle() {
        shuffle.toggle(); UserDefaults.standard.set(shuffle, forKey: "shuffle")
        if let id = current?.id { queue.reset(original, selected: id, shuffle: shuffle) }
    }
    func cycleRepeat() { repeatMode = repeatMode.next; UserDefaults.standard.set(repeatMode.rawValue, forKey: "repeat"); publishNowPlaying() }
    private func stop() { audio?.stop(); audio = nil; artworkTask?.cancel(); artwork = nil; current = nil; playing = false; elapsed = 0; duration = 0; MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in guard let self, self.audio === player else { return }; if flag { self.next(automatic: true) } else { self.pause(); self.notice = "Playback ended unexpectedly." } }
    }
    private func interrupted(type: UInt?, options: UInt) {
        if type == AVAudioSession.InterruptionType.began.rawValue { resumeAfterInterruption = playing; pause() }
        else if type == AVAudioSession.InterruptionType.ended.rawValue { if resumeAfterInterruption && AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) { resume() }; resumeAfterInterruption = false }
    }
    private func publishNowPlaying() {
        guard let current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: current.title, MPMediaItemPropertyArtist: current.artist, MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0]
        if let artwork { info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork } }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func configureRemote() {
        let c = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
            command.isEnabled = true
            let target = command.addTarget { [weak self] _ in Task { @MainActor in if let self { action(self) } }; return .success }
            remoteTargets.append((command, target))
        }
        bind(c.playCommand) { $0.resume() }; bind(c.pauseCommand) { $0.pause() }; bind(c.togglePlayPauseCommand) { $0.toggle() }; bind(c.nextTrackCommand) { $0.next() }; bind(c.previousTrackCommand) { $0.previous() }
        c.changePlaybackPositionCommand.isEnabled = true
        let target = c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(position) }; return .success
        }
        remoteTargets.append((c.changePlaybackPositionCommand, target))
    }
}
