import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Serialise the blocking session transitions so an old stop can never
/// deactivate a new player. The caller cancels late callbacks by request ID.
enum PlaybackSession {
    private static let queue = DispatchQueue(label: "FitnessFive.Audio", qos: .userInitiated)

    static func play(_ player: AVAudioPlayer, mode: AVAudioSession.Mode, then action: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: mode)
                try session.setActive(true)
                let playing = player.prepareToPlay() && player.play()
                DispatchQueue.main.async { action(playing) }
            } catch {
                DispatchQueue.main.async { action(false) }
            }
        }
    }

    static func deactivate(_ player: AVAudioPlayer? = nil) {
        queue.async {
            player?.pause()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Optional workout tracks are files explicitly chosen by the listener.
/// A workout with no track leaves other apps' playback alone.
@MainActor
final class WorkoutSound: ObservableObject {
    static let shared = WorkoutSound()
    static let groups = ["mobility", "power", "strength", "cardio", "stretch"]
    private static let directory = Installation.folder.appending(path: "Tracks")
    private var player: AVAudioPlayer?
    private var request: UUID?
    @Published private(set) var playing: String?
    @Published private(set) var names: [String: String] = [:]
    @Published var issue: String?
    var muted = false

    private init() { reload() }
    static func group(_ name: String) -> String { name.hasPrefix("cardio") ? "cardio" : name }

    private func folder(_ group: String) -> URL { Self.directory.appending(path: group) }
    private func reload() {
        names = [:]
        for group in Self.groups {
            if let file = try? FileManager.default.contentsOfDirectory(at: folder(group), includingPropertiesForKeys: nil,
                                                                        options: .skipsHiddenFiles).first {
                names[group] = file.lastPathComponent
            }
        }
    }

    func choose(_ source: URL, group: String) throws {
        guard Self.groups.contains(group), source.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        defer { source.stopAccessingSecurityScopedResource() }
        _ = try AVAudioPlayer(contentsOf: source)
        let fm = FileManager.default
        let staging = Self.directory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: source, to: staging.appending(path: source.lastPathComponent))
        if playing == group { stop() }
        if fm.fileExists(atPath: folder(group).path) {
            _ = try fm.replaceItemAt(folder(group), withItemAt: staging)
        } else { try fm.moveItem(at: staging, to: folder(group)) }
        reload()
    }

    func remove(_ group: String) throws {
        guard Self.groups.contains(group) else { return }
        if playing == group { stop() }
        try FileManager.default.removeItem(at: folder(group))
        reload()
    }

    static func clear() throws {
        shared.stop()
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        shared.reload()
    }

    func play(_ mode: String) {
        let group = Self.group(mode)
        if playing == group { return }
        stop()
        guard !muted, let file = names[group] else { return }
        let id = UUID()
        request = id
        playing = group
        do {
            let sound = try AVAudioPlayer(contentsOf: folder(group).appending(path: file))
            sound.numberOfLoops = -1
            player = sound
            issue = nil
            PlaybackSession.play(sound, mode: .default) { [weak self] ready in
                guard let self, self.request == id, !ready else { return }
                self.stop()
                self.issue = "Couldn’t open this track. Choose a different audio file."
            }
        } catch {
            stop()
            issue = "Couldn’t open this track. Choose a different audio file."
        }
    }

    func stop() {
        guard request != nil else { return }
        request = nil
        PlaybackSession.deactivate(player)
        player = nil
        playing = nil
    }
}

struct WorkoutSoundSettings: View {
    @ObservedObject private var sound = WorkoutSound.shared
    @State private var choosing = false
    @State private var group = ""
    var body: some View {
        Form {
            Section {
                ForEach(WorkoutSound.groups, id: \.self) { mode in
                    Button { group = mode; choosing = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mode.capitalized).foregroundStyle(Palette.ink)
                            Text(sound.names[mode] ?? "Choose audio…").font(.footnote).lineLimit(1)
                        }
                    }
                    .swipeActions {
                        if sound.names[mode] != nil {
                            Button("Remove", role: .destructive) {
                                do { try sound.remove(mode) }
                                catch { sound.issue = "Couldn’t remove this track." }
                            }
                        }
                    }
                }
            } footer: {
                Text("Choose files you have permission to use. The app copies each to this iPhone and loops it during that part of a workout. Swipe to remove a track. Leave these empty to use your usual audio app.")
            }
            if let issue = sound.issue { Text(issue) }
        }
        .paperList().navigationTitle("Workout audio").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.audio]) { result in
            do { try sound.choose(result.get(), group: group); sound.issue = nil }
            catch { sound.issue = "Choose a playable audio file from Files." }
        }
    }
}
