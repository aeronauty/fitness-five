import AVFoundation
import CryptoKit
import MediaPlayer
import SwiftUI

/// The same version-one shelf can be followed directly in Earward. Two
/// optional extra fields give this player the duration and paragraph starts.
struct Episode: Codable, Identifiable {
    struct Source: Codable { let title, url: String }
    struct Voice: Codable { let ids: [String]; let label: String; let shareable: Bool }
    let format: Int
    let id: UUID
    let title, subtitle, transcript: String
    let sources: [Source]
    let voice: Voice
    let audioBytes: Int
    let audioSHA256: String
    let sharedAt: Int64
    let audio: String
    let seconds: Int
    let cues: [TimeInterval]

    var key: String { id.uuidString }
    var paragraphs: [String] { transcript.components(separatedBy: "\n\n") }
    var variant: Int { seconds < 180 ? 1 : seconds < 360 ? 2 : 3 }
    var credit: String { voice.label.replacingOccurrences(of: "AI voice: ", with: "") }
    var minutes: Int { seconds / 60 }

    static let shelf: [Episode] = {
        struct Feed: Decodable { let format: Int; let episodes: [Episode] }
        guard let url = Bundle.main.url(forResource: "feed", withExtension: "json"),
              let data = try? Data(contentsOf: url), let feed = try? JSONDecoder().decode(Feed.self, from: data),
              feed.format == 1 else { return [] }
        return feed.episodes
    }()

    func clip() throws -> URL {
        guard format == 1, voice.shareable, !voice.ids.isEmpty, !voice.ids.contains("narrator"),
              voice.label.hasPrefix("AI voice"), !audio.contains("/"), audio.hasSuffix(".m4a"),
              let url = Bundle.main.url(forResource: String(audio.dropLast(4)), withExtension: "m4a") else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard bytes.count == audioBytes, digest == audioSHA256 else { throw CocoaError(.fileReadCorruptFile) }
        return url
    }

    /// Just the public episode. Never include a journal, listening history,
    /// credentials or the voice used to synthesise it.
    func package() throws -> URL {
        let clip = try clip()
        let manifest = try JSONEncoder().encode(self)
        guard manifest.count <= 1 << 20 else { throw CocoaError(.fileWriteUnknown) }
        let header = Data("EARWARD1\n".utf8) + withUnsafeBytes(of: UInt64(manifest.count).bigEndian) { Data($0) }
        let file = URL.temporaryDirectory.appending(path: title).appendingPathExtension("earward")
        try (header + manifest + Data(contentsOf: clip)).write(to: file, options: .atomic)
        return file
    }
}

@MainActor
final class MindfulPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var current: Episode?
    @Published private(set) var playing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var finished: UUID?
    @Published var issue: String?
    private weak var store: FitnessStore?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var request: UUID?
    private var savedAt = 0.0
    private var listened = 0.0
    private var previousPosition = 0.0
    private var targets: [(MPRemoteCommand, Any)] = []

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    }

    @objc nonisolated private func interrupted(_ note: Notification) {
        if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
            Task { @MainActor in self.pause() }
        }
    }
    @objc nonisolated private func routeChanged(_ note: Notification) {
        if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
            Task { @MainActor in self.pause() }
        }
    }

    func position(_ episode: Episode, store: FitnessStore) -> Double {
        current?.id == episode.id ? progress : store.data.positions[episode.key, default: 0]
    }

    func start(_ episode: Episode, store: FitnessStore, at requested: Double? = nil) {
        issue = nil
        do {
            if current?.id != episode.id || player == nil {
                stop()
                WorkoutSound.shared.stop()
                let p = try AVAudioPlayer(contentsOf: episode.clip())
                p.delegate = self
                self.store = store
                current = episode
                player = p
                p.currentTime = min(store.data.positions[episode.key] ?? 0, max(0, p.duration - 1))
                addRemoteControls()
            }
            guard let p = player else { return }
            if let requested { p.currentTime = min(p.duration - 0.1, max(0, requested)) }
            else if finished == episode.id { p.currentTime = 0 }
            finished = nil
            let id = UUID()
            request = id
            previousPosition = p.currentTime
            progress = previousPosition
            savedAt = progress
            timer?.invalidate()
            PlaybackSession.play(p, mode: .spokenAudio) { [weak self] ready in
                guard let self, self.request == id, self.player != nil else { return }
                self.request = nil
                guard ready else {
                    PlaybackSession.deactivate()
                    self.stop()
                    self.issue = "Couldn’t play this recording. You can still follow the transcript below."
                    return
                }
                self.playing = true
                self.updateNowPlaying()
                self.timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.tick() }
                }
            }
        } catch {
            stop()
            issue = "Couldn’t play this recording. You can still follow the transcript below."
        }
    }

    private func tick() {
        guard playing, let player else { return }
        let next = player.currentTime
        listened += max(0, next - previousPosition)
        previousPosition = next
        progress = next
        if abs(progress - savedAt) >= 10 { savePosition() }
    }

    func seek(_ seconds: Double) {
        guard let player else { return }
        let next = min(max(0, seconds), max(0, player.duration - 0.1))
        player.currentTime = next
        previousPosition = next
        progress = next
        finished = nil
        savePosition()
        updateNowPlaying()
    }

    func savePosition() {
        guard let current, finished == nil, let store else { return }
        savedAt = progress
        store.update { $0.positions[current.key] = progress }
    }

    func pause() {
        guard playing || request != nil else { return }
        request = nil
        tick()
        playing = false
        timer?.invalidate()
        savePosition()
        updateNowPlaying()
        PlaybackSession.deactivate(player)
    }

    func stop() {
        pause()
        player = nil
        current = nil
        finished = nil
        listened = 0
        progress = 0
        if !targets.isEmpty {
            targets.forEach { command, target in command.removeTarget(target) }
            targets.removeAll()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player, let episode = current else { return }
            timer?.invalidate()
            playing = false
            guard flag else { PlaybackSession.deactivate(); stop(); issue = "Playback stopped early. Please try again."; return }
            progress = Double(episode.seconds)
            finished = episode.id
            let elapsed = min(episode.seconds, Int((listened + max(0, player.duration - previousPosition)).rounded()))
            store?.update { journal in
                journal.positions[episode.key] = nil
                if elapsed >= 1 { journal.listens.append(Listen(day: .today, episode: episode.title, seconds: elapsed)) }
            }
            listened = 0
            updateNowPlaying()
            PlaybackSession.deactivate()
        }
    }

    private func updateNowPlaying() {
        guard let current else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: current.title,
            MPMediaItemPropertyArtist: "Earward · \(current.voice.label)",
            MPMediaItemPropertyPlaybackDuration: Double(current.seconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
    }

    private func addRemoteControls() {
        let c = MPRemoteCommandCenter.shared()
        targets.append((c.pauseCommand, c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }; return .success
        }))
        targets.append((c.playCommand, c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let self, let current = self.current, let store = self.store { self.start(current, store: store) }
            }
            return .success
        }))
        targets.append((c.changePlaybackPositionCommand, c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in self?.seek(time) }
            return .success
        }))
    }
}
