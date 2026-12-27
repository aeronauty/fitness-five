import SwiftUI

/// One block of today's session: what to do, in order.
struct SegmentView: View {
    let block: Block
    let segment: Segment

    var body: some View {
        List {
            if let intent = segment.intent { Section { Text(intent) } }
            Section(segment.title ?? block.name.capitalized) {
                ForEach(segment.items) { item in
                    NavigationLink { ExerciseView(exercise: item.detail) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.detail.name).font(.headline)
                                if let n = item.notes { Text(n).font(.subheadline).foregroundStyle(.secondary) }
                                if let load = item.load { Text(load).font(.footnote.weight(.medium)) }
                                if let tempo = item.tempo { Text(tempo).font(.footnote) }
                            }
                            Spacer()
                            Text(item.dose).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let s = segment.sources, !s.isEmpty {
                Section("Sources") { ForEach(s, id: \.self) { Text($0).font(.footnote) } }
            }
        }
        .navigationTitle(segment.title ?? block.name.capitalized)
    }
}

/// How to do one exercise: the animation, the cues, what goes wrong, easier and harder versions.
struct ExerciseView: View {
    let exercise: Exercise

    var body: some View {
        List {
            if let a = exercise.animation {
                FigureView(animation: a)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
            }
            Section("Cues") { ForEach(exercise.cues, id: \.self) { Text($0) } }
            if let f = exercise.faults, !f.isEmpty { Section("Watch for") { ForEach(f, id: \.self) { Text($0) } } }
            if exercise.easier != nil || exercise.harder != nil {
                Section("Change it") {
                    if let e = exercise.easier { LabeledContent("Easier", value: e) }
                    if let h = exercise.harder { LabeledContent("Harder", value: h) }
                }
            }
            if let eq = exercise.equipment, !eq.isEmpty {
                Section("Kit") { Text(eq.joined(separator: ", ")) }
            }
            if let s = exercise.sources, !s.isEmpty {
                Section("Sources") { ForEach(s, id: \.self) { Text($0).font(.footnote) } }
            }
        }
        .navigationTitle(exercise.name)
    }
}
