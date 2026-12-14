import Foundation
import SwiftData

/// Selects the CloudKit database for the optional iCloud module.
///
/// ⚠️ OPTIONAL MODULE. The rest of the app never talks to the network. When this returns
/// anything but `.none`, SwiftData mirrors the (file-protected) store to the user's PRIVATE
/// iCloud database, which sends the financial data to Apple's servers.
/// Requirements: iCloud + CloudKit capability, container `containerIdentifier`, and Push
/// Notifications / Background Modes → Remote notifications (see the setup guide).
enum CloudSyncConfiguration {
    static let containerIdentifier = "iCloud.com.william.MoneyTracker"

    static func database(enabled: Bool) -> ModelConfiguration.CloudKitDatabase {
        enabled ? .private(containerIdentifier) : .none
    }
}
