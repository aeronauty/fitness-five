import SwiftUI

struct DayControls: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let planner = store.planner
        let picks = planner.choices
        NavigationStack {
            Form {
                Section {
                    Picker("Time available", selection: Binding(get: { picks.minutes ?? 0 }, set: { n in
                        store.adjust { $0.minutes = n == 0 ? nil : n }
                    })) {
                        Text("Any time").tag(0)
                        ForEach(Array(Set([10, 15, 20, 30, 45, 60, 90] + [picks.minutes].compactMap { $0 })).sorted(), id: \.self) {
                            Text("\($0) min").tag($0)
                        }
                    }
                    Toggle("Legs sore today", isOn: Binding(get: { picks.sore }, set: { value in store.adjust { $0.sore = value } }))
                    if store.data.advanced { KitPicker() }
                } footer: {
                    Text("Time and soreness reset each day. The planner leaves out anything that won’t fit.")
                }
                Section("Today’s options") {
                    Button {
                        store.adjust { $0.pinned = nil; $0.activity = nil }
                    } label: { option("Automatic", picks.pinned == nil) }
                    ForEach(planner.options) { plan in
                        Button {
                            store.adjust { $0.pinned = plan.kind }
                        } label: { option(plan.isRest ? "Rest today" : "\(plan.title) · \(Int(plan.minutes)) min", picks.pinned == plan.id) }
                    }
                }
                if planner.activities.count > 1 {
                    Section {
                        Picker("Cardio", selection: Binding(get: { planner.activity ?? "" }, set: { value in
                            store.adjust { $0.activity = value }
                        })) {
                            ForEach(planner.activities, id: \.self) { Text($0.capitalized).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                }
                Section {
                    NavigationLink { ChangeRequestView { dismiss() } } label: {
                        Label("Describe a change", systemImage: "text.bubble")
                    }
                } footer: {
                    Text("Try a free shortcut like “20 minute walk”. You can also use your own paid AI key.")
                }
            }
            .paperList()
            .navigationTitle("Adjust today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func option(_ title: String, _ selected: Bool) -> some View {
        HStack {
            Text(title).foregroundStyle(Palette.ink)
            Spacer()
            if selected { Image(systemName: "checkmark").font(.body.bold()) }
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct KitPicker: View {
    @EnvironmentObject private var store: FitnessStore
    var body: some View {
        Picker("Equipment", selection: store.binding(\.kit)) {
            Text("No machines").tag("bodyweight")
            Text("Dumbbells").tag("dumbbells")
            Text("Full home gym").tag("home")
        }
    }
}

struct ChangeRequestView: View {
    @EnvironmentObject private var store: FitnessStore
    var applied: () -> Void
    @State private var input = ""
    @State private var issue: String?
    @State private var proposal: RequestEdit?
    @State private var working: Task<Void, Never>?
    @State private var confirm = false
    @State private var previewDay: Day?
    @FocusState private var typing: Bool
    var body: some View {
        Form {
            Section {
                TextField("A 20 minute walk", text: $input, axis: .vertical)
                    .focused($typing).lineLimit(2...5)
                    .disabled(working != nil)
                    .onChange(of: input) { _, text in
                        if text.count > 500 { input = String(text.prefix(500)) }
                        issue = nil; proposal = nil
                    }
                Button("Preview on this iPhone") {
                    typing = false
                    do { try preview(RequestEdit.local(input)) }
                    catch { issue = error.localizedDescription }
                }.disabled(input.isEmpty || working != nil)
            } footer: { Text("Free shortcuts understand simple time limits, walking, stretching, lifting and rest.") }
            if let issue { Section { Text(issue).foregroundStyle(.secondary) } }
            if let proposal, let preview = try? proposal.preview(store.data, day: store.day) {
                Section("Proposed plan") {
                    Text(preview.selected.title).font(.headline)
                    if !preview.selected.isRest {
                        Text("\(Int(preview.selected.minutes)) min" + (preview.activity.map { " · \($0.capitalized)" } ?? ""))
                    }
                    if preview.choices.sore { Text("Legs marked sore for today") }
                    HStack {
                        Button("Apply") {
                            do {
                                guard previewDay == store.day else { throw RequestEdit.Issue.unavailable }
                                let next = try proposal.preview(store.data, day: store.day)
                                if store.update({ $0.choices = next.choices }) { applied() }
                            } catch { issue = error.localizedDescription }
                        }.buttonStyle(.borderedProminent)
                        Button("Keep current") { self.proposal = nil }.buttonStyle(.bordered)
                    }
                }
            }
            Section {
                if working != nil {
                    HStack { ProgressView(); Text("Reading your request…"); Spacer()
                        Button("Cancel") { working?.cancel(); working = nil }
                    }
                } else {
                    Button("Send to DeepSeek…") {
                        typing = false
                        guard PersonalKey.read() != nil else { issue = RequestEdit.Issue.noKey.errorDescription; return }
                        confirm = true
                    }.disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    NavigationLink("Manage personal key") { CoachSettings() }
                }
            } header: {
                Text("Optional paid AI")
            } footer: {
                Text("DeepSeek charges your account per request. Only the text you enter and fixed instructions are sent. Leave out personal or medical details. The app adds no Health data or history.")
            }
        }
        .paperList()
        .navigationTitle("Describe a change")
        .alert("Send this text to DeepSeek?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Send paid request") { send() }
        } message: { Text("DeepSeek will process the following message and may charge your API account.\n\n\(input)") }
        .onDisappear { working?.cancel(); working = nil }
    }
    private func preview(_ edit: RequestEdit) throws {
        _ = try edit.preview(store.data, day: store.day)
        previewDay = store.day; proposal = edit; issue = nil
    }
    private func send() {
        proposal = nil; issue = nil
        working = Task {
            do {
                let edit = try await Coach.interpret(input)
                guard !Task.isCancelled else { return }
                try preview(edit)
            } catch {
                if Task.isCancelled { return }
                issue = error.localizedDescription
            }
            working = nil
        }
    }
}

struct CoachSettings: View {
    @State private var key = ""
    @State private var hasKey = false
    @State private var status: String?
    var body: some View {
        Form {
            Section {
                Label(hasKey ? "Personal key saved" : "No key configured", systemImage: hasKey ? "key.fill" : "lock")
                SecureField("DeepSeek API key", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(hasKey ? "Replace key" : "Save in Keychain") {
                    do {
                        try PersonalKey.save(key)
                        key = ""; hasKey = true; status = "Key saved on this iPhone. No request has been made."
                    } catch { status = error.localizedDescription }
                }.disabled(key.isEmpty)
                if hasKey {
                    Button("Remove key", role: .destructive) {
                        do { try PersonalKey.remove(); key = ""; hasKey = false; status = "Key removed." }
                        catch { status = error.localizedDescription }
                    }
                }
                if let status { Text(status).foregroundStyle(.secondary) }
            } header: { Text("DeepSeek Flash") }
            footer: { Text("Use a personal API account. DeepSeek bills you directly. Fitness Five saves the key in this device’s Keychain and uses it only when you confirm a paid request.") }
            Section {
                Text("All plans, tests, exercise guides and recordings work for free. Under Today → Adjust → Describe a change, AI can interpret a request in your own words. Always review the proposed change.")
                Text("The provider receives the text you type, fixed instructions and the connection details needed to handle your request. Leave health details out. Your journal is never attached.")
                Link("Provider privacy policy", destination: URL(string: "https://cdn.deepseek.com/policies/en-US/deepseek-privacy-policy.html")!)
                Link("Provider pricing", destination: URL(string: "https://api-docs.deepseek.com/quick_start/pricing")!)
            }
        }
        .paperList().navigationTitle("Optional AI").navigationBarTitleDisplayMode(.inline)
        .onAppear { hasKey = PersonalKey.read() != nil }
        .onDisappear { key = "" }
    }
}
