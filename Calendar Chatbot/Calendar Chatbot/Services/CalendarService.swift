///
//  CalendarService.swift
//  CalendarChatBot
//
//  Created by Developer
//

import Foundation
import EventKit
import Combine

@MainActor
class CalendarService: ObservableObject {
    
    // MARK: - Properties
    private let eventStore = EKEventStore()
    
    @Published var hasAccess = false
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    // MARK: - Initialization
    init() {
        checkCurrentAuthorizationStatus()
    }
    
    // MARK: - Permission Management
    
    /// Check current calendar authorization status
    private func checkCurrentAuthorizationStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        hasAccess = (status == .fullAccess || status == .writeOnly)
        print("📅 Calendar authorization status: \(status)")
        print("📅 Has access: \(hasAccess)")
    }
    
    /// Request calendar access permission
    func requestAccess() async -> Bool {
        isLoading = true
        errorMessage = nil
        
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            await MainActor.run {
                hasAccess = granted
                isLoading = false
                if !granted {
                    errorMessage = "Calendar access is required for the app to function. Please enable it in Settings."
                }
            }
            return granted
        } catch {
            await MainActor.run {
                hasAccess = false
                isLoading = false
                errorMessage = "Error requesting calendar access: \(error.localizedDescription)"
            }
            return false
        }
    }
    
    // MARK: - Event Retrieval
    
    /// Fetch events for a specific date range
    func fetchEvents(from startDate: Date, to endDate: Date) async -> [CalendarEvent] {
        guard hasAccess else {
            print("No calendar access available")
            return []
        }
        
        isLoading = true
        
        let predicate = eventStore.predicateForEvents(
            withStart: startDate,
            end: endDate,
            calendars: nil // nil means all calendars
        )
        
        let events = eventStore.events(matching: predicate)
        
        await MainActor.run {
            isLoading = false
        }
        
        return events.map { CalendarEvent(from: $0) }.sorted { $0.startDate < $1.startDate }
    }
    
    /// Fetch today's events
    func fetchTodaysEvents() async -> [CalendarEvent] {
        let today = Date()
        let startOfDay = Calendar.current.startOfDay(for: today)
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay) ?? today
        
        return await fetchEvents(from: startOfDay, to: endOfDay)
    }
    
    /// Fetch this week's events
    func fetchThisWeeksEvents() async -> [CalendarEvent] {
        let today = Date()
        let calendar = Calendar.current
        
        guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: today) else {
            return await fetchTodaysEvents()
        }
        
        return await fetchEvents(from: weekInterval.start, to: weekInterval.end)
    }
    
    // MARK: - Event Creation
    
    /// Create a new calendar event
    func createEvent(
        title: String,
        startDate: Date,
        endDate: Date,
        notes: String? = nil,
        location: String? = nil,
        isAllDay: Bool = false,
        calendar: EKCalendar? = nil
    ) async -> Result<CalendarEvent, EventCreationError> {
        
        // Double-check permissions
        guard hasAccess else {
            print("❌ Calendar access not granted")
            return .failure(.noPermission)
        }
        
        // Verify we have a valid default calendar
        guard let defaultCalendar = calendar ?? eventStore.defaultCalendarForNewEvents else {
            print("❌ No default calendar available")
            return .failure(.saveFailed("No default calendar available"))
        }
        
        isLoading = true
        errorMessage = nil
        
        let event = EKEvent(eventStore: eventStore)
        event.title = title
        event.startDate = startDate
        event.endDate = endDate
        event.notes = notes
        event.location = location
        event.isAllDay = isAllDay
        event.calendar = defaultCalendar
        
        print("📅 Creating event: \(title) from \(startDate) to \(endDate)")
        print("📅 Using calendar: \(defaultCalendar.title)")
        
        do {
            try eventStore.save(event, span: .thisEvent)
            print("✅ Event saved successfully to calendar")
            
            await MainActor.run {
                isLoading = false
            }
            
            let calendarEvent = CalendarEvent(from: event)
            return .success(calendarEvent)
            
        } catch {
            print("❌ Failed to save event: \(error.localizedDescription)")
            await MainActor.run {
                isLoading = false
                errorMessage = "Failed to create event: \(error.localizedDescription)"
            }
            return .failure(.saveFailed(error.localizedDescription))
        }
    }
    
    // MARK: - Available Time Analysis
    
    /// Find available time slots for a given duration
    func findAvailableSlots(
        duration: TimeInterval,
        between startDate: Date,
        and endDate: Date,
        workingHoursOnly: Bool = true
    ) async -> [DateInterval] {
        
        let events = await fetchEvents(from: startDate, to: endDate)
        var availableSlots: [DateInterval] = []
        
        let calendar = Calendar.current
        var currentDate = startDate
        
        while currentDate < endDate {
            let dayStart = workingHoursOnly ?
                calendar.date(bySettingHour: 9, minute: 0, second: 0, of: currentDate) ?? currentDate :
                calendar.startOfDay(for: currentDate)
            
            let dayEnd = workingHoursOnly ?
                calendar.date(bySettingHour: 17, minute: 0, second: 0, of: currentDate) ?? currentDate :
                calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: currentDate)) ?? currentDate
            
            // Skip weekends if working hours only
            if workingHoursOnly && (calendar.isDateInWeekend(currentDate)) {
                currentDate = calendar.date(byAdding: .day, value: 1, to: currentDate) ?? currentDate
                continue
            }
            
            // Find gaps between events
            let dayEvents = events.filter { event in
                calendar.isDate(event.startDate, inSameDayAs: currentDate)
            }.sorted { $0.startDate < $1.startDate }
            
            var searchStart = dayStart
            
            for event in dayEvents {
                if event.startDate > searchStart {
                    let gapDuration = event.startDate.timeIntervalSince(searchStart)
                    if gapDuration >= duration {
                        availableSlots.append(DateInterval(start: searchStart, duration: gapDuration))
                    }
                }
                searchStart = max(searchStart, event.endDate)
            }
            
            // Check time after last event until end of day
            if searchStart < dayEnd {
                let remainingDuration = dayEnd.timeIntervalSince(searchStart)
                if remainingDuration >= duration {
                    availableSlots.append(DateInterval(start: searchStart, duration: remainingDuration))
                }
            }
            
            currentDate = calendar.date(byAdding: .day, value: 1, to: currentDate) ?? currentDate
        }
        
        return availableSlots
    }
    
    // MARK: - Event Conflict Detection
    
    /// Check if a proposed event conflicts with existing events
    func checkForConflicts(startDate: Date, endDate: Date) async -> [CalendarEvent] {
        let events = await fetchEvents(from: startDate, to: endDate)
        
        return events.filter { event in
            // Check for overlap
            return event.startDate < endDate && event.endDate > startDate
        }
    }
    
    // MARK: - Calendar Statistics
    
    /// Get calendar usage statistics
    func getCalendarStats(for dateRange: DateRange) async -> CalendarStats {
        let events = await fetchEvents(from: dateRange.startDate, to: dateRange.endDate)
        
        let totalEvents = events.count
        let totalDuration = events.reduce(0) { $0 + $1.duration }
        let averageEventDuration = totalEvents > 0 ? totalDuration / Double(totalEvents) : 0
        
        let busyDays = Set(events.map { Calendar.current.startOfDay(for: $0.startDate) }).count
        let totalDays = Calendar.current.dateComponents([.day], from: dateRange.startDate, to: dateRange.endDate).day ?? 1
        
        return CalendarStats(
            totalEvents: totalEvents,
            totalDuration: totalDuration,
            averageEventDuration: averageEventDuration,
            busyDays: busyDays,
            totalDays: totalDays,
            utilizationRate: Double(busyDays) / Double(totalDays)
        )
    }
}

// MARK: - Supporting Types

enum EventCreationError: Error, LocalizedError {
    case noPermission
    case saveFailed(String)
    case invalidData
    
    var errorDescription: String? {
        switch self {
        case .noPermission:
            return "Calendar access permission required"
        case .saveFailed(let message):
            return "Failed to save event: \(message)"
        case .invalidData:
            return "Invalid event data provided"
        }
    }
}

struct CalendarStats {
    let totalEvents: Int
    let totalDuration: TimeInterval
    let averageEventDuration: TimeInterval
    let busyDays: Int
    let totalDays: Int
    let utilizationRate: Double
    
    var formattedTotalDuration: String {
        let hours = Int(totalDuration / 3600)
        let minutes = Int((totalDuration.truncatingRemainder(dividingBy: 3600)) / 60)
        return "\(hours)h \(minutes)m"
    }
    
    var formattedAverageEventDuration: String {
        let hours = Int(averageEventDuration / 3600)
        let minutes = Int((averageEventDuration.truncatingRemainder(dividingBy: 3600)) / 60)
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

// MARK: - Extensions
extension CalendarService {
    /// Quick access method for testing
    func createQuickEvent(title: String, in timeInterval: TimeInterval = 3600) async -> Result<CalendarEvent, EventCreationError> {
        let startDate = Date()
        let endDate = Date(timeIntervalSinceNow: timeInterval)
        
        return await createEvent(
            title: title,
            startDate: startDate,
            endDate: endDate
        )
    }
}
