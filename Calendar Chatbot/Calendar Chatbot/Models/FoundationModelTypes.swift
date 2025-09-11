//
//  FoundationModelSupport.swift
//  CalendarChatBot
//
//  Additional types needed for Foundation Models (no duplicates)
//

import Foundation

// MARK: - ChatResponse (Enhanced Version)
struct ChatResponse {
    let content: String
    let intent: ChatIntent
    let relatedEvents: [CalendarEvent]?
    let actionRequired: ActionRequired?
    let confidence: Double
    let suggestions: [String]?
    let extractedEventDetails: EventDetails?
    
    init(
        content: String,
        intent: ChatIntent,
        relatedEvents: [CalendarEvent]? = nil,
        actionRequired: ActionRequired? = nil,
        confidence: Double = 0.8,
        suggestions: [String]? = nil,
        extractedEventDetails: EventDetails? = nil
    ) {
        self.content = content
        self.intent = intent
        self.relatedEvents = relatedEvents
        self.actionRequired = actionRequired
        self.confidence = confidence
        self.suggestions = suggestions
        self.extractedEventDetails = extractedEventDetails
    }
}

// MARK: - ActionRequired
enum ActionRequired {
    case createEvent(EventDetails)
    case findAvailableTime(TimeRequest)
    case requestMoreInfo([MissingInfo])
    case modifyEvent(String, EventDetails)
    case deleteEvent(String)
    
    var description: String {
        switch self {
        case .createEvent(_):
            return "createEvent"
        case .findAvailableTime(_):
            return "findAvailableTime"
        case .requestMoreInfo(let info):
            return "requestMoreInfo(\(info))"
        case .modifyEvent(let id, _):
            return "modifyEvent(\(id))"
        case .deleteEvent(let id):
            return "deleteEvent(\(id))"
        }
    }
}

// MARK: - MissingInfo
enum MissingInfo {
    case title
    case date
    case time
    case duration
    case eventReference
    case location
    case attendees
}

// MARK: - EventDetails
struct EventDetails: Hashable, Codable {
    var title: String?
    var date: Date?
    var startTime: Date?
    var endTime: Date?
    var duration: TimeInterval?
    var location: String?
    var notes: String?
    var isAllDay: Bool?
    
    var isComplete: Bool {
        return title != nil && (date != nil || startTime != nil)
    }
}

// MARK: - TimeRequest
struct TimeRequest: Hashable, Codable {
    var duration: TimeInterval
    var preferredDate: Date?
    var startTime: Date?
    var endTime: Date?
    var excludeWeekends: Bool
    var workingHoursOnly: Bool = true
    
    init(duration: TimeInterval, preferredDate: Date? = nil, startTime: Date? = nil, endTime: Date? = nil, excludeWeekends: Bool = true, workingHoursOnly: Bool = true) {
        self.duration = duration
        self.preferredDate = preferredDate
        self.startTime = startTime
        self.endTime = endTime
        self.excludeWeekends = excludeWeekends
        self.workingHoursOnly = workingHoursOnly
    }
}

// MARK: - DateRange
struct DateRange: Hashable, Codable {
    var startDate: Date
    var endDate: Date
    
    static func today() -> DateRange {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        return DateRange(startDate: start, endDate: end)
    }
    
    static func thisWeek() -> DateRange {
        let calendar = Calendar.current
        let today = Date()
        let weekInterval = calendar.dateInterval(of: .weekOfYear, for: today)!
        return DateRange(startDate: weekInterval.start, endDate: weekInterval.end)
    }
}

// MARK: - ConversationTurn (New)
struct ConversationTurn {
    let userInput: String
    let timestamp: Date
    var assistantResponse: ChatResponse?
    
    init(userInput: String, timestamp: Date) {
        self.userInput = userInput
        self.timestamp = timestamp
        self.assistantResponse = nil
    }
}



// MARK: - TimeOfDay (New Addition)
enum TimeOfDay {
    case morning
    case afternoon
    case evening
    case anytime
}

// MARK: - BasicCalendarProcessor (New - Fallback System)
class BasicCalendarProcessor {
    
    func processQuery(
        query: String,
        events: [CalendarEvent],
        history: [ConversationTurn]
    ) async -> ChatResponse {
        
        let lowercased = query.lowercased()
        
        // Basic intent detection
        if containsCreationKeywords(lowercased) {
            return handleCreateEventQuery(query: query)
        } else if containsTimeQueryKeywords(lowercased) {
            return handleTimeQuery(query: query, events: events)
        } else if containsAvailabilityKeywords(lowercased) {
            return handleAvailabilityQuery(query: query)
        } else {
            return handleGeneralQuery(query: query)
        }
    }
    
    private func containsCreationKeywords(_ query: String) -> Bool {
        let keywords = ["schedule", "create", "add", "book", "plan", "set up", "arrange"]
        return keywords.contains { query.contains($0) }
    }
    
    private func containsTimeQueryKeywords(_ query: String) -> Bool {
        let keywords = ["what's", "show", "today", "tomorrow", "week", "schedule"]
        return keywords.contains { query.contains($0) }
    }
    
    private func containsAvailabilityKeywords(_ query: String) -> Bool {
        let keywords = ["free", "available", "when can", "time for"]
        return keywords.contains { query.contains($0) }
    }
    
    private func handleCreateEventQuery(query: String) -> ChatResponse {
        // Extract basic event details
        let eventDetails = extractBasicEventDetails(from: query)
        
        if eventDetails.isComplete {
            return ChatResponse(
                content: "I'll help you create that event. Let me get the details ready.",
                intent: .createEvent(eventDetails),
                actionRequired: .createEvent(eventDetails),
                confidence: 0.7,
                extractedEventDetails: eventDetails
            )
        } else {
            return ChatResponse(
                content: "I'd be happy to create that event! I need a few more details like the title, date, and time.",
                intent: .createEvent(eventDetails),
                actionRequired: .requestMoreInfo([.title, .date, .time]),
                confidence: 0.6,
                extractedEventDetails: eventDetails
            )
        }
    }
    
    private func handleTimeQuery(query: String, events: [CalendarEvent]) -> ChatResponse {
        let lowercased = query.lowercased()
        
        if lowercased.contains("today") {
            return ChatResponse(
                content: events.isEmpty ? "You're free today!" : "Here's your schedule for today:",
                intent: .summarizeDay(Date()),
                relatedEvents: events,
                confidence: 0.9
            )
        } else if lowercased.contains("week") {
            return ChatResponse(
                content: events.isEmpty ? "This week is looking free!" : "Here's your week:",
                intent: .summarizeWeek(Date()),
                relatedEvents: events,
                confidence: 0.9
            )
        } else {
            return ChatResponse(
                content: "Here are your upcoming events:",
                intent: .listEvents(.today()),
                relatedEvents: events,
                confidence: 0.8
            )
        }
    }
    
    private func handleAvailabilityQuery(query: String) -> ChatResponse {
        return ChatResponse(
            content: "Let me check when you're available...",
            intent: .findAvailableTime(TimeRequest(duration: 3600)),
            actionRequired: .findAvailableTime(TimeRequest(duration: 3600)),
            confidence: 0.7
        )
    }
    
    private func handleGeneralQuery(query: String) -> ChatResponse {
        return ChatResponse(
            content: "I'm here to help with your calendar! I can help you schedule events, check your availability, and manage your schedule. What would you like to do?",
            intent: .generalQuery(query),
            confidence: 0.5
        )
    }
    
    private func extractBasicEventDetails(from query: String) -> EventDetails {
        // Basic extraction using simple patterns
        let title = extractTitle(from: query)
        let (date, time) = extractDateTime(from: query)
        let duration = extractDuration(from: query)
        let location = extractLocation(from: query)
        
        return EventDetails(
            title: title,
            date: date,
            startTime: time,
            endTime: nil,
            duration: duration,
            location: location,
            notes: nil,
            isAllDay: nil
        )
    }
    
    private func extractTitle(from query: String) -> String? {
        // Look for quoted text or common patterns
        if let match = query.range(of: #""([^"]+)""#, options: .regularExpression) {
            return String(query[match]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        
        // Look for patterns like "schedule [title]"
        let patterns = ["schedule ", "create ", "add ", "book "]
        for pattern in patterns {
            if let range = query.lowercased().range(of: pattern) {
                let afterPattern = query[range.upperBound...]
                let words = String(afterPattern).components(separatedBy: .whitespaces)
                if let firstWord = words.first, firstWord.count > 2 {
                    return firstWord.capitalized
                }
            }
        }
        
        return nil
    }
    
    private func extractDateTime(from query: String) -> (Date?, Date?) {
        let lowercased = query.lowercased()
        
        var date: Date?
        if lowercased.contains("today") {
            date = Date()
        } else if lowercased.contains("tomorrow") {
            date = Calendar.current.date(byAdding: .day, value: 1, to: Date())
        }
        
        // Simple time extraction
        var time: Date?
        if let timeMatch = query.range(of: #"\d{1,2}:\d{2}\s*(am|pm)"#, options: [.regularExpression, .caseInsensitive]) {
            let timeString = String(query[timeMatch])
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            if let parsedTime = formatter.date(from: timeString) {
                let baseDate = date ?? Date()
                let calendar = Calendar.current
                let timeComponents = calendar.dateComponents([.hour, .minute], from: parsedTime)
                time = calendar.date(bySettingHour: timeComponents.hour ?? 0,
                                   minute: timeComponents.minute ?? 0,
                                   second: 0,
                                   of: baseDate)
            }
        }
        return (date, time)
    }
    
    private func extractDuration(from query: String) -> TimeInterval? {
        if query.lowercased().contains("hour") {
            return 3600
        } else if query.lowercased().contains("30") && query.lowercased().contains("min") {
            return 1800
        }
        return nil
    }
    
    private func extractLocation(from query: String) -> String? {
        if let range = query.lowercased().range(of: "at ") {
            let afterAt = query[range.upperBound...]
            let location = String(afterAt).components(separatedBy: .whitespaces).first
            return location?.count ?? 0 > 2 ? location : nil
        }
        return nil
    }
}
