import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var sessions: SessionRouter
    @EnvironmentObject private var audio: MindfulPlayer
    @State private var changing = false
    @State private var confirmUndo: SessionLog?
    @State private var showReason = false
    var body: some View {
        let planner = store.planner
        let workout = planner.workout
        let check = store.data.rotation.suggestion(store.day, easyOnly: planner.easyOnly)
        NavigationStack {
            Page {
                header(planner, workout)
                if store.readOnly { Label("Log unavailable. Reopen Fitness Five to retry.", systemImage: "lock") }
                if planner.reduced || !planner.flags.isEmpty || planner.choices.sore {
                    VStack(alignment: .leading, spacing: 6) {
                        if planner.reduced { Label("Recovery week · Reduced volume", systemImage: "arrow.down.circle") }
                        ForEach(planner.flags, id: \.self) { Label($0, systemImage: "heart") }
                        if planner.choices.sore { Label("Taking it easy on your legs", systemImage: "figure.walk") }
                    }.font(.subheadline).panel()
                }
                if let check {
                    VStack(alignment: .leading, spacing: 13) {
                        Text("Longevity check-in").eyebrow().foregroundStyle(Palette.accent)
                        NavigationLink { CheckDetail(check: check) } label: {
                            RowLabel(icon: check.symbol, title: check.name,
                                     caption: check.focus + (store.data.rotation.readings(check).isEmpty ? " · First measurement" : " · Ready to repeat"))
                        }.buttonStyle(.plain).accessibilityIdentifier("today-check")
                    }.panel()
                }
                if !planner.done.isEmpty {
                    SectionHeading("Done today")
                    ForEach(planner.done) { log in
                        HStack(spacing: 12) {
                            RowIcon(name: "checkmark")
                            VStack(alignment: .leading) {
                                Text(log.title).font(.headline)
                                Text("\(Int(log.minutes)) min").font(.subheadline).foregroundStyle(Palette.detail)
                                if let line = loopLine(log.legs) { Text(line).font(.caption) }
                            }
                            Spacer()
                            Button("Undo") { confirmUndo = log }
                        }.panel()
                    }
                }
                if !workout.plan.isRest { contents(workout) }
                if !planner.restDay && planner.done.isEmpty {
                    DisclosureGroup("Why this plan?", isExpanded: $showReason) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(planner.reason).font(.subheadline).foregroundStyle(Palette.detail)
                            if store.data.health && !store.data.recovery.contains(where: { $0.day == store.day.iso }) {
                                Text("No recovery readings for today. Go by how you feel.").font(.footnote)
                            }
                            if planner.choices.pinned != nil {
                                Button("Return to automatic planning") { store.adjust { $0.pinned = nil; $0.activity = nil } }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    }.panel()
                }
                if !workout.plan.isRest {
                    Button { sessions.review(workout) } label: {
                        Label("Log without timer", systemImage: "checkmark.circle").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                SectionHeading("Take five")
                let free = planner.restricted ? Everyday.shoulders : Everyday.practice
                NavigationLink { PracticeView(plan: free) } label: {
                    RowLabel(icon: "figure.flexibility", title: free.title,
                             caption: planner.restricted ? "Easy seated movements" : "Mobility & stretching").panel()
                }.buttonStyle(.plain)
                if store.data.mindful, let episode = audio.current ?? Episode.shelf.first(where: { $0.minutes == (planner.done.isEmpty ? 2 : 5) }) {
                    NavigationLink { EpisodeView(episode: episode) } label: {
                        RowLabel(icon: "waveform", title: episode.title,
                                 caption: "Earward · \(episode.minutes) min · \(audio.playing ? "Playing" : "Guided meditation")").panel()
                    }.buttonStyle(.plain)
                }
                NavigationLink { SafetyView() } label: {
                    Label("Training safely & sources", systemImage: "book").font(.footnote).frame(maxWidth: .infinity, minHeight: 40)
                }
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { changing = true } label: { HStack { Image(systemName: "slider.horizontal.3"); Text("Adjust") }.font(.subheadline.weight(.semibold)) }
                        .accessibilityLabel("Adjust today")
                }
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $changing) { DayControls() }
            .alert("Remove this workout?", isPresented: Binding(get: { confirmUndo != nil }, set: { if !$0 { confirmUndo = nil } })) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    let id = confirmUndo?.id
                    store.update { $0.sessions.removeAll { $0.id == id } }
                }
            } message: { Text("Removes the log and its sets on this iPhone. Watch records in Health are unchanged.") }
        }
    }

    private func header(_ planner: Planner, _ workout: Workout) -> some View {
        let plan = planner.selected
        return VStack(alignment: .leading, spacing: 12) {
            Text(store.day.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                .eyebrow().foregroundStyle(Palette.leaf)
            Text(planner.done.isEmpty ? plan.title : "Session complete")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 64).fixedSize(horizontal: false, vertical: true)
            if plan.isRest {
                Text(planner.reason).font(.body).padding(.trailing, 35)
                if planner.done.isEmpty && !planner.restDay {
                    Button { changing = true } label: { Text("See my options").actionFill(light: true) }
                }
            } else {
                HStack(spacing: 8) {
                    Label("\(Int(plan.minutes)) min", systemImage: "clock")
                    Text("·")
                    Text("\(plan.blocks.count) blocks")
                    if let a = planner.activity, a != "walk" { Text("· \(a.capitalized)") }
                }.font(.subheadline.weight(.medium))
                Button {
                    audio.stop()
                    sessions.start(workout)
                } label: {
                    Label("Start workout", systemImage: "play.fill").actionFill(light: true)
                }.buttonStyle(.plain).padding(.top, 9)
            }
        }
        .padding(22).foregroundStyle(.white)
        .background { Landscape() }
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func contents(_ workout: Workout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading("Your session")
            VStack(spacing: 0) {
                ForEach(Array(workout.plan.blocks.enumerated()), id: \.offset) { index, block in
                    if index != 0 { Divider().padding(.leading, 50) }
                    if let segment = workout.guide[index] {
                        NavigationLink { SegmentView(block: block, segment: segment) } label: {
                            HStack(spacing: 12) {
                                Text(String(format: "%02d", index+1)).monospacedDigit().font(.caption.bold())
                                    .foregroundStyle(Palette.accent).frame(width: 36, height: 36)
                                    .background(Palette.accent.opacity(0.08), in: Circle())
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(segment.title ?? block.name).font(.body.weight(.medium))
                                    if let band = workout.hr[index] {
                                        Text("\(band.low)–\(band.high) bpm").font(.caption).foregroundStyle(Palette.detail)
                                    }
                                }
                                Spacer(minLength: 0)
                                let unit = block.segment == "rise" ? "rises" : block.unit
                                Text("\(block.amount.formatted()) \(unit)").font(.subheadline).foregroundStyle(Palette.detail)
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                            }.contentShape(Rectangle()).padding(.vertical, 13)
                        }.buttonStyle(.plain).multilineTextAlignment(.leading)
                    } else { Text(block.detail).padding() }
                }
            }.padding(.horizontal, 16).panel(3)
            Text("Use stable supports. Start gently, rest as needed and stop if you feel pain, dizziness or unusual breathlessness.")
                .font(.footnote).foregroundStyle(Palette.detail).padding(.horizontal, 5)
        }
    }
}

struct PracticeView: View {
    let plan: Plan
    @EnvironmentObject private var sessions: SessionRouter
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var audio: MindfulPlayer
    var body: some View {
        let workout = Library.shared.workout(plan, activity: nil, maximum: nil)
        List {
            Section {
                Button {
                    audio.stop()
                    sessions.start(workout, practice: true)
                } label: { Label("Start 5 minutes", systemImage: "play.fill").actionFill() }.buttonStyle(.plain)
                if store.data.sessions.contains(where: { $0.day == store.day && $0.kind == plan.kind }) {
                    Label("Practised today", systemImage: "checkmark.circle").foregroundStyle(Palette.accent)
                }
                Text("Move gently and use support. Stop if anything hurts. A short practice counts towards your week and leaves today’s main session available.")
                    .font(.subheadline).foregroundStyle(Palette.detail)
            }
            ForEach(workout.guide.indices, id: \.self) { i in
                if let guide = workout.guide[i] {
                    Section(guide.title ?? "Movement") {
                        ForEach(guide.items) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack { Text(item.detail.name).bold(); Spacer(); Text(item.dose).font(.subheadline) }
                                Text(item.notes ?? "").font(.subheadline).foregroundStyle(Palette.detail)
                            }
                        }
                    }
                }
            }
        }.paperList().navigationTitle(plan.title).navigationBarTitleDisplayMode(.inline)
    }
}
