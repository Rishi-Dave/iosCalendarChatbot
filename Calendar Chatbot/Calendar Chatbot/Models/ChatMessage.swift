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

// Note: ChatIntent is defined in MLService.swift to avoid conflicts

// Note: EventDetails, TimeRequest, and DateRange are now defined in FoundationModelTypes.swift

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
