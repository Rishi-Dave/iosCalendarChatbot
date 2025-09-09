import Foundation

struct ChatMessage: Identifiable {
    let id = UUID()
    let content: String
    let isUser: Bool
    let timestamp: Date
    let relatedEvents: [CalendarEvent]?
    let messageType: MessageType
    
    init(content: String, isUser: Bool, relatedEvents: [CalendarEvent]? = nil, messageType: MessageType = .text) {
        self.content = content
        self.isUser = isUser
        self.timestamp = Date()
        self.relatedEvents = relatedEvents
        self.messageType = messageType
    }
}

enum MessageType {
    case text
    case eventCreated(CalendarEvent)
    case eventList([CalendarEvent])
    case suggestion([String])
    case error(String)
    case loading
    case dateQuery(Date)
    case availableTimeSlots([DateInterval])
}

// MARK: - Chat Intent Classification
enum ChatIntent: Equatable {
    case createEvent(EventDetails)
    case summarizeDay(Date)
    case summarizeWeek(Date)
    case findAvailableTime(TimeRequest)
    case deleteEvent(String)
    case modifyEvent(String, EventDetails)
    case listEvents(DateRange?)
    case generalQuery(String)
    case greeting
    case unknown
    
    static func == (lhs: ChatIntent, rhs: ChatIntent) -> Bool {
        switch (lhs, rhs) {
        case (.greeting, .greeting), (.unknown, .unknown):
            return true
        case let (.generalQuery(a), .generalQuery(b)):
            return a == b
        case let (.summarizeDay(a), .summarizeDay(b)):
            return Calendar.current.isDate(a, inSameDayAs: b)
        default:
            return false
        }
    }
}

// MARK: - Supporting Structures
struct EventDetails {
    let title: String?
    let date: Date?
    let startTime: Date?
    let endTime: Date?
    let duration: TimeInterval?
    let location: String?
    let notes: String?
    let isAllDay: Bool?
    
    var isComplete: Bool {
        return title != nil && (date != nil || startTime != nil)
    }
}

struct TimeRequest {
    let duration: TimeInterval
    let preferredDate: Date?
    let startTime: Date?
    let endTime: Date?
    let excludeWeekends: Bool
    
    init(duration: TimeInterval, preferredDate: Date? = nil, startTime: Date? = nil, endTime: Date? = nil, excludeWeekends: Bool = true) {
        self.duration = duration
        self.preferredDate = preferredDate
        self.startTime = startTime
        self.endTime = endTime
        self.excludeWeekends = excludeWeekends
    }
}

struct DateRange {
    let startDate: Date
    let endDate: Date
    
    init(startDate: Date, endDate: Date) {
        self.startDate = startDate
        self.endDate = endDate
    }
    
    // Convenience initializers
    static func today() -> DateRange {
        let today = Date()
        let startOfDay = Calendar.current.startOfDay(for: today)
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay) ?? today
        return DateRange(startDate: startOfDay, endDate: endOfDay)
    }
    
    static func thisWeek() -> DateRange {
        let today = Date()
        let calendar = Calendar.current
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let endOfWeek = calendar.date(byAdding: .weekOfYear, value: 1, to: startOfWeek) ?? today
        return DateRange(startDate: startOfWeek, endDate: endOfWeek)
    }
    
    static func nextWeek() -> DateRange {
        let today = Date()
        let calendar = Calendar.current
        let nextWeekStart = calendar.date(byAdding: .weekOfYear, value: 1, to: today) ?? today
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: nextWeekStart)?.start ?? nextWeekStart
        let endOfWeek = calendar.date(byAdding: .weekOfYear, value: 1, to: startOfWeek) ?? nextWeekStart
        return DateRange(startDate: startOfWeek, endDate: endOfWeek)
    }
}

// MARK: - Sample Data
extension ChatMessage {
    static let sampleMessages: [ChatMessage] = [
        ChatMessage(content: "Hello! I'm your calendar assistant. How can I help you today?", isUser: false),
        ChatMessage(content: "What's on my schedule for today?", isUser: true),
        ChatMessage(
            content: "You have 3 events today. Here's your schedule:",
            isUser: false,
            relatedEvents: CalendarEvent.sampleEvents,
            messageType: .eventList(CalendarEvent.sampleEvents)
        ),
        ChatMessage(content: "Can you schedule a dentist appointment for tomorrow at 2 PM?", isUser: true),
        ChatMessage(
            content: "I've created your dentist appointment for tomorrow at 2:00 PM. The appointment is scheduled for 1 hour.",
            isUser: false,
            messageType: .eventCreated(CalendarEvent.sampleEvents[1])
        )
    ]
}
