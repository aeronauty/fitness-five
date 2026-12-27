import SwiftUI
import UniformTypeIdentifiers

/// A narrow, documented interchange format. Only stable IDs, dates, numeric
/// values and units cross the boundary. Never serialise the journal wholesale.
enum PortableLog {
    static let header = "date,check_id,value,unit"
    static let limit = 2 * 1024 * 1024
    enum Problem: LocalizedError {
        case format, empty, size, row(Int)
        var errorDescription: String? {
            switch self {
            case .format: return "Use a Fitness Five check-in CSV with date, check_id, value and unit columns."
            case .empty: return "This file has no new results. Existing readings are unchanged."
            case .size: return "Choose a file smaller than 2 MB."
            case .row(let n): return "Check line \(n). Use a real date through today, a known test, an allowed value and its matching unit."
            }
        }
    }

    private static func decimal(_ value: Double) -> String {
        if abs(value) < 0.00001 { return "0" }
        return value.rounded() == value ? String(Int(value)) :
            String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    static func checks(_ rotation: Rotation) -> String {
        var lines = [header]
        for r in rotation.history.sorted(by: { ($0.day, $0.test) < ($1.day, $1.test) }) {
            guard let c = Check.find(r.test), c.validate(r.value) else { continue }
            lines.append([r.day.iso, c.id, decimal(r.value), c.unit].joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    static func workouts(_ entries: [SessionLog]) -> String {
        var lines = ["date,session,minutes,sets,power_reps,easy_min,hard_min,mobility_min,stretch_min,run_km"]
        for s in entries.sorted(by: { $0.day < $1.day }) {
            guard s.kind.range(of: "^[a-z0-9_]+$", options: .regularExpression) != nil else { continue }
            let amounts = [s.easyMin, s.hardMin, s.mobilityMin, s.stretchMin, s.runKm].map(decimal)
            let fields = [s.day.iso, s.kind, decimal(s.minutes), String(s.strengthSets), String(s.groundContacts)] + amounts
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    static func preview(_ data: Data, rotation: Rotation, today: Day) throws -> [Reading] {
        guard data.count < limit else { throw Problem.size }
        guard let input = String(data: data, encoding: .utf8) else { throw Problem.format }
        let lines = input.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            .split(whereSeparator: \.isNewline)
        guard lines.first == Substring(header) else { throw Problem.format }
        var seen = Set(rotation.history.map(\.id))
        var additions: [Reading] = []
        let cal = Day.calendar
        for (index,line) in lines.dropFirst().enumerated() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let failure = Problem.row(index + 2)
            guard fields.count == 4, fields[0].count == 10, fields[1].count <= 32, fields[2].count <= 12,
                  let c = Check.find(fields[1]), fields[3] == c.unit,
                  let value = fields[2].decimalValue, c.validate(value) else { throw failure }
            let parts = fields[0].split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, (1900...9999).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]),
                  let date = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
                  Day(date).iso == fields[0], Day(date) <= today else { throw failure }
            let result = Reading(test: c.id, day: Day(date), value: value)
            if seen.insert(result.id).inserted { additions.append(result) }
        }
        guard !additions.isEmpty else { throw Problem.empty }
        return additions
    }
}

private struct CSVDocument: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    let text: String
    init(_ text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let body = String(data: data, encoding: .utf8)
        else { throw PortableLog.Problem.format }
        text = body
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct PortabilityView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var document: CSVDocument?
    @State private var filename = ""
    @State private var exporting = false
    @State private var importing = false
    @State private var additions: [Reading] = []
    @State private var confirm = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Button("Export check-ins") {
                    document = CSVDocument(PortableLog.checks(store.data.rotation))
                    filename = "fitness-five-checks"
                    exporting = true
                }.disabled(store.data.rotation.history.isEmpty)
                Button("Export workout totals") {
                    document = CSVDocument(PortableLog.workouts(store.data.sessions))
                    filename = "fitness-five-workouts"
                    exporting = true
                }.disabled(store.data.sessions.isEmpty)
            } header: { Text("Save a CSV file") }
            footer: {
                Text("Choose where to save your copy. It can contain private results. Files exclude Apple Health readings, listening history, keys and audio.")
            }
            Section {
                Button("Choose check-in CSV") { importing = true }
            } header: { Text("Bring your results with you") }
            footer: {
                Text("Use the check-in file from the app or web edition. Existing results take priority. Importing won’t turn on tests or reminders.")
            }
            if let message { Section { Text(message) } }
        }
        .navigationTitle("Export & import").navigationBarTitleDisplayMode(.inline).paperList()
        .fileExporter(isPresented: $exporting, document: document, contentType: .commaSeparatedText, defaultFilename: filename) { result in
            do { _ = try result.get(); message = "Copy saved." }
            catch { message = "Couldn’t save this file. Choose a different location." }
            document = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let bytes = try handle.read(upToCount: PortableLog.limit) ?? Data()
                additions = try PortableLog.preview(bytes, rotation: store.data.rotation, today: store.day)
                confirm = true
            } catch let problem as PortableLog.Problem { message = problem.localizedDescription }
            catch { message = "Couldn’t open this file." }
        }
        .alert("Import \(additions.count) new results?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) { additions = [] }
            Button("Import") {
                if store.changeRotation({ r in
                    var seen = Set(r.history.map(\.id))
                    for reading in additions where seen.insert(reading.id).inserted { r.history.append(reading) }
                }) { message = "Imported \(additions.count) results." }
                additions = []
            }
        } message: { Text("These check-ins will appear in your history and update retest dates. Existing readings are kept.") }
    }
}
