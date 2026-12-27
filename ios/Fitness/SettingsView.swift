import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var audio: MindfulPlayer
    @State private var advancedWarning = false
    @State private var erase = false
    @State private var maximum = ""
    @State private var maximumStatus: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Plan", selection: store.binding(\.template)) {
                        Text("Adaptive").tag(false); Text("Weekly routine").tag(true)
                    }
                    Toggle("Advanced training", isOn: Binding(get: { store.data.advanced }, set: { enabled in
                        if enabled { advancedWarning = true }
                        else { store.update { $0.advanced = false; $0.choices.pinned = nil } }
                    }))
                    if store.data.advanced { KitPicker() }
                } header: { Text("Training") } footer: {
                    Text("Adaptive plans respond to your week. A weekly routine follows a set pattern when possible. The starter plan uses a sturdy chair and wall. Advanced adds weights, jumps, longer cardio and hard intervals.")
                }
                Section {
                    NavigationLink { RotationSettings() } label: { Label("Tests & reminders", systemImage: "bell") }
                    Toggle("Earward meditations", isOn: store.binding(\.mindful))
                    NavigationLink { CoachSettings() } label: { Label("Optional paid AI", systemImage: "text.bubble") }
                    NavigationLink { WorkoutSoundSettings() } label: { Label("Workout audio", systemImage: "headphones") }
                } footer: { Text("The entire planner works offline. You can hide the Pause tab at any time.") }
                Section {
                    Toggle("Read Apple Health", isOn: Binding(get: { store.data.health }, set: store.setHealth))
                    if store.data.health {
                        Button { Task { await store.syncHealth() } } label: {
                            if store.syncing { ProgressView() } else { Text("Refresh readings") }
                        }.disabled(store.syncing)
                    }
                    if let message = store.healthStatus { Text(message).font(.footnote).foregroundStyle(.secondary) }
                    Toggle("Start paired Apple Watch", isOn: store.binding(\.useWatch))
                } header: { Text("Health & Watch") } footer: {
                    Text("Optional. Resting pulse, HRV and sleep can lighten the plan. Week shows other readings. Turning off Health clears its local readings. A connected Watch can record workouts in Apple Health. Manage access in the Health app.")
                }
                if store.data.advanced {
                    Section {
                        HStack {
                            TextField("Max heart rate", text: $maximum).keyboardType(.numberPad)
                            Text("bpm").foregroundStyle(.secondary)
                            Button("Save") {
                                guard let n = Int(maximum), (80...240).contains(n) else {
                                    maximumStatus = "Enter 80–240 bpm, or clear the setting."; return
                                }
                                if store.update({ $0.maxHR = n }) { maximumStatus = "Maximum saved." }
                            }.buttonStyle(.borderless)
                        }
                        if store.data.maxHR != nil {
                            Button("Clear maximum") { store.update { $0.maxHR = nil }; maximum = ""; maximumStatus = nil }
                        }
                        if let maximumStatus { Text(maximumStatus).foregroundStyle(.secondary) }
                    } header: { Text("Heart rate guide") }
                    footer: { Text("Leave this blank unless you already know your maximum. Heart rate bands are rough training guides. Follow your clinician’s limits and how you feel.") }
                }
                Section {
                    NavigationLink { SafetyView() } label: { Label("Training safely & sources", systemImage: "book") }
                    NavigationLink { PortabilityView() } label: { Label("Export & import", systemImage: "square.and.arrow.up") }
                    NavigationLink { PrivacyView() } label: { Label("Privacy & data", systemImage: "hand.raised") }
                    Link(destination: URL(string: "https://github.com/aeronauty/fitness-five")!) {
                        Label("Open source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Button("Erase local data", role: .destructive) { erase = true }
                } footer: {
                    let info = Bundle.main.infoDictionary
                    Text("Fitness Five \(info?["CFBundleShortVersionString"] as? String ?? "") · Build \(info?["CFBundleVersion"] as? String ?? "")\nOpen source under the MIT licence.")
                }
            }
            .navigationTitle("Settings").paperList()
            .onAppear { maximum = store.data.maxHR.map(String.init) ?? "" }
            .alert("Enable advanced training?", isPresented: $advancedWarning) {
                Button("Keep starter plan", role: .cancel) {}
                Button("Enable advanced") { store.update { $0.advanced = true; $0.choices.pinned = nil } }
            } message: {
                Text("For experienced adults already comfortable with impact, lifting and vigorous exercise. Check your equipment and clear space. If unsure, stay with the starter plan and ask a qualified professional.")
            }
            .alert("Erase Fitness Five data?", isPresented: $erase) {
                Button("Cancel", role: .cancel) {}
                Button("Erase", role: .destructive) {
                    audio.stop()
                    do { try PersonalKey.remove(); try WorkoutSound.clear(); store.erase(); maximum = "" }
                    catch { store.error = "Some local data couldn’t be removed. Please try again." }
                }
            } message: {
                Text("This permanently removes the training log, check-ins, saved audio choices, reminders and AI key on this iPhone. Apple Health records are unchanged.")
            }
        }
    }
}

struct RotationSettings: View {
    @EnvironmentObject private var store: FitnessStore
    var body: some View {
        let rotation = store.data.rotation
        Form {
            Section {
                Picker("Retest every", selection: Binding(get: { rotation.interval }, set: { n in
                    store.changeRotation { $0.interval = n }
                })) {
                    ForEach([2,4,6,8], id: \.self) { Text("\($0) weeks").tag($0 * 7) }
                }
                Toggle("Local reminders", isOn: Binding(get: { rotation.remind }, set: { value in
                    Task { await store.setReminders(value) }
                }))
                if rotation.remind {
                    Picker("Remind me at", selection: Binding(get: { rotation.hour }, set: { hour in
                        store.changeRotation { $0.hour = hour }
                    })) {
                        ForEach(6...21, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                }
            } footer: {
                Text("First checks are spaced out. Each result starts a fresh interval for that test. Reminders use local time and never include your scores. Turn off all tests to pause the rotation.")
            }
            Section("Everyday checks") {
                ForEach(Check.all.filter { !$0.extra }) { item in selection(item) }
            }
            Section {
                ForEach(Check.all.filter(\.extra)) { item in selection(item) }
            } header: {
                Text("For experienced users")
            } footer: {
                Text("Only add movements you already do comfortably. Turning a test off keeps its history.")
            }
        }
        .paperList().navigationTitle("Tests & reminders").navigationBarTitleDisplayMode(.inline)
    }
    private func selection(_ item: Check) -> some View {
        Toggle(item.name, isOn: Binding(get: { store.data.rotation.enabled.contains(item.id) }, set: { value in
            store.changeRotation {
                if value { $0.enabled.insert(item.id) }
                else { $0.enabled.remove(item.id) }
            }
        }))
    }
}

struct SafetyView: View {
    var body: some View {
        List {
            Section("Before you begin") {
                Text("Fitness Five is for general adult fitness. Start at a comfortable level and build gradually. Check that the area, supports and equipment are secure. Ask for help where a test calls for it.")
                Text("Skip any movement that feels unsafe. If you have health concerns, pain, a recent injury, or are returning after illness, ask a qualified professional what is appropriate for you.")
                Text("Stop if you feel pain, dizziness or unusual breathlessness. Seek urgent help for chest pain, fainting or severe breathing difficulty.")
            }
            Section("How to read the numbers") {
                Text("Your weekly targets and recovery checks are planning choices. The planner can suggest a lighter day after short sleep, a higher resting pulse or lower heart rate variability than usual. Missing readings do not establish readiness.")
                Text("Home checks track changes in everyday function. They cannot diagnose a condition, estimate biological age or predict how long you will live. Compare similar conditions and look at trends across several checks.")
            }
            Section("Further reading") {
                Link("CDC · Staying active over time", destination: URL(string: "https://www.cdc.gov/physical-activity-basics/adding-older-adults/")!)
                Link("NHS · Strength exercises", destination: URL(string: "https://www.nhs.uk/live-well/exercise/strength-exercises/")!)
                Link("NHS · Balance exercises", destination: URL(string: "https://www.nhs.uk/live-well/exercise/balance-exercises/")!)
                Link("NHS · Flexibility", destination: URL(string: "https://www.nhs.uk/live-well/exercise/flexibility-exercises/")!)
                Link("NCCIH · Mindfulness", destination: URL(string: "https://www.nccih.nih.gov/health/meditation-and-mindfulness-effectiveness-and-safety")!)
            }
        }.paperList().navigationTitle("Training safely").navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section("On your iPhone") {
                Text("Your training history, measurements, settings, listening progress and optional Health readings stay in local app storage excluded from device backups. There is no Fitness Five account, advertising or tracking.")
                Text("The optional Watch companion can save a workout in Apple Health. Turning off reading clears the Health snapshots from Fitness Five. Erasing this app’s data does not delete records from Apple Health.")
            }
            Section("What leaves the device") {
                Text("The optional assistant sends your typed request, fixed instructions and API credentials to DeepSeek only when you confirm. The provider handles that request under its own terms. History, test scores and Health readings are never added.")
                Text("If you export a CSV, you decide where to store the check-in results or workout totals. Save it somewhere private. Apple Health readings are excluded.")
                Text("An Earward share includes just the chosen recording, transcript and episode details. Sharing and opening external links are always initiated by you.")
            }
            Section {
                Link("Full privacy policy", destination: URL(string: "https://github.com/aeronauty/fitness-five/blob/main/PRIVACY.md")!)
            }
        }.paperList().navigationTitle("Privacy").navigationBarTitleDisplayMode(.inline)
    }
}
