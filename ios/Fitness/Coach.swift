import Foundation
import Security

/// The provider may only describe a training preference. It cannot supply
/// exercise instructions, persist changes, or lift a local recovery restriction.
struct RequestEdit: Decodable, Equatable {
    let kind: String?
    let minutes: Int?
    let activity: String?
    let sore: Bool?

    enum Issue: String, LocalizedError {
        case unknown = "Try naming an activity or a time, such as a 20 minute walk."
        case unavailable = "That session doesn’t fit today’s time, equipment or recovery limits. Try an easier option."
        case noKey = "Add your own DeepSeek API key first, or use the free controls."
        case storage = "Couldn’t update your key in the device Keychain."
        case refused = "The provider didn’t accept this key. Check your API account."
        case balance = "The provider reports insufficient credit. The free planner still works."
        case busy = "The provider is unavailable. Try again later or use the free controls."
        var errorDescription: String? { rawValue }
    }

    /// Enforce current limits again on Apply, including any new HealthKit data.
    func preview(_ journal: Journal, day: Day, library: Library = .shared) throws -> Planner {
        var copy = journal
        guard kind != nil || minutes != nil || activity != nil || sore == true else { throw Issue.unknown }
        var picks = journal.choices(on: day)
        if let n = minutes {
            guard 10...180 ~= n else { throw Issue.unavailable }
            picks.minutes = n
        }
        if sore == true { picks.sore = true }
        picks.pinned = kind
        if let activity {
            guard ["row", "ride", "run", "walk"].contains(activity) else { throw Issue.unknown }
            picks.activity = activity
            if picks.pinned == nil { picks.pinned = activity == "walk" ? "walk" : "zone2" }
        }
        copy.choices = picks
        let plan = Planner(copy, day: day, library: library)
        if let k = picks.pinned, plan.selected.id != k { throw Issue.unavailable }
        if let a = activity, plan.activity != a { throw Issue.unavailable }
        return plan
    }

    /// Small, deterministic shortcuts. Questions and negation are left to
    /// the manual controls instead of guessing that someone wants a change.
    static func local(_ text: String) throws -> RequestEdit {
        let t = text.lowercased()
        let words = Set(t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        func has(_ terms: String...) -> Bool { !words.isDisjoint(with: terms) }
        guard !t.contains("?"), !has("why","how","what","no","not","avoid","without","don","can","never") else {
            throw Issue.unknown
        }
        let numbers = t.split(whereSeparator: { !$0.isNumber })
        if numbers.count > 1 { throw Issue.unknown }
        let minutes = numbers.first.flatMap { Int($0) }
        let activity: String? = has("walk","walking","stroll") ? "walk" :
            has("run","running","jog") ? "run" : has("row","rowing") ? "row" :
            has("cycle","ride","bike","cycling") ? "ride" : nil
        var kind: String?
        if has("rest","off") { kind = "rest" }
        else if has("mobility","stretch","flexibility","stretching","gentle") { kind = "unwind" }
        else if has("power","jumps","explosive") { kind = "power_strength_a" }
        else if has("strength","chair","lifting","lift") { kind = "chair" }
        else if has("intervals","sprints") { kind = "intervals" }
        else if has("cardio") { kind = "walk" }
        let sore = has("sore","tired","aching") && has("legs","knees")
        return RequestEdit(kind: kind, minutes: minutes, activity: activity, sore: sore)
    }
}

/// A personal key is never part of the journal, source, app settings, logs or exports.
enum PersonalKey {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "FitnessFive") + (Installation.testing ? ".test.coach" : ".coach"),
        kSecAttrAccount as String: "DeepSeek"
    ]
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ input: String) throws {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (12...512).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw RequestEdit.Issue.refused
        }
        let values: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw RequestEdit.Issue.storage }
    }
    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw RequestEdit.Issue.storage }
    }
}

/// No redirect can move a key or a prompt to a different host.
final class Coach: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static let instructions = """
        Parse a request for today's home exercise. Return only a single JSON object with fields
        kind (one of walk, chair, unwind, power_strength_a, power_strength_b, strength_c, mobility_30, long_run, intervals, zone2, rest),
        minutes (integer 10 to 180), activity (walk, run, row or ride), sore (true only for sore legs).
        Use null for unspecified fields. chair is gentle home strength, unwind is short seated mobility,
        mobility_30 is longer, zone2 is for easy machine cardio or running. A time limit alone sets only minutes.
        Avoid guesses. For a question, medical request or unrelated text, return {}.
        Sample input "I'd like a short walk, twenty minutes" means
        {"kind":"walk","activity":"walk","minutes":20,"sore":null}.
        """

    static func request(_ input: String, key: String) throws -> URLRequest {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...500).contains(prompt.count) else { throw RequestEdit.Issue.unknown }
        var req = URLRequest(url: URL(string: "https://api.deepseek.com/chat/completions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": "deepseek-flash", "max_tokens": 160, "stream": false,
            "thinking": ["type": "disabled"], "response_format": ["type": "json_object"],
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": prompt]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    static func parse(_ data: Data, status: Int) throws -> RequestEdit {
        switch status {
        case 401, 403: throw RequestEdit.Issue.refused
        case 402: throw RequestEdit.Issue.balance
        case 200: break
        default: throw RequestEdit.Issue.busy
        }
        struct Response: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        let decoder = JSONDecoder()
        guard data.count <= 64 * 1024,
              let answer = try? decoder.decode(Response.self, from: data).choices.first?.message.content,
              let edit = try? decoder.decode(RequestEdit.self, from: Data(answer.utf8)) else {
            throw RequestEdit.Issue.unknown
        }
        return edit
    }

    static func interpret(_ text: String) async throws -> RequestEdit {
        guard let key = PersonalKey.read() else { throw RequestEdit.Issue.noKey }
        return try await perform(text, key: key)
    }

    /// The app uses an ephemeral session. Tests install an in-memory URL
    /// protocol on a separate configuration so no request can leave the test.
    static func perform(_ text: String, key: String, configuration config: URLSessionConfiguration = .ephemeral) async throws -> RequestEdit {
        let req = try request(text, key: key)
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: Coach(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (body, response) = try await session.data(for: req)
            return try parse(body, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let issue as RequestEdit.Issue { throw issue }
        catch { throw RequestEdit.Issue.busy }
    }
}
