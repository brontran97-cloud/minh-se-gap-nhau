import Foundation
import WidgetKit

enum WidgetSnapshotStore {
    static let appGroupIdentifier = "group.vn.brontran.minhsegapnhau"
    static let reunionDateKey = "reunionDate"

    /// Call only after the backend confirms the shared reunion plan.
    static func saveConfirmedReunionDate(_ date: Date) {
        guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return }
        defaults.set(date, forKey: reunionDateKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func clearReunionDate() {
        guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return }
        defaults.removeObject(forKey: reunionDateKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
