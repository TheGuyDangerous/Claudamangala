import Foundation

struct PipelineConfig: Decodable {
    /// The Vercel refresh endpoint, e.g. https://claudamangala.sannnidhya.in/api/refresh
    let refreshEndpoint: String
    /// Shared secret sent as `Authorization: Bearer <secret>` (the CRON_SECRET).
    let dispatchSecret: String
}

enum PipelineTriggerError: LocalizedError {
    case configMissing
    case invalidAccount
    case dispatchFailed(String)
    case timedOut
    case refreshFailed(String)

    var errorDescription: String? {
        switch self {
        case .configMissing:
            return "Pipeline config missing — add PipelineConfig.plist to the app bundle."
        case .invalidAccount:
            return "This account has no document id."
        case .dispatchFailed(let detail):
            return "Could not start refresh (\(detail))."
        case .timedOut:
            return "Refresh is taking longer than expected — check the pipeline."
        case .refreshFailed(let detail):
            return "Refresh failed (\(detail))."
        }
    }
}

struct PipelineTriggerService {
    let session: FirebaseSession
    let firestore: FirestoreRESTService
    let ownerUid: String

    func triggerRefresh(accountId: String) async throws {
        let config = try await PipelineConfigLoader.load(firestore: firestore)
        let baseline = try await firestore.fetchRefreshSnapshot(accountId: accountId)

        try await triggerRemoteRefresh(config: config, accountId: accountId)
        try await waitForFirestoreRefresh(accountId: accountId, baseline: baseline)
    }

    private func triggerRemoteRefresh(config: PipelineConfig, accountId: String) async throws {
        guard var components = URLComponents(string: config.refreshEndpoint) else {
            throw PipelineTriggerError.dispatchFailed("invalid endpoint")
        }
        components.queryItems = [
            URLQueryItem(name: "account_id", value: accountId),
            URLQueryItem(name: "owner_uid", value: ownerUid),
            URLQueryItem(name: "force", value: "true"),
        ]
        guard let url = components.url else {
            throw PipelineTriggerError.dispatchFailed("invalid endpoint")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(config.dispatchSecret)", forHTTPHeaderField: "Authorization")
        request.setValue("Claudamangala/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PipelineTriggerError.dispatchFailed("no response")
        }
        // The endpoint refreshes synchronously: 2xx means Firestore is updated.
        guard (200 ... 299).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
                ?? "HTTP \(http.statusCode)"
            throw PipelineTriggerError.dispatchFailed(detail)
        }
    }

    private func waitForFirestoreRefresh(
        accountId: String,
        baseline: AccountRefreshSnapshot
    ) async throws {
        let deadline = Date().addingTimeInterval(90)

        while Date() < deadline {
            try await Task.sleep(for: .seconds(1.5))

            let current = try await firestore.fetchRefreshSnapshot(accountId: accountId)
            guard refreshDetected(current: current, baseline: baseline) else { continue }

            switch current.lastRefreshStatus {
            case "success", "skipped":
                return
            case "failed":
                let account = try await firestore.fetchAccount(id: accountId)
                throw PipelineTriggerError.refreshFailed(account.lastError ?? "unknown error")
            default:
                continue
            }
        }

        throw PipelineTriggerError.timedOut
    }

    private func refreshDetected(current: AccountRefreshSnapshot, baseline: AccountRefreshSnapshot) -> Bool {
        current.lastRefreshStatus != baseline.lastRefreshStatus
            || current.expiresAt != baseline.expiresAt
            || current.lastRefreshedAtRaw != baseline.lastRefreshedAtRaw
            || current.updatedAtRaw != baseline.updatedAtRaw
    }
}
