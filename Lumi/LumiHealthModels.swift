import Foundation

/// One short note left for a specific calendar day. The key is the local
/// yyyy-MM-dd string so a day boundary (and a time-zone change) does not make
/// yesterday's note look like today's.
struct LumiDailyNote: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var dayKey: String
    var text: String
    var createdAt: Date = Date()
    var syncID: String? = nil
}

struct LumiSleepRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var bedtime: Date = Date()
    var wakeTime: Date = Date()
    var quality: Int = 3
    var note: String = ""
    /// Optional stages from a watch / band. Optional keeps older saved records
    /// and old backups decodable: a missing key simply means "not recorded".
    var deepMinutes: Int? = nil
    var lightMinutes: Int? = nil
    var remMinutes: Int? = nil
    var awakeMinutes: Int? = nil
    var wakeCount: Int? = nil
    var awakePeriods: String? = nil
    var syncID: String? = nil

    var durationMinutes: Int {
        max(0, Int(wakeTime.timeIntervalSince(bedtime) / 60.0))
    }

    var durationHours: Double {
        Double(durationMinutes) / 60.0
    }

    var dayKey: String {
        LumiLogic.dateKey(wakeTime)
    }

    var stageMinutes: Int {
        (deepMinutes ?? 0) + (lightMinutes ?? 0) + (remMinutes ?? 0) + (awakeMinutes ?? 0)
    }

    var hasStages: Bool {
        stageMinutes > 0
    }

    /// Mirrors the shared Android / Windows score: duration, deep and REM
    /// proportions, subjective quality and awake time. It is a local
    /// reference score, not a medical measurement, and needs stage data.
    var sleepScore: Int? {
        let total = durationMinutes
        guard total > 0 else { return nil }
        let deep = Double(deepMinutes ?? 0)
        let light = Double(lightMinutes ?? 0)
        let rem = Double(remMinutes ?? 0)
        let awake = Double(awakeMinutes ?? 0)
        guard deep + light + rem > 0 else { return nil }
        let hours = Double(total) / 60.0
        let durationScore = max(0, 1 - abs(hours - 8) / 4)
        let deepScore = min(1, (deep / Double(total)) / 0.2)
        let remScore = min(1, (rem / Double(total)) / 0.22)
        let qualityValue = Double(max(1, min(5, quality)))
        var score = 35 * durationScore + 30 * deepScore + 20 * remScore + 15 * ((qualityValue - 1) / 4)
        score -= min(10, (awake / Double(total)) * 100)
        return Int(max(0, min(100, score)).rounded())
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
    var syncID: String? = nil

    var percentage: Double {
        guard fullScore > 0 else { return 0 }
        return min(100, max(0, score / fullScore * 100))
    }
}
