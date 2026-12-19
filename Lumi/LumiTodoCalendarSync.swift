import EventKit
import Foundation
import UIKit

/// Mirrors dated, unfinished Lumi to-dos into one dedicated Apple Calendar.
/// The calendar and every event in it belong to Lumi; other calendars are
/// never read or modified. Completion / deletion / clearing the due date
/// removes the mirrored event, and every event gets Apple Calendar alerts at
/// ten minutes before and at the due time.
enum LumiTodoCalendarSync {
    static let calendarTitle = "拾光 Lumi · 待办"
    private static let calendarIDKey = "LumiTodoCalendarIdentifierV1"
    private static let linksKey = "LumiTodoCalendarLinksV1"
    private static let store = EKEventStore()

    struct Outcome {
        let synced: Int
        let removed: Int
    }

    static var hasFullAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Requests full event access only at the moment the person turns the
    /// feature on. The app never prompts for calendar access at launch.
    static func requestAccess() async -> Bool {
        if hasFullAccess { return true }
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else { return false }
        do {
            return try await store.requestFullAccessToEvents()
        } catch {
            return false
        }
    }

    private static func loadLinks() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: linksKey) as? [String: String] ?? [:]
    }

    private static func saveLinks(_ links: [String: String]) {
        UserDefaults.standard.set(links, forKey: linksKey)
    }

    private static func destinationCalendar(createIfNeeded: Bool) throws -> EKCalendar? {
        let defaults = UserDefaults.standard
        if let identifier = defaults.string(forKey: calendarIDKey),
           let existing = store.calendar(withIdentifier: identifier),
           existing.allowsContentModifications {
            return existing
        }
        if let existing = store.calendars(for: .event).first(where: {
            $0.title == calendarTitle && $0.allowsContentModifications
        }) {
            defaults.set(existing.calendarIdentifier, forKey: calendarIDKey)
            return existing
        }
        guard createIfNeeded else { return nil }
        let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
            ?? store.sources.first
        guard let source else { return nil }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.source = source
        calendar.title = calendarTitle
        calendar.cgColor = UIColor(red: 0.86, green: 0.39, blue: 0.51, alpha: 1).cgColor
        try store.saveCalendar(calendar, commit: true)
        defaults.set(calendar.calendarIdentifier, forKey: calendarIDKey)
        return calendar
    }

    private static func eventNotes(for todo: LumiTodo) -> String {
        let footer = "来自拾光 Lumi 的待办"
        let note = todo.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? footer : note + "\n\n" + footer
    }

    private static func eventTitle(for todo: LumiTodo) -> String {
        todo.priority > 0 ? L10n("重要") + " · " + todo.title : todo.title
    }

    private static func matchingEvent(for todo: LumiTodo, in calendar: EKCalendar) -> EKEvent? {
        guard let due = todo.dueDate else { return nil }
        let predicate = store.predicateForEvents(
            withStart: due.addingTimeInterval(-2),
            end: due.addingTimeInterval(2),
            calendars: [calendar]
        )
        return store.events(matching: predicate).first {
            $0.title == eventTitle(for: todo) && abs($0.startDate.timeIntervalSince(due)) < 1
        }
    }

    private static func alarms() -> [EKAlarm] {
        // The iPhone Calendar notification gives two clear nudges: ten minutes
        // before, then exactly at the due time. Relative alarms follow the
        // event automatically when the app changes its due date.
        [EKAlarm(relativeOffset: -10 * 60), EKAlarm(relativeOffset: 0)]
    }

    @discardableResult
    static func sync(todos: [LumiTodo]) -> Outcome? {
        guard hasFullAccess, let calendar = try? destinationCalendar(createIfNeeded: true) else { return nil }
        var links = loadLinks()
        let active = todos.filter { !$0.isCompleted && $0.dueDate != nil }
        let activeIDs = Set(active.map(\.id.uuidString))
        var removed = 0
        for (identifier, eventIdentifier) in links where !activeIDs.contains(identifier) {
            if let event = store.event(withIdentifier: eventIdentifier),
               event.calendar.calendarIdentifier == calendar.calendarIdentifier {
                do {
                    try store.remove(event, span: .thisEvent, commit: true)
                    removed += 1
                } catch {
                    // Keep the link if removal failed so the next sync retries.
                    continue
                }
            }
            links.removeValue(forKey: identifier)
        }

        var synced = 0
        for todo in active {
            guard let due = todo.dueDate else { continue }
            let identifier = todo.id.uuidString
            var event: EKEvent?
            if let eventIdentifier = links[identifier],
               let stored = store.event(withIdentifier: eventIdentifier),
               stored.calendar.calendarIdentifier == calendar.calendarIdentifier {
                event = stored
            }
            if event == nil {
                // Recover from a lost local link without creating duplicates in
                // the dedicated Lumi calendar.
                event = matchingEvent(for: todo, in: calendar)
            }
            let isNew = event == nil
            let target = event ?? EKEvent(eventStore: store)
            target.calendar = calendar
            target.title = eventTitle(for: todo)
            target.notes = eventNotes(for: todo)
            target.startDate = due
            target.endDate = due.addingTimeInterval(30 * 60)
            target.isAllDay = false
            if isNew || (target.alarms?.isEmpty ?? true) {
                target.alarms = alarms()
            }
            do {
                try store.save(target, span: .thisEvent, commit: true)
                if let savedID = target.eventIdentifier { links[identifier] = savedID }
                synced += 1
            } catch {
                // Leave the previous mapping intact; the next edit or launch
                // retries this one without failing the others in the batch.
                continue
            }
        }
        saveLinks(links)
        return Outcome(synced: synced, removed: removed)
    }

    /// Turning the feature off must also take away the Apple Calendar alerts
    /// it created. Only events inside the dedicated Lumi calendar are touched.
    @discardableResult
    static func removeAll() -> Bool {
        let defaults = UserDefaults.standard
        guard hasFullAccess else { return false }
        guard let calendar = try? destinationCalendar(createIfNeeded: false) else {
            saveLinks([:])
            defaults.removeObject(forKey: calendarIDKey)
            return true
        }
        let start = Date(timeIntervalSince1970: 0)
        let end = Date(timeIntervalSince1970: 4_102_444_800)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        for event in store.events(matching: predicate) {
            try? store.remove(event, span: .thisEvent, commit: true)
        }
        saveLinks([:])
        // Leave the now-empty calendar (not the events) so re-enabling does
        // not lose its color/source choice. No other calendar is touched.
        return true
    }
}
