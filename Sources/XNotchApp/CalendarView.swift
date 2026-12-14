import SwiftUI
@preconcurrency import EventKit

struct CalendarView: View {
    @EnvironmentObject private var eventKit: EventKitController

    var body: some View {
        Form {
            Section("Upcoming events") {
                Text(eventKit.calendarStatus)
                    .foregroundStyle(.secondary)
                if eventKit.calendarHasFullAccess {
                    Button("Refresh events", systemImage: "arrow.clockwise") {
                        eventKit.refreshEvents()
                    }
                    ForEach(eventKit.events) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.title).font(.body.weight(.medium))
                            Text(event.start.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(event.calendarTitle)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 3)
                    }
                } else {
                    Button("Enable Calendar Access", systemImage: "calendar.badge.plus") {
                        eventKit.requestCalendarAccess()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            Section("Reminders · read-only") {
                Text(eventKit.reminderStatus)
                    .foregroundStyle(.secondary)
                if eventKit.remindersHaveFullAccess {
                    Button("Refresh reminders", systemImage: "arrow.clockwise") {
                        eventKit.refreshReminders()
                    }
                    ForEach(eventKit.reminders) { reminder in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.title).font(.body.weight(.medium))
                            Text(reminder.dueDate?.formatted(date: .abbreviated, time: .shortened) ?? "No due date")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                    }
                } else {
                    Button("Enable Reminders Access", systemImage: "checklist") {
                        eventKit.requestRemindersAccess()
                    }
                    .buttonStyle(.borderedProminent)
                }
                Text("XNotch only reads events and reminders. It does not create, edit, or complete them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Calendar")
    }
}

@MainActor
final class EventKitController: ObservableObject {
    @Published private(set) var events: [CalendarEventSummary] = []
    @Published private(set) var reminders: [ReminderSummary] = []
    @Published private(set) var calendarStatus = "Calendar access has not been requested"
    @Published private(set) var reminderStatus = "Reminders access has not been requested"

    private let accessStore = EKEventStore()
    private let fetchQueue = DispatchQueue(label: "dev.xnotch.eventkit-fetch", qos: .userInitiated)

    var calendarHasFullAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    var remindersHaveFullAccess: Bool {
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    var calendarPermissionDescription: String {
        Self.describe(EKEventStore.authorizationStatus(for: .event))
    }

    var reminderPermissionDescription: String {
        Self.describe(EKEventStore.authorizationStatus(for: .reminder))
    }

    func requestCalendarAccess() {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else {
            calendarStatus = "Calendar permission is not available. Check System Settings → Privacy & Security → Calendars."
            return
        }
        calendarStatus = "Waiting for Calendar permission…"
        accessStore.requestFullAccessToEvents { [weak self] granted, error in
            let errorMessage = error?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.calendarStatus = errorMessage ?? "Calendar access was denied."
                    return
                }
                self.calendarStatus = "Read access granted. Refresh to load the next 7 days."
            }
        }
    }

    func requestRemindersAccess() {
        guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else {
            reminderStatus = "Reminders permission is not available. Check System Settings → Privacy & Security → Reminders."
            return
        }
        reminderStatus = "Waiting for Reminders permission…"
        accessStore.requestFullAccessToReminders { [weak self] granted, error in
            let errorMessage = error?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.reminderStatus = errorMessage ?? "Reminders access was denied."
                    return
                }
                self.reminderStatus = "Read access granted. Refresh to load incomplete reminders."
            }
        }
    }

    func refreshEvents() {
        guard calendarHasFullAccess else {
            calendarStatus = "Full Calendar access is not available."
            return
        }
        let start = Date.now
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
        calendarStatus = "Loading upcoming events…"
        fetchQueue.async { [weak self] in
            let store = EKEventStore()
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            let results = store.events(matching: predicate)
                .sorted { $0.startDate < $1.startDate }
                .prefix(30)
                .map {
                CalendarEventSummary(
                    id: $0.eventIdentifier ?? UUID().uuidString,
                    title: $0.title ?? "Untitled event",
                    start: $0.startDate,
                    calendarTitle: $0.calendar.title
                )
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.events = results
                self.calendarStatus = results.isEmpty
                    ? "No events in the next 7 days."
                    : "Showing the next 7 days."
            }
        }
    }

    func refreshReminders() {
        guard remindersHaveFullAccess else {
            reminderStatus = "Full Reminders access is not available."
            return
        }
        let end = Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now
        reminderStatus = "Loading incomplete reminders…"
        fetchQueue.async { [weak self] in
            let store = EKEventStore()
            let predicate = store.predicateForIncompleteReminders(
                withDueDateStarting: nil,
                ending: end,
                calendars: nil
            )
            store.fetchReminders(matching: predicate) { [weak self, store] items in
                _ = store.eventStoreIdentifier
                guard let items else {
                    Task { @MainActor in
                        self?.reminderStatus = "Reminders could not be loaded."
                    }
                    return
                }
                let summaries = items
                    .map {
                        ReminderSummary(
                            id: $0.calendarItemIdentifier,
                            title: $0.title ?? "Untitled reminder",
                            dueDate: $0.dueDateComponents.flatMap(Calendar.current.date(from:))
                        )
                    }
                    .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
                    .prefix(30)
                Task { @MainActor in
                    guard let self else { return }
                    self.reminders = Array(summaries)
                    self.reminderStatus = self.reminders.isEmpty
                        ? "No incomplete reminders due in the next 7 days."
                        : "Showing incomplete reminders."
                }
            }
        }
    }

    private static func describe(_ status: EKAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: "Not requested"
        case .restricted: "Restricted by macOS"
        case .denied: "Denied in System Settings"
        case .fullAccess: "Granted · read-only in XNotch"
        case .writeOnly: "Write-only · read access unavailable"
        @unknown default: "Unknown"
        }
    }
}

struct CalendarEventSummary: Identifiable, Sendable {
    let id: String
    let title: String
    let start: Date
    let calendarTitle: String
}

struct ReminderSummary: Identifiable, Sendable {
    let id: String
    let title: String
    let dueDate: Date?
}
