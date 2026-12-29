import ActivityKit
import Foundation

struct ListeningActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var label: String
        var latest: String
        var running: Bool
    }
    var started: Date
    var direction: String
}
