import AppKit
import Foundation
import Security
import SwiftUI

// MARK: - Constants

private let creditsURL = URL(string: "https://openrouter.ai/api/v1/credits")!
private let dashboardURL = URL(string: "https://openrouter.ai/")!

// MARK: - Keychain

/// Minimal Keychain helper: one generic-password item holding the API key.
enum Keychain {
    private static let service = "com.zerrtika.openrouter-credits"
    private static let account = "openrouter-api-key"

    private static var baseQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
    }

    static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else { return nil }
        return key
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        var query = baseQuery
        query[kSecValueData] = Data(key.utf8)
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let added = SecItemAdd(query as CFDictionary, nil)
        if added == errSecSuccess { return true }
        guard added == errSecDuplicateItem else { return false }

        // Already stored: replace the data in place.
        let attributes: [CFString: Any] = [kSecValueData: Data(key.utf8)]
        return SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary) == errSecSuccess
    }

    @discardableResult
    static func delete() -> Bool {
        let status = SecItemDelete(baseQuery as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

// MARK: - API types

private struct CreditsResponse: Decodable {
    let data: Credits
}

private struct Credits: Decodable {
    let totalCredits: Double
    let totalUsage: Double

    enum CodingKeys: String, CodingKey {
        case totalCredits = "total_credits"
        case totalUsage = "total_usage"
    }
}

private enum APIError: LocalizedError {
    case unauthorized
    case badStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Unauthorized (401/403). Check the API key — a management key may be required."
        case .badStatus(let code):
            return "OpenRouter returned HTTP \(code)."
        case .invalidResponse:
            return "Unexpected response from OpenRouter."
        }
    }
}

// MARK: - Model

@MainActor
final class CreditsModel: ObservableObject {
    private static let intervalKey = "refreshIntervalMinutes"
    private static let currency: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.locale = Locale(identifier: "en_US_POSIX") // always "$", not a localized symbol
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    /// Persisted in UserDefaults; changing it re-schedules the timer via didSet.
    @Published var refreshInterval: Int {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: Self.intervalKey)
            scheduleTimer()
        }
    }

    @Published private(set) var remaining: Double?
    @Published private(set) var used: Double?
    @Published private(set) var total: Double?
    @Published private(set) var status = "No key set"
    @Published private(set) var errorDetail: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false

    private var timer: Timer?

    init() {
        let saved = UserDefaults.standard.integer(forKey: Self.intervalKey)
        refreshInterval = [1, 5, 30].contains(saved) ? saved : 5
        Task { @MainActor in await refresh() }
    }

    // MARK: Formatting

    var menuTitle: String {
        guard let remaining else { return status }
        return Self.currency.string(from: NSNumber(value: remaining)) ?? String(format: "$%.2f", remaining)
    }

    var remainingText: String { menuTitle }

    var usedText: String {
        guard let used else { return "—" }
        return Self.currency.string(from: NSNumber(value: used)) ?? String(format: "$%.2f", used)
    }

    var totalText: String {
        guard let total else { return "—" }
        return Self.currency.string(from: NSNumber(value: total)) ?? String(format: "$%.2f", total)
    }

    var updatedText: String? {
        guard let lastUpdated else { return nil }
        return "Updated \(DateFormatter.localizedString(from: lastUpdated, dateStyle: .short, timeStyle: .short))"
    }

    // MARK: Timer

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(refreshInterval * 60),
                                     repeats: true) { _ in
            // The timer block is @Sendable: hop to the main actor to touch the model.
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    // MARK: Fetching

    /// Ignores overlapping refreshes. The API key is never logged or printed.
    func refresh() async {
        guard !isRefreshing else { return }

        guard let key = Keychain.load(), !key.isEmpty else {
            clearCredits()
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            var request = URLRequest(url: creditsURL, timeoutInterval: 15)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }

            switch http.statusCode {
            case 200:
                let credits = try JSONDecoder().decode(CreditsResponse.self, from: data).data
                total = credits.totalCredits
                used = credits.totalUsage
                remaining = credits.totalCredits - credits.totalUsage
                status = "Updated"
                errorDetail = nil
                lastUpdated = Date()
            case 401, 403:
                clearValues()
                status = "Unauthorized"
                errorDetail = "Check the API key — a management key may be required."
            default:
                clearValues()
                status = "HTTP \(http.statusCode)"
                errorDetail = APIError.badStatus(http.statusCode).errorDescription
            }
        } catch let error as URLError {
            clearValues()
            status = "Offline"
            errorDetail = error.localizedDescription
        } catch {
            clearValues()
            status = "Error"
            errorDetail = error.localizedDescription
        }
    }

    func clearCredits() {
        clearValues()
        status = "No key set"
        errorDetail = nil
    }

    private func clearValues() {
        remaining = nil
        used = nil
        total = nil
        lastUpdated = nil
    }
}

// MARK: - Menu

struct CreditsMenu: View {
    @ObservedObject var model: CreditsModel

    var body: some View {
        if model.remaining != nil {
            Text(model.remainingText)
                .font(.headline)
            Text("Used \(model.usedText) of \(model.totalText)")
                .font(.caption)
        } else {
            Text(model.status)
                .font(.headline)
        }

        if let detail = model.errorDetail {
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let updated = model.updatedText {
            Text(updated)
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Divider()

        Button("Refresh now") {
            Task { await model.refresh() }
        }
        .disabled(model.isRefreshing)

        Link("Open Dashboard", destination: dashboardURL)

        Picker("Refresh interval", selection: $model.refreshInterval) {
            Text("1 min").tag(1)
            Text("5 min").tag(5)
            Text("30 min").tag(30)
        }

        Divider()

        SettingsLink { Text("Settings…") }
        Button("Quit") { NSApplication.shared.terminate(nil) }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var model: CreditsModel
    @State private var keyInput = ""
    @State private var hasKey = Keychain.load() != nil
    @State private var message = ""

    var body: some View {
        Form {
            Section("OpenRouter API key") {
                SecureField("API key", text: $keyInput)
                HStack {
                    Button("Save Key") { saveKey() }
                    if hasKey {
                        Button("Remove Key", role: .destructive) { removeKey() }
                    }
                }
                if !message.isEmpty {
                    Text(message).font(.caption)
                }
                Text("A management key may be required to read credits. The key stays in the macOS Keychain and is only sent to OpenRouter — it is never logged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Refresh") {
                Picker("Refresh interval", selection: $model.refreshInterval) {
                    Text("1 min").tag(1)
                    Text("5 min").tag(5)
                    Text("30 min").tag(30)
                }
                Text("Saved in UserDefaults and applied immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func saveKey() {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            message = "Enter a key first."
            return
        }
        guard Keychain.save(key) else {
            message = "Keychain save failed."
            return
        }
        keyInput = ""
        hasKey = true
        message = "Key saved to the Keychain."
        Task { await model.refresh() }
    }

    private func removeKey() {
        guard Keychain.delete() else {
            message = "Keychain delete failed."
            return
        }
        hasKey = false
        message = "Key removed."
        model.clearCredits()
    }
}

// MARK: - App

@main
struct OpenRouterCreditsApp: App {
    @StateObject private var model = CreditsModel()

    var body: some Scene {
        MenuBarExtra {
            CreditsMenu(model: model)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.isRefreshing ? "arrow.triangle.2.circlepath" : "creditcard")
                Text(model.menuTitle)
            }
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(model: model)
        }
    }
}
