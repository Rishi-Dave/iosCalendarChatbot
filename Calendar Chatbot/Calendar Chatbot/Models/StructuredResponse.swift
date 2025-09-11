//
//  StructuredResponse.swift
//  Calendar Chatbot
//
//  JSON schemas for Foundation Models structured output
//

import Foundation

// MARK: - Removed DurationValue - now using simple Int for duration_minutes

// MARK: - Main Structured Response

struct CalendarStructuredResponse: Codable {
    let intent: String
    let confidence: Double
    let needsConfirmation: Bool
    let extractedData: ExtractedCalendarData?
    let missingFields: [String]?
    let userMessage: String
    let contextRetained: Bool?
    
    enum CodingKeys: String, CodingKey {
        case intent
        case confidence
        case needsConfirmation = "needs_confirmation"
        case extractedData = "extracted_data"
        case missingFields = "missing_fields"
        case userMessage = "user_message"
        case contextRetained = "context_retained"
    }
}

// MARK: - Extracted Calendar Data

struct ExtractedCalendarData: Codable {
    // Event creation/modification fields
    let title: String?
    let startDatetimeISO: String?      // Full ISO datetime: "2025-09-10T17:00:00.000Z"
    let endDatetimeISO: String?        // Full ISO datetime: "2025-09-10T18:00:00.000Z"
    let durationMinutes: Int?          // Duration in minutes
    let location: String?
    let notes: String?
    let isAllDay: Bool?
    
    // Query fields
    let queryDateISO: String?          // For schedule queries: "2025-09-10T00:00:00.000Z"
    
    // Modification fields
    let eventId: String?
    let searchCriteria: String?        // For finding events to modify/delete
    
    enum CodingKeys: String, CodingKey {
        case title
        case startDatetimeISO = "start_datetime_iso"
        case endDatetimeISO = "end_datetime_iso"
        case durationMinutes = "duration_minutes"
        case location
        case notes
        case isAllDay = "is_all_day"
        case queryDateISO = "query_date_iso"
        case eventId = "event_id"
        case searchCriteria = "search_criteria"
    }
}

struct DateRangeData: Codable {
    let start: String  // ISO 8601 format
    let end: String    // ISO 8601 format
}

// MARK: - Intent Types

enum CalendarIntent: String, CaseIterable {
    case createEvent = "create_event"
    case querySchedule = "query_schedule"
    case findAvailableTime = "find_available_time"
    case modifyEvent = "modify_event"
    case deleteEvent = "delete_event"
    case confirmAction = "confirm_action"
    case cancelAction = "cancel_action"
    case generalQuery = "general_query"
    
    var description: String {
        switch self {
        case .createEvent:
            return "Create a new calendar event"
        case .querySchedule:
            return "Query existing calendar schedule"
        case .findAvailableTime:
            return "Find available time slots"
        case .modifyEvent:
            return "Modify an existing event"
        case .deleteEvent:
            return "Delete an existing event"
        case .confirmAction:
            return "Confirm a pending action"
        case .cancelAction:
            return "Cancel a pending action"
        case .generalQuery:
            return "General conversation"
        }
    }
}

// MARK: - Context Management

struct ConversationContext: Codable {
    let pendingAction: PendingAction?
    let lastIntent: String?
    let extractedData: ExtractedCalendarData?
    let timestamp: Date
    let requiresConfirmation: Bool
    
    enum CodingKeys: String, CodingKey {
        case pendingAction = "pending_action"
        case lastIntent = "last_intent"
        case extractedData = "extracted_data"
        case timestamp
        case requiresConfirmation = "requires_confirmation"
    }
}

struct PendingAction: Codable {
    let actionType: String  // "create_event", "modify_event", etc.
    let actionData: ExtractedCalendarData
    let confirmationMessage: String
    
    enum CodingKeys: String, CodingKey {
        case actionType = "action_type"
        case actionData = "action_data"
        case confirmationMessage = "confirmation_message"
    }
}

// MARK: - Response Stage Enum

enum ResponseStage {
    case intentClassification   // Stage 1: Use fine-tuned model for intent
    case structuredExtraction  // Stage 2: Use Foundation Models for JSON
    case actionExecution      // Stage 3: Execute or confirm
}

// MARK: - Utility Extensions

extension CalendarStructuredResponse {
    var calendarIntent: CalendarIntent {
        return CalendarIntent(rawValue: intent) ?? .generalQuery
    }
    
    var hasCompleteEventData: Bool {
        guard let data = extractedData else { return false }
        return data.title != nil && 
               (data.startDate != nil || data.startTime != nil) &&
               calendarIntent == .createEvent
    }
    
    var hasCompleteQueryData: Bool {
        guard let data = extractedData else { return false }
        return (data.queryDate != nil || data.dateRange != nil) &&
               calendarIntent == .querySchedule
    }
}

extension ExtractedCalendarData {
    func toEventDetails() -> EventDetails {
        print("🔄 Converting ExtractedCalendarData to EventDetails...")
        print("   Start datetime ISO: \(startDatetimeISO ?? "nil")")
        print("   End datetime ISO: \(endDatetimeISO ?? "nil")")
        print("   Duration minutes: \(durationMinutes?.description ?? "nil")")
        
        // Parse start datetime using Foundation Models' ISO string
        var startDateTime: Date?
        if let isoString = startDatetimeISO {
            startDateTime = parseFoundationModelsISO(isoString)
            print("   ✅ Start datetime parsed: \(startDateTime?.description ?? "nil")")
        } else {
            print("   No start datetime provided")
        }
        
        // Parse end datetime or calculate from duration
        var endDateTime: Date?
        if let isoString = endDatetimeISO {
            endDateTime = parseFoundationModelsISO(isoString)
            print("   ✅ End datetime parsed: \(endDateTime?.description ?? "nil")")
        } else if let start = startDateTime, let duration = durationMinutes {
            endDateTime = start.addingTimeInterval(TimeInterval(duration * 60))
            print("   ✅ End time calculated from duration (\(duration) min): \(endDateTime?.description ?? "nil")")
        }
        
        let eventDetails = EventDetails(
            title: title,
            date: startDateTime,
            startTime: startDateTime,
            endTime: endDateTime,
            duration: durationMinutes != nil ? TimeInterval(durationMinutes! * 60) : nil,
            location: location,
            notes: notes,
            isAllDay: isAllDay ?? false
        )
        
        print("   📅 Final EventDetails:")
        print("      Title: \(eventDetails.title ?? "nil")")
        print("      Start Time: \(eventDetails.startTime?.description ?? "nil")")
        print("      End Time: \(eventDetails.endTime?.description ?? "nil")")
        print("      Is Complete: \(eventDetails.isComplete)")
        
        return eventDetails
    }
    
    private func parseFoundationModelsISO(_ isoString: String) -> Date? {
        print("      Parsing Foundation Models ISO: '\(isoString)'")
        
        // Use ISO8601DateFormatter which handles the format Foundation Models provides
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        if let date = formatter.date(from: isoString) {
            print("      ✅ ISO parsing successful: \(date)")
            return date
        }
        
        // Fallback to basic ISO format without fractional seconds
        let basicFormatter = ISO8601DateFormatter()
        if let date = basicFormatter.date(from: isoString) {
            print("      ✅ Basic ISO parsing successful: \(date)")
            return date
        }
        
        print("      ❌ ISO parsing failed")
        return nil
    }
}