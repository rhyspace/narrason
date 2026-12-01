import Foundation
import NarrasonTerminalCore
import NarrasonLocalSettings
import NarrasonLibraryCore

actor LocalRunLogStore {
    static let shared = LocalRunLogStore()
    private let deviceID: UUID
    init() {
        let defaults = UserDefaults.standard
        deviceID = defaults.string(forKey: "NarrasonLocal.runLogs.deviceID").flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(deviceID.uuidString, forKey: "NarrasonLocal.runLogs.deviceID")
    }
    func append(_ record: TerminalConfigurationValue, context: LibraryContext) {
        try? LibraryRunLogs(context: context, deviceID: deviceID).append(record)
    }
    func flush() {
        guard let context = try? LibrarySelection.current() else { return }
        try? LibraryRunLogs(context: context, deviceID: deviceID).flush()
    }
}
