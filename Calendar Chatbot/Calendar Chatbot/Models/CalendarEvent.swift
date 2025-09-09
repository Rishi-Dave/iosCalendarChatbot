//
//  CalendarEvent.swift
//  CalendarChatBot
//
//  Created by Developer
//

import Foundation
import EventKit

struct CalendarEvent: Identifiable, Codable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let notes: String?
    let isAllDay: Bool
    let calendarTitle: String
    let location: String?
    
    // Computed properties
    var duration: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }
    
    var formattedDateRange: String {
        let formatter = DateFormatter()
        
        if isAllDay {
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(from: startDate)
        } else {
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            
            let startString = formatter.string(from: startDate)
            
            // If same day, show time only for end date
            if Calendar.current.isDate(startDate, inSameDayAs: endDate) {
                formatter.dateStyle = .none
                let endString = formatter.string(from: endDate)
                return "\(startString) - \(endString)"
            } else {
                let endString = formatter.string(from: endDate)
                return "\(startString) - \(endString)"
            }
        }
    }
    
    // Initialize from EKEvent
    init(from ekEvent: EKEvent) {
        self.id = ekEvent.eventIdentifier
        self.title = ekEvent.title
        self.startDate = ekEvent.startDate
        self.endDate = ekEvent.endDate
        self.notes = ekEvent.notes
        self.isAllDay = ekEvent.isAllDay
        self.calendarTitle = ekEvent.calendar.title
        self.location = ekEvent.location
    }
    
    // Custom initializer for creating new events
    init(title: String, startDate: Date, endDate: Date, notes: String? = nil, isAllDay: Bool = false, location: String? = nil) {
        self.id = UUID().uuidString
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.notes = notes
        self.isAllDay = isAllDay
        self.calendarTitle = "Calendar" // Default, will be updated when saved
        self.location = location
    }
}

// MARK: - Extensions
extension CalendarEvent {
    var isToday: Bool {
        Calendar.current.isDate(startDate, inSameDayAs: Date())
    }
    
    var isTomorrow: Bool {
        guard let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) else { return false }
        return Calendar.current.isDate(startDate, inSameDayAs: tomorrow)
    }
    
    var isInPast: Bool {
        endDate < Date()
    }
    
    var isInProgress: Bool {
        let now = Date()
        return startDate <= now && now <= endDate
    }
    
    var timeUntilStart: String {
        let now = Date()
        if startDate <= now { return "Started" }
        
        let timeInterval = startDate.timeIntervalSince(now)
        let hours = Int(timeInterval / 3600)
        let minutes = Int((timeInterval.truncatingRemainder(dividingBy: 3600)) / 60)
        
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

// MARK: - Sample Data (for development/testing)
extension CalendarEvent {
    static let sampleEvents: [CalendarEvent] = [
        CalendarEvent(
            title: "Team Meeting",
            startDate: Calendar.current.date(byAdding: .hour, value: 2, to: Date()) ?? Date(),
            endDate: Calendar.current.date(byAdding: .hour, value: 3, to: Date()) ?? Date(),
            notes: "Weekly team sync",
            location: "Conference Room A"
        ),
        CalendarEvent(
            title: "Dentist Appointment",
            startDate: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(),
            endDate: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()) ?? Date(),
            notes: "Regular checkup"
        ),
        CalendarEvent(
            title: "Vacation",
            startDate: Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date(),
            endDate: Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date(),
            isAllDay: true,
            location: "Hawaii"
        )
    ]
}
