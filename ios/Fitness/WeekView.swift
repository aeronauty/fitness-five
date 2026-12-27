import Charts
import SwiftUI

struct WeekView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var offset = 0
    @State private var deleting: SessionLog?
    var body: some View {
        let day = offset == 0 ? store.day : store.day.monday.adding(offset * 7 + 6)
        let planner = Planner(store.data, day: day)
        let week = planner.week
        let entries = week.sessions
        let days = Set(entries.map(\.day))
        let pauses = store.data.listens.filter { day.monday <= $0.day && $0.day <= day }.map(\.seconds).reduce(0,+)
        NavigationStack {
            Page {
                HStack {
                    Button { offset -= 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel("Previous week")
                    Spacer()
                    Button { offset = 0 } label: {
                        Text("\(day.monday.short) – \(day.monday.adding(6).short)").font(.headline)
                    }.accessibilityHint("Return to this week")
                    Spacer()
                    Button { offset = min(0, offset+1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .disabled(offset == 0).accessibilityLabel("Next week")
                }
                VStack(alignment: .leading, spacing: 18) {
                    Text("\(Int(entries.map(\.minutes).reduce(0,+).rounded())) active minutes")
                        .font(.title2.bold()).foregroundStyle(.white)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            let date = day.monday.adding(i)
                            let active = days.contains(date)
                            VStack(spacing: 9) {
                                Text(date.date.formatted(.dateTime.weekday(.narrow))).font(.caption.bold())
                                Image(systemName: active ? "checkmark" : "minus").font(.caption.bold())
                                    .foregroundStyle(active ? Palette.pine : .white)
                                    .frame(width: 30, height: 30)
                                    .background(active ? Palette.leaf : .white.opacity(0.13), in: Circle())
                                    .overlay { if date == store.day { Circle().stroke(Palette.leaf, lineWidth: 1.5).padding(-3) } }
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(date.short), \(active ? "active" : "no log")")
                        }
                    }
                    ForEach(Array(week.goals.enumerated()), id: \.element.id) { index, goal in
                        VStack(spacing: 7) {
                            HStack {
                                Label(goal.title, systemImage: goal.symbol).font(.subheadline.bold())
                                Spacer()
                                Text(goal.summary).font(.caption.monospacedDigit())
                            }
                            GeometryReader { proxy in
                                Capsule().fill(.white.opacity(0.13))
                                Capsule().fill(Palette.modes[index]).frame(width: proxy.size.width * goal.fraction)
                            }.frame(height: 7)
                        }.accessibilityElement(children: .combine)
                    }
                    if pauses > 0 { Label("\(Double(pauses).clockText) listening", systemImage: "waveform") }
                }
                .foregroundStyle(.white).padding(20).background(Palette.pine, in: RoundedRectangle(cornerRadius: 26))
                Text("These are starting goals for your plan. Power reps include controlled chair rises. Build up gradually at a pace that suits you.")
                    .font(.footnote).foregroundStyle(Palette.detail)
                if store.data.advanced {
                    Label("\(week.runLeft.formatted(.number.precision(.fractionLength(1)))) km left in the weekly running limit", systemImage: "figure.run")
                        .font(.subheadline).panel()
                }
                if offset == 0 {
                    let stretch = entries.last(where: { $0.stretchMin > 0 })
                    if stretch == nil || day.index - (stretch?.day.index ?? day.index) > 1 {
                        NavigationLink { PracticeView(plan: planner.restricted ? Everyday.shoulders : Everyday.practice) } label: {
                            RowLabel(icon: "figure.flexibility", title: "Make time for flexibility", caption: "Start a five-minute practice").panel()
                        }.buttonStyle(.plain)
                    }
                }
                SectionHeading("Training log")
                if entries.isEmpty {
                    Text("No sessions logged this week. A short practice counts too.").font(.subheadline).foregroundStyle(Palette.detail).panel()
                }
                ForEach(entries.reversed()) { session in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(session.title).font(.headline)
                            Spacer()
                            Button(role: .destructive) { deleting = session } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Remove \(session.title)")
                        }
                        Text("\(session.day.short) · \(Int(session.minutes)) min" + (session.runKm > 0 ? " · \(session.runKm.formatted()) km" : ""))
                            .font(.subheadline).foregroundStyle(Palette.detail)
                        if let line = loopLine(session.legs) { Text(line).font(.footnote) }
                        let groups = Dictionary(grouping: session.sets, by: \.exerciseId)
                        ForEach(groups.keys.sorted(), id: \.self) { key in
                            if let sets = groups[key], let first = sets.first {
                                let name = Library.shared.exercises.values.first { $0.libraryId == key }?.name ?? key
                                Text("\(name) · \(sets.count) × \(first.reps) · \(first.loadKg.formatted()) kg").font(.footnote)
                            }
                        }
                    }.panel()
                }
                if store.data.health && offset == 0 {
                    SectionHeading("Apple Health")
                    HealthTrends(journal: store.data)
                }
                NavigationLink { SafetyView() } label: { Label("How to read these numbers", systemImage: "book").font(.footnote) }
            }
            .navigationTitle(offset == 0 ? "This week" : "Past weeks")
            .alert("Remove this session?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    let id = deleting?.id
                    store.update { $0.sessions.removeAll { $0.id == id } }
                }
            } message: { Text("The log and its sets will be removed from this iPhone. Watch records in Health are unchanged.") }
        }
    }
}

struct HealthTrends: View {
    let journal: Journal
    private let names = [
        ("rest", "Resting pulse", "bpm"), ("hrv", "Heart rate variability", "ms"), ("sleep", "Sleep", "h"),
        ("vo2max", "Cardio fitness", "mL/kg/min"), ("body_mass", "Body mass", "kg"),
        ("bp_systolic", "Systolic pressure", "mmHg"), ("bp_diastolic", "Diastolic pressure", "mmHg")
    ]
    private var series: [String: [Measure]] {
        var all = journal.measures
        for reading in journal.recovery {
            if let n = reading.restingHr { all.append(Measure(day: reading.day, metric: "rest", value: n)) }
            if let n = reading.hrvMs { all.append(Measure(day: reading.day, metric: "hrv", value: n)) }
            if let n = reading.sleepH { all.append(Measure(day: reading.day, metric: "sleep", value: n)) }
        }
        return Dictionary(grouping: all.sorted { $0.day < $1.day }, by: \.metric)
    }
    var body: some View {
        let metrics = series
        VStack(alignment: .leading, spacing: 15) {
            if metrics.isEmpty { Text("No readings available yet. Check Health access in Settings.").font(.subheadline) }
            ForEach(names, id: \.0) { metric, name, unit in
                if let points = metrics[metric], let last = points.last {
                    DisclosureGroup {
                        Text("Latest · \(last.day)").font(.caption).foregroundStyle(Palette.detail)
                        if points.count > 1 {
                            Chart(points.suffix(28), id: \.day) { point in
                                LineMark(x: .value("Day", point.day), y: .value(unit, point.value))
                            }.chartXAxis(.hidden).chartYScale(domain: .automatic(includesZero: false))
                                .frame(height: 110).foregroundStyle(Palette.accent)
                            Text("Up to 28 daily averages, in recording order.").font(.caption)
                        }
                    } label: {
                        HStack {
                            Text(name)
                            Spacer()
                            Text("\(last.value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)").monospacedDigit()
                        }.font(.subheadline)
                    }
                }
            }
        }.panel()
    }
}
