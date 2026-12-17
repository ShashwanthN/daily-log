import Foundation
import Testing
@testable import DailyLog

@Suite("Daily Log baseline")
struct DailyLogTests {
    @Test("API date formatting is ISO yyyy-MM-dd")
    func apiDateFormatting() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))!
        #expect(DayFormat.api.string(from: date) == "2026-12-16")
    }

    @Test("Time formatting is HH:mm")
    func timeFormatting() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 15, minute: 4))!
        #expect(DayFormat.time.string(from: date) == "15:04")
    }

    @Test("TaskStatus round-trips raw values and falls back to Not Started")
    func taskStatusParsing() {
        #expect(TaskStatus(raw: "Completed") == .completed)
        #expect(TaskStatus(raw: "In Progress") == .inProgress)
        #expect(TaskStatus(raw: "Unknown") == .notStarted)
        #expect(TaskStatus.allCases.map(\.rawValue).contains("Blocked"))
    }
}
