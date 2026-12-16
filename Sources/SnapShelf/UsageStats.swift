import Foundation
import SwiftUI

enum UsageEvent: String, CaseIterable {
    case imageAdded = "image_added"
    case imageDragged = "image_dragged"
    case imageCopied = "image_copied"
    case imageExported = "image_exported"
}

/// Count actions. Each request has a fresh ID so it cannot link a person's actions together.
final class UsageStats: ObservableObject {
    private let defaults: UserDefaults
    private let token: String?
    private let endpoint: URL?
    private let session: URLSession
    private static let consentKey = "shareUsageCounts.v1"
    @Published private(set) var enabled: Bool
    var available: Bool { token != nil && endpoint != nil }

    init(defaults: UserDefaults = .standard, info: [String: Any] = Bundle.main.infoDictionary ?? [:],
         session: URLSession = URLSession(configuration: .ephemeral)) {
        self.defaults = defaults
        self.session = session
        let value = info["StillUsageToken"] as? String ?? ""
        token = value.hasPrefix("phc_") && value.count > 4 ? value : nil
        switch info["StillUsageRegion"] as? String {
        case "US": endpoint = URL(string: "https://us.i.posthog.com/i/v0/e/")
        case "EU": endpoint = URL(string: "https://eu.i.posthog.com/i/v0/e/")
        default: endpoint = nil
        }
        enabled = defaults.bool(forKey: Self.consentKey)
    }

    func setEnabled(_ value: Bool) {
        enabled = available && value
        defaults.set(enabled, forKey: Self.consentKey)
    }

    func record(_ event: UsageEvent) {
        guard let request = request(for: event) else { return }
        session.dataTask(with: request).resume()
    }

    func request(for event: UsageEvent) -> URLRequest? {
        guard enabled, let token, let endpoint else { return nil }
        let properties: [String: Any] = ["distinct_id": UUID().uuidString, "$process_person_profile": false, "$geoip_disable": true]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["api_key": token, "event": event.rawValue, "properties": properties])
        return request
    }
}

struct UsageConsent: View {
    @ObservedObject var usage: UsageStats
    var compact = false
    @State private var showInfo = false
    private let detail = "Usage counts help improve Still. We count captures, copies, drags and exports. We never receive screenshots, text or details of private captures."
    var body: some View {
        if compact {
            HStack(spacing: 6) {
                Toggle("Share usage counts", isOn: Binding(get: { usage.enabled }, set: usage.setEnabled))
                    .toggleStyle(.checkbox)
                Button { showInfo.toggle() } label: {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("What gets shared?")
                .help(detail)
                .popover(isPresented: $showInfo) {
                    Text(detail).fixedSize(horizontal: false, vertical: true)
                        .padding(16).frame(width: 268)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Help improve Still", isOn: Binding(get: { usage.enabled }, set: usage.setEnabled))
                    .toggleStyle(.switch).controlSize(.small)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
