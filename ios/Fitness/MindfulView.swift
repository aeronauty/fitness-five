import SwiftUI

struct MindfulView: View {
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var player: MindfulPlayer
    var body: some View {
        NavigationStack {
            Page {
                HStack {
                    Label("Earward", systemImage: "waveform").eyebrow().foregroundStyle(Palette.accent)
                    Spacer()
                    Label("Offline", systemImage: "checkmark.circle").font(.caption.weight(.medium))
                }
                Text("A few minutes to yourself. Find a safe place to sit and pause whenever you like.")
                    .foregroundStyle(Palette.detail)
                ForEach(Episode.shelf) { episode in
                    NavigationLink { EpisodeView(episode: episode) } label: {
                        let time = player.position(episode, store: store)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(episode.minutes) min  ·  \(episode.credit)").eyebrow()
                            Text(episode.title).font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.trailing, 60).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 15)
                            Label(player.current?.id == episode.id && player.playing ? "Playing" :
                                  time > 0 && time < Double(episode.seconds) ? "Resume · \(time.clockText)" : "Listen",
                                  systemImage: player.current?.id == episode.id && player.playing ? "waveform" : "play.fill")
                                .font(.subheadline.bold()).padding(.horizontal, 15).frame(minHeight: 36)
                                .background(.black.opacity(0.26), in: Capsule())
                        }
                        .padding(20).frame(minHeight: 158)
                        .foregroundStyle(.white).multilineTextAlignment(.leading)
                        .background { Landscape(variant: episode.variant) }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    }.buttonStyle(.plain).accessibilityIdentifier("mindful-\(episode.seconds)")
                }
                if Episode.shelf.isEmpty {
                    ContentUnavailableView("Recordings unavailable", systemImage: "waveform.slash")
                }
                Text("Original meditations with synthetic voices. Listen while stationary, never while driving. If uncomfortable, stop and look around you.")
                    .font(.footnote).foregroundStyle(Palette.detail)
                if let recent = store.data.listens.last {
                    Label("Last listen · \(recent.day.short) · \(recent.episode)", systemImage: "clock")
                        .font(.footnote).foregroundStyle(Palette.detail)
                }
            }
            .navigationTitle("Pause")
        }
    }
}

struct EpisodeView: View {
    let episode: Episode
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var player: MindfulPlayer
    @State private var shareURL: URL?
    @State private var shareFailed = false
    @State private var drag: Double?
    @State private var showingText = false
    private var isCurrent: Bool { player.current?.id == episode.id }
    private var playing: Bool { isCurrent && player.playing }
    private var progress: Double { drag ?? player.position(episode, store: store) }
    private var activeLine: Int { episode.cues.lastIndex { $0 <= progress } ?? 0 }
    private var complete: Bool { player.finished == episode.id }
    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 9) {
                Text("Earward  /  \(episode.minutes) min").eyebrow()
                Text(episode.title).font(.largeTitle.bold()).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 60).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 28)
                Text(episode.voice.label).font(.subheadline.weight(.semibold))
            }
            .padding(22).frame(minHeight: 220).foregroundStyle(.white)
            .background { Landscape(variant: episode.variant) }
            .clipShape(RoundedRectangle(cornerRadius: 26))
            VStack(spacing: 12) {
                Slider(value: Binding(get: { min(progress, Double(episode.seconds)) }, set: { drag = $0 }),
                       in: 0...Double(episode.seconds), onEditingChanged: { editing in
                    if !editing, let value = drag {
                        if isCurrent { player.seek(value) }
                        else { store.update { $0.positions[episode.key] = value } }
                        drag = nil
                    }
                }).accessibilityLabel("Playback position")
                HStack {
                    Text(progress.clockText); Spacer(); Text(Double(episode.seconds).clockText)
                }.monospacedDigit().font(.caption).foregroundStyle(Palette.detail)
                HStack(spacing: 40) {
                    seek(-15, icon: "gobackward.15")
                    Button {
                        if playing { player.pause() }
                        else { player.start(episode, store: store) }
                    } label: {
                        Image(systemName: playing ? "pause.fill" : complete ? "arrow.counterclockwise" : "play.fill")
                            .font(.title).frame(width: 72, height: 72)
                            .foregroundStyle(Palette.leaf).background(Palette.pine, in: Circle())
                    }.accessibilityLabel(playing ? "Pause recording" : complete ? "Play again" : "Play recording")
                    seek(15, icon: "goforward.15")
                }
                if let issue = player.issue { Text(issue).font(.callout).foregroundStyle(Palette.detail) }
                if complete { Label("Practice complete", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.accent) }
            }.panel()
            if !complete, episode.paragraphs.indices.contains(activeLine) {
                Text(episode.paragraphs[activeLine])
                    .font(.system(.title3, design: .serif)).lineSpacing(5)
                    .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
                    .padding(.horizontal, 5)
            }
            DisclosureGroup("Full transcript", isExpanded: $showingText) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(episode.paragraphs.enumerated()), id: \.offset) { index, text in
                        Button {
                            if episode.cues.indices.contains(index) { player.start(episode, store: store, at: episode.cues[index]) }
                        } label: {
                            Text(text).foregroundStyle(index == activeLine && playing ? Palette.accent : Palette.ink)
                                .multilineTextAlignment(.leading).lineSpacing(4)
                        }.accessibilityHint("Play from here")
                    }
                }.padding(.top, 14)
            }.panel()
            if let shareURL {
                ShareLink(item: shareURL) { Label("Share Earward episode", systemImage: "square.and.arrow.up") }
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else if shareFailed { Text("This episode couldn’t be prepared for sharing.").font(.footnote) }
            Text("Share the recording and transcript as an .earward file. It opens in Earward. Your listening history stays here.")
                .font(.footnote).foregroundStyle(Palette.detail)
        }
        .navigationTitle("Earward").navigationBarTitleDisplayMode(.inline)
        .task {
            do { shareURL = try await Task.detached(priority: .utility) { try episode.package() }.value }
            catch { shareFailed = true }
        }
    }

    private func seek(_ delta: Double, icon: String) -> some View {
        Button {
            let time = max(0, min(Double(episode.seconds) - 0.1, progress + delta))
            if isCurrent { player.seek(time) }
            else { store.update { $0.positions[episode.key] = time } }
        } label: { Image(systemName: icon).font(.title2).frame(width: 44, height: 44) }
            .accessibilityLabel(delta < 0 ? "Back 15 seconds" : "Forward 15 seconds")
    }
}
