import Foundation

/// Where the app keeps what its share sheet needs as well: the frames, their PINs, the photos on their way. All of it lies in the
/// app group. An app that was signed without the group, by hand for example, keeps it in places of its own and works as well, only
/// without the share sheet.
enum Places {
    /// nil: this app was signed without it.
    static let group: String? = {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) != nil else { return nil }
        return name
    }()

    static let defaults: UserDefaults = group.flatMap { UserDefaults(suiteName: $0) } ?? .standard

    static let folder: URL = group.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        ?? .applicationSupportDirectory
}
