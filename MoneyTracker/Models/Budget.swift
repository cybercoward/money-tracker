import Foundation
import SwiftData

/// Monthly spending limit for one expense category.
///
/// `notified80` / `notified100` make alerts fire at most once per threshold per month.
@Model
final class Budget {
    var id: UUID = UUID()
    var limit: Decimal = 0
    var year: Int = 2000
    var month: Int = 1
    var notified80: Bool = false
    var notified100: Bool = false
    var createdAt: Date = Date()

    var category: Category?

    init(category: Category?, limit: Decimal, year: Int, month: Int) {
        self.id = UUID()
        self.category = category
        self.limit = limit
        self.year = year
        self.month = month
        self.notified80 = false
        self.notified100 = false
        self.createdAt = Date()
    }

    /// Resets alert flags; call when the limit is edited so alerts can fire again.
    func resetNotifications() {
        notified80 = false
        notified100 = false
    }
}
