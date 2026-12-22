import Foundation

/// One short note left for a specific calendar day. The key is the local
/// yyyy-MM-dd string so a day boundary (and a time-zone change) does not make
/// yesterday's note look like today's.
struct LumiDailyNote: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var dayKey: String
    var text: String
    var createdAt: Date = Date()
}

struct LumiSleepRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var bedtime: Date = Date()
    var wakeTime: Date = Date()
    var quality: Int = 3
    var note: String = ""

    var durationMinutes: Int {
        max(0, Int(wakeTime.timeIntervalSince(bedtime) / 60.0))
    }

    var durationHours: Double {
        Double(durationMinutes) / 60.0
    }

    var dayKey: String {
        LumiLogic.dateKey(wakeTime)
    }
}

struct LumiGradeRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var date: Date = Date()
    var subject: String = ""
    var title: String = ""
    var score: Double = 0
    var fullScore: Double = 100
    var note: String = ""

    var percentage: Double {
        guard fullScore > 0 else { return 0 }
        return min(100, max(0, score / fullScore * 100))
    }
}
