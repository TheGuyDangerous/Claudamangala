import Foundation

enum PipelineConfigLoader {
    static func load(firestore: FirestoreRESTService? = nil) async throws -> PipelineConfig {
        if let bundled = loadFromBundle() {
            return bundled
        }
        if let firestore {
            return try await firestore.fetchPipelineConfig()
        }
        throw PipelineTriggerError.configMissing
    }

    private static func loadFromBundle() -> PipelineConfig? {
        guard let url = Bundle.main.url(forResource: "PipelineConfig", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }

        guard
            let refreshEndpoint = plist["refreshEndpoint"] as? String,
            let dispatchSecret = plist["dispatchSecret"] as? String
        else { return nil }

        return PipelineConfig(
            refreshEndpoint: refreshEndpoint,
            dispatchSecret: dispatchSecret
        )
    }
}
