import Foundation
import Sparkle

@MainActor
final class UpdaterController {
    private let updaterController: SPUStandardUpdaterController?

    init() {
        guard Self.hasValidSparkleConfiguration else {
            updaterController = nil
            return
        }

        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }

    var canCheckForUpdates: Bool {
        updaterController?.updater.canCheckForUpdates ?? false
    }

    func checkForUpdates() {
        updaterController?.checkForUpdates(nil)
    }

    private static var hasValidSparkleConfiguration: Bool {
        guard
            let feedURLString = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            URL(string: feedURLString) != nil,
            let publicKey = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        else {
            return false
        }

        return !publicKey.isEmpty && !publicKey.contains("$(")
    }
}
