import AVFoundation
import Charts
import SwiftUI

struct CheckInsView: View {
    @EnvironmentObject private var store: FitnessStore
    var body: some View {
        let rotation = store.data.rotation
        let suggestion = store.suggested
        let recorded = rotation.history.filter { $0.day == store.day }
        let queue = rotation.queue()
        NavigationStack {
            Page {
                if let check = suggestion {
                    VStack(alignment: .leading, spacing: 13) {
                        Label("Ready today", systemImage: "calendar").eyebrow().foregroundStyle(Palette.leaf)
                        Text(check.name).font(.title.bold()).padding(.trailing, 56)
                        Text(check.focus + " · \(rotation.readings(check).isEmpty ? "First result" : "Retest")")
                            .font(.subheadline)
                        NavigationLink { CheckDetail(check: check) } label: {
                            Text("Open check-in").actionFill(light: true)
                        }.buttonStyle(.plain)
                        Button("Try another day") {
                            store.changeRotation { $0.deferred[check.id] = store.day.adding(3) }
                        }.font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .padding(22).foregroundStyle(.white).background { Landscape(variant: 3) }
                    .clipShape(RoundedRectangle(cornerRadius: 26))
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        let complete = !recorded.isEmpty
                        Label(complete ? "Checked in today" : queue.isEmpty ? "Rotation paused" : "Take it easy today",
                              systemImage: complete ? "checkmark.circle.fill" : "calendar")
                            .font(.headline).foregroundStyle(Palette.accent)
                        if let first = queue.first {
                            let next = max(store.day.adding(1), rotation.due(first))
                            Text("Up next · \(first.name) · \(next.short)").font(.subheadline)
                        } else { NavigationLink("Choose tests") { RotationSettings() } }
                    }.panel()
                }
                if !queue.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeading("Your rotation")
                        Text("Repeat every \(rotation.interval / 7) weeks. Compare your own results under similar conditions. These measures can’t predict lifespan.")
                            .font(.subheadline).foregroundStyle(Palette.detail)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(queue.enumerated()), id: \.element.id) { index, check in
                            if index > 0 { Divider().padding(.leading, 50) }
                            checkRow(check)
                        }
                    }.padding(.horizontal, 15).panel(2)
                }
                let others = Check.all.filter { !rotation.enabled.contains($0.id) && !rotation.readings($0).isEmpty }
                if !others.isEmpty {
                    SectionHeading("Past checks")
                    VStack { ForEach(others) { checkRow($0) } }.panel()
                }
                NavigationLink { RotationSettings() } label: {
                    RowLabel(icon: "bell", title: "Tests & reminders",
                             caption: rotation.remind ? "Local reminders on" : "Choose tests and set your pace").panel()
                }.buttonStyle(.plain)
                SectionHeading("Between checks")
                ForEach([Everyday.practice, Everyday.balance, Everyday.shoulders]) { plan in
                    NavigationLink { PracticeView(plan: plan) } label: {
                        RowLabel(icon: "figure.flexibility", title: plan.title, caption: "5 min · Guided practice").panel()
                    }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Check-ins")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { RotationSettings() } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Tests and reminders")
                }
            }
        }
    }

    private func checkRow(_ check: Check) -> some View {
        let rotation = store.data.rotation
        let last = rotation.readings(check).last
        let due = rotation.due(check)
        let enabled = rotation.enabled.contains(check.id)
        return NavigationLink { CheckDetail(check: check) } label: {
            HStack(spacing: 12) {
                RowIcon(name: check.symbol, size: 38)
                VStack(alignment: .leading, spacing: 4) {
                    Text(check.name).font(.headline).foregroundStyle(Palette.ink)
                    Text(last.map { "\(check.display($0.value)) · \($0.day.short)" } ?? check.focus)
                        .font(.subheadline).foregroundStyle(Palette.detail)
                }
                Spacer(minLength: 2)
                if enabled {
                    Text(due <= store.day ? "Due" : due.short).font(.caption.weight(.medium))
                        .foregroundStyle(Palette.accent)
                }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }.padding(.vertical, 15).contentShape(Rectangle())
        }.multilineTextAlignment(.leading).buttonStyle(.plain).accessibilityIdentifier("check-" + check.id)
    }
}

struct CheckDetail: View {
    let check: Check
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var audio: MindfulPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var error: String?
    @State private var saved = false
    @State private var deleting: Reading?
    @State private var timing = false
    @State private var showDemo = false
    @FocusState private var typing: Bool
    var history: [Reading] { store.data.rotation.readings(check) }
    var body: some View {
        let latest = history.last
        let today = latest?.day == store.day
        let easy = store.planner.easyOnly
        let enabled = store.data.rotation.enabled.contains(check.id)
        ScrollViewReader { reader in
            Page {
                Text(check.focus).eyebrow().foregroundStyle(Palette.accent).id("top")
                Text(check.name).font(.largeTitle.bold())
                if saved && today {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Saved today", systemImage: "checkmark.circle.fill").font(.headline)
                        if let latest { Text(check.display(latest.value)).font(.largeTitle.bold().monospacedDigit()) }
                        if enabled { Text("Next check · \(store.data.rotation.due(check).short)") }
                        Button("Done") { dismiss() }.actionFill(light: true)
                    }.padding(20).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading).background(Palette.pine, in: RoundedRectangle(cornerRadius: 22))
                }
                if !history.isEmpty { CheckHistory(check: check, readings: history) { deleting = $0 } }
                if easy && !check.gentle {
                    Label("It’s a recovery day or you’ve already trained. Leave this test for a fresh day.", systemImage: "moon.stars")
                        .font(.subheadline).panel()
                }
                VStack(alignment: .leading, spacing: 12) {
                    Label("Set up safely", systemImage: "checkmark.shield").font(.headline)
                    Text(check.setup)
                    Text("Stop if you feel pain, dizziness or unusual breathlessness. It’s fine to skip this check.")
                        .font(.subheadline).foregroundStyle(Palette.detail)
                }.panel()
                VStack(alignment: .leading, spacing: 16) {
                    Text("How to measure").font(.headline)
                    ForEach(Array(check.steps.enumerated()), id: \.offset) { i, text in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(i+1)").font(.caption.bold()).frame(width: 24, height: 24)
                                .foregroundStyle(Palette.pine).background(Palette.leaf, in: Circle())
                            Text(text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let demo = Library.shared.exercises[check.demoID]?.animation, check.id != "dead_hang" {
                        DisclosureGroup("Movement demonstration", isExpanded: $showDemo) {
                            if showDemo { FigureView(animation: demo).frame(height: 270).clipShape(RoundedRectangle(cornerRadius: 16)) }
                        }
                    }
                }.panel()
                if check.limit != nil && !easy {
                    Button {
                        audio.stop()
                        timing = true
                    } label: { Label("Open timer", systemImage: "timer").actionFill() }.buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text(today ? "Correct today’s result" : "Today’s result").font(.headline)
                    HStack {
                        if check.range.lowerBound < 0 {
                            Button("±") {
                                if input.hasPrefix("-") { input.removeFirst() } else { input = "-" + input }
                            }.font(.title2.bold()).frame(width: 44, height: 44)
                                .background(Palette.accent.opacity(0.10), in: Circle())
                                .accessibilityLabel("Change sign")
                        }
                        TextField("Result", text: $input).keyboardType(check.step == 1 ? .numberPad : .decimalPad)
                            .font(.title2.monospacedDigit()).textFieldStyle(.roundedBorder)
                            .focused($typing).accessibilityLabel("\(check.name) result in \(check.unit)")
                        Text(check.unit)
                    }
                    Text(check.formatHint).font(.footnote).foregroundStyle(Palette.detail)
                    if let error { Text(error).font(.subheadline).foregroundStyle(.red) }
                    Button {
                        typing = false
                        guard let value = input.decimalValue, check.validate(value) else {
                            error = "Enter \(check.range.lowerBound.formatted()) to \(check.range.upperBound.formatted()) \(check.unit). \(check.formatHint)"
                            return
                        }
                        if store.changeRotation({ $0.record(check, value, day: store.day) }) {
                            error = nil; saved = true
                            withAnimation { reader.scrollTo("top", anchor: .top) }
                        }
                    } label: { Text(today ? "Update result" : "Save result").actionFill() }
                        .buttonStyle(.plain).disabled(input.isEmpty).opacity(input.isEmpty ? 0.5 : 1)
                }.panel().id("entry")
                if enabled && !today && store.data.rotation.due(check) <= store.day {
                    Button("Defer for three days") {
                        store.changeRotation { $0.deferred[check.id] = store.day.adding(3) }
                        dismiss()
                    }.frame(maxWidth: .infinity, minHeight: 44)
                }
                SectionHeading("Between checks")
                let plan = store.planner.restricted ? Everyday.shoulders : check.practice
                NavigationLink { PracticeView(plan: plan) } label: {
                    RowLabel(icon: "figure.flexibility", title: plan.title, caption: "5 min · Guided practice").panel()
                }.buttonStyle(.plain)
                Text(check.reason).font(.subheadline).foregroundStyle(Palette.detail)
                if let url = URL(string: check.source) {
                    Link("Read the background", destination: url).font(.subheadline.weight(.semibold))
                }
            }
            .navigationTitle("Check-in").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if input.isEmpty, today, let latest { input = latest.value.formatted(.number.grouping(.never)) }
            }
            .fullScreenCover(isPresented: $timing, onDismiss: { withAnimation { reader.scrollTo("entry", anchor: .center) } }) {
                TestTimer(check: check) { n in
                    input = n.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
                }
            }
            .alert("Remove this result?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    let id = deleting?.id
                    store.changeRotation { $0.history.removeAll { $0.id == id } }
                    saved = false; input = ""
                }
            } message: { Text("This changes your history and the date of the next check.") }
        }
    }
}

struct CheckHistory: View {
    let check: Check
    let readings: [Reading]
    let remove: (Reading) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let last = readings.last {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latest · \(last.day.short)").font(.caption).foregroundStyle(Palette.detail)
                        Text(check.display(last.value)).font(.title2.bold().monospacedDigit())
                    }
                    Spacer()
                    if readings.count > 1 {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Since last check").font(.caption).foregroundStyle(Palette.detail)
                            Text(check.display(last.value - readings[readings.count-2].value, signed: true))
                                .font(.headline.monospacedDigit()).foregroundStyle(Palette.accent)
                        }
                    }
                }
            }
            if readings.count > 1 {
                Chart(readings) { r in
                    LineMark(x: .value("Date", r.day.date), y: .value(check.unit, r.value))
                    PointMark(x: .value("Date", r.day.date), y: .value(check.unit, r.value))
                }
                .foregroundStyle(Palette.accent).chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 140).accessibilityLabel("\(check.name) history")
            }
            DisclosureGroup("All results (\(readings.count))") {
                ForEach(readings.reversed()) { r in
                    HStack {
                        Text(r.day.date.formatted(date: .abbreviated, time: .omitted))
                        Spacer()
                        Text(check.display(r.value)).monospacedDigit()
                        Button(role: .destructive) { remove(r) } label: {
                            Image(systemName: "trash").frame(width: 40, height: 44)
                        }.accessibilityLabel("Delete result from \(r.day.short)")
                    }.font(.subheadline)
                }
            }
        }.panel()
    }
}
