//
//  MLService.swift
//  CalendarChatBot
//
//  Real Apple Foundation Models Integration
//

import Foundation
import FoundationModels

@MainActor
class MLService: ObservableObject {
    
    // MARK: - Properties
    private let systemModel = SystemLanguageModel.default
    private var currentSession: LanguageModelSession?
    private var conversationHistory: [ConversationTurn] = []
    private let maxHistoryLength = 10
    
    @Published var isProcessing = false
    @Published var modelStatus: String = "Checking availability..."
    
    // MARK: - Initialization
    
    init() {
        checkModelAvailability()
        setupModelSession()
    }
    
    // MARK: - Model Setup
    
    private func checkModelAvailability() {
        switch systemModel.availability {
        case .available:
            modelStatus = "✅ Apple Foundation Model available"
            print("✅ Apple Foundation Model is available and ready")
        case .unavailable(.deviceNotEligible):
            modelStatus = "❌ Model unavailable: Device not eligible for Apple Intelligence"
            print("❌ Apple Foundation Model unavailable: Device not eligible for Apple Intelligence")
        case .unavailable(.appleIntelligenceNotEnabled):
            modelStatus = "❌ Model unavailable: Apple Intelligence not enabled"
            print("❌ Apple Foundation Model unavailable: Apple Intelligence not enabled")
        case .unavailable(.modelNotReady):
            modelStatus = "❌ Model unavailable: Model is downloading or not ready"
            print("❌ Apple Foundation Model unavailable: Model is downloading or not ready")
        case .unavailable(let other):
            modelStatus = "❌ Model unavailable: \(other)"
            print("❌ Apple Foundation Model unavailable: \(other)")
        }
    }
    
    private func setupModelSession() {
        guard case .available = systemModel.availability else {
            print("⚠️ Cannot create session - model unavailable")
            return
        }
        
        // Create session with calendar-specific instructions
        let instructions = """
        You are an intelligent calendar assistant. You help users manage their schedules, create events, find available time, and provide insights about their calendar.
        
        Your capabilities include:
        - Creating and scheduling events
        - Finding available time slots
        - Summarizing daily and weekly schedules
        - Answering questions about calendar conflicts
        - Providing scheduling recommendations
        
        Always be helpful, concise, and conversational. When creating events, be specific about dates and times. When checking schedules, provide clear summaries.
        """
        
        currentSession = LanguageModelSession(instructions: instructions)
        print("✅ Calendar assistant session created successfully")
    }
    
    // MARK: - Main Processing Pipeline
    
    func processQuery(_ query: String, calendarEvents: [CalendarEvent] = []) async -> ChatResponse {
        guard case .available = systemModel.availability,
              let session = currentSession else {
            return createFallbackResponse(for: query)
        }
        
        isProcessing = true
        defer { isProcessing = false }
        
        // Add to conversation history
        addToHistory(userInput: query)
        
        // Build context-aware prompt
        let prompt = buildCalendarPrompt(query: query, events: calendarEvents)
        
        do {
            // Generate response using Apple's Foundation Model
            let response = try await session.respond(to: prompt)
            
            // Parse the response into our ChatResponse format
            let chatResponse = parseFoundationModelResponse(response.content, originalQuery: query, events: calendarEvents)
            
            // Add to history
            addToHistory(assistantResponse: chatResponse)
            
            return chatResponse
            
        } catch {
            print("❌ Foundation Model processing failed: \(error)")
            return createErrorResponse(for: query, error: error)
        }
    }
    
    // MARK: - Streaming Support
    
    func processQueryWithStreaming(_ query: String, calendarEvents: [CalendarEvent] = []) -> AsyncThrowingStream<String, Error> {
        return AsyncThrowingStream { continuation in
            Task {
                guard case .available = systemModel.availability,
                      let session = currentSession else {
                    continuation.yield("I'm sorry, the Apple Foundation Model is not available right now.")
                    continuation.finish()
                    return
                }
                
                let prompt = buildCalendarPrompt(query: query, events: calendarEvents)
                
                do {
                    // Use streamResponse for streaming functionality
                    let stream = session.streamResponse(to: prompt)
                    for try await partialResponse in stream {
                        continuation.yield(partialResponse.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
    
    // MARK: - Structured Output with @Generable
    
    func extractEventDetails(_ query: String) async -> EventCreationRequest? {
        guard case .available = systemModel.availability,
              let session = currentSession else {
            return nil
        }
        
        let prompt = """
        Extract event details from this user request: "\(query)"
        
        If the user is asking to create an event, extract all available information.
        If not requesting event creation, return null for all fields.
        """
        
        do {
            let response = try await session.respond(to: prompt, generating: EventCreationRequest.self)
            let eventRequest = response.content
            return eventRequest.title != nil ? eventRequest : nil
        } catch {
            print("❌ Failed to extract event details: \(error)")
            return nil
        }
    }
    
    // MARK: - Prompt Engineering
    
    private func buildCalendarPrompt(query: String, events: [CalendarEvent]) -> String {
        var prompt = """
        USER REQUEST: "\(query)"
        
        CURRENT DATE & TIME: \(Date().formatted(date: .complete, time: .shortened))
        
        """
        
        // Add calendar context
        if !events.isEmpty {
            prompt += "USER'S CURRENT CALENDAR:\n"
            for (index, event) in events.enumerated() {
                prompt += "\(index + 1). \(event.title) - \(event.formattedDateRange)"
                if let location = event.location {
                    prompt += " at \(location)"
                }
                prompt += "\n"
            }
            prompt += "\n"
        } else {
            prompt += "USER'S CALENDAR: No events scheduled for the relevant time period.\n\n"
        }
        
        // Add conversation history for context
        if !conversationHistory.isEmpty {
            prompt += "RECENT CONVERSATION:\n"
            for turn in conversationHistory.suffix(3) {
                prompt += "User: \(turn.userInput)\n"
                if let response = turn.assistantResponse {
                    prompt += "Assistant: \(response.content)\n"
                }
            }
            prompt += "\n"
        }
        
        prompt += """
        Please respond as a helpful calendar assistant. Be conversational and specific.
        If creating events, confirm the details.
        If checking schedules, provide clear summaries.
        If finding time, suggest specific options.
        """
        
        return prompt
    }
    
    // MARK: - Response Processing
    
    private func parseFoundationModelResponse(_ response: String, originalQuery: String, events: [CalendarEvent]) -> ChatResponse {
        let content = response.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Analyze intent from the response and original query
        let intent = analyzeIntent(response: content, query: originalQuery)
        let extractedDetails = extractEventDetailsFromText(content + " " + originalQuery)
        let actionRequired = determineAction(intent: intent, details: extractedDetails, response: content)
        
        return ChatResponse(
            content: content,
            intent: intent,
            relatedEvents: events,
            actionRequired: actionRequired,
            confidence: 0.9, // High confidence with Apple's Foundation Model
            extractedEventDetails: extractedDetails
        )
    }
    
    private func analyzeIntent(response: String, query: String) -> ChatIntent {
        let combinedText = (response + " " + query).lowercased()
        
        if combinedText.contains("schedule") || combinedText.contains("create") || combinedText.contains("add event") {
            return .createEvent(EventDetails(title: nil, date: nil, startTime: nil, endTime: nil, duration: nil, location: nil, notes: nil, isAllDay: nil))
        } else if combinedText.contains("today") && (combinedText.contains("schedule") || combinedText.contains("what")) {
            return .summarizeDay(Date())
        } else if combinedText.contains("week") && (combinedText.contains("schedule") || combinedText.contains("what")) {
            return .summarizeWeek(Date())
        } else if combinedText.contains("free") || combinedText.contains("available") {
            return .findAvailableTime(TimeRequest(duration: 3600))
        } else if combinedText.contains("move") || combinedText.contains("reschedule") {
            return .modifyEvent("", EventDetails(title: nil, date: nil, startTime: nil, endTime: nil, duration: nil, location: nil, notes: nil, isAllDay: nil))
        }
        
        return .generalQuery(query)
    }
    
    private func extractEventDetailsFromText(_ text: String) -> EventDetails? {
        // Basic extraction - the Foundation Model's response should be more helpful
        let title = extractTitle(from: text)
        let dateTime = extractDateTime(from: text)
        let location = extractLocation(from: text)
        let duration = extractDuration(from: text)
        
        if title != nil || dateTime.date != nil {
            return EventDetails(
                title: title,
                date: dateTime.date,
                startTime: dateTime.startTime,
                endTime: dateTime.endTime,
                duration: duration,
                location: location,
                notes: nil,
                isAllDay: dateTime.isAllDay
            )
        }
        
        return nil
    }
    
    private func determineAction(intent: ChatIntent, details: EventDetails?, response: String) -> ActionRequired? {
        switch intent {
        case .createEvent(_):
            if let eventDetails = details, eventDetails.isComplete {
                return .createEvent(eventDetails)
            } else {
                return .requestMoreInfo([.title, .date, .time])
            }
        case .findAvailableTime(_):
            return .findAvailableTime(TimeRequest(duration: 3600))
        default:
            return nil
        }
    }
    
    // MARK: - Fallback and Error Handling
    
    private func createFallbackResponse(for query: String) -> ChatResponse {
        let content = "I'm sorry, the Apple Foundation Model is not available on this device. Please make sure you have Apple Intelligence enabled and are running on a compatible device."
        
        return ChatResponse(
            content: content,
            intent: .generalQuery(query),
            confidence: 0.1
        )
    }
    
    private func createErrorResponse(for query: String, error: Error) -> ChatResponse {
        let content = "I encountered an error processing your request. Please try again. Error: \(error.localizedDescription)"
        
        return ChatResponse(
            content: content,
            intent: .generalQuery(query),
            confidence: 0.1
        )
    }
    
    // MARK: - Utility Methods
    
    private func extractTitle(from text: String) -> String? {
        // Simple title extraction
        let patterns = [
            #"schedule\s+(.+?)\s+(?:for|at|on|tomorrow|today)"#,
            #"create\s+(.+?)\s+(?:for|at|on|tomorrow|today)"#,
            #""([^"]+)""#
        ]
        
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.count)),
               match.numberOfRanges > 1 {
                let titleRange = Range(match.range(at: 1), in: text)!
                let title = String(text[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty && title.count > 2 {
                    return title.capitalized
                }
            }
        }
        return nil
    }
    
    private func extractDateTime(from text: String) -> (date: Date?, startTime: Date?, endTime: Date?, isAllDay: Bool) {
        let lowercased = text.lowercased()
        var date: Date?
        
        if lowercased.contains("today") {
            date = Date()
        } else if lowercased.contains("tomorrow") {
            date = Calendar.current.date(byAdding: .day, value: 1, to: Date())
        }
        
        let isAllDay = lowercased.contains("all day")
        
        // Simple time extraction
        let timePattern = #"\d{1,2}:?\d{0,2}\s*(AM|PM|am|pm)"#
        var startTime: Date?
        
        if let regex = try? NSRegularExpression(pattern: timePattern, options: []),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.count)) {
            let timeString = String(text[Range(match.range, in: text)!])
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            
            if let time = formatter.date(from: timeString) {
                let baseDate = date ?? Date()
                let calendar = Calendar.current
                let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
                startTime = calendar.date(bySettingHour: timeComponents.hour ?? 0,
                                         minute: timeComponents.minute ?? 0,
                                         second: 0,
                                         of: baseDate)
            }
        }
        
        return (date: date, startTime: startTime, endTime: nil, isAllDay: isAllDay)
    }
    
    private func extractLocation(from text: String) -> String? {
        let pattern = #"at\s+([A-Za-z\s\d,]+?)(?:\s+(?:on|at|for|tomorrow|today)|\s*$)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.count)),
           match.numberOfRanges > 1 {
            let locationRange = Range(match.range(at: 1), in: text)!
            let location = String(text[locationRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            return location.count > 2 ? location : nil
        }
        return nil
    }
    
    private func extractDuration(from text: String) -> TimeInterval? {
        let patterns = [
            (#"(\d+)\s*hour?s?"#, 3600.0),
            (#"(\d+)\s*min(?:ute)?s?"#, 60.0)
        ]
        
        for (pattern, multiplier) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.count)),
               match.numberOfRanges > 1 {
                let numberRange = Range(match.range(at: 1), in: text)!
                if let number = Int(String(text[numberRange])) {
                    return Double(number) * multiplier
                }
            }
        }
        return nil
    }
    
    // MARK: - History Management
    
    private func addToHistory(userInput: String) {
        let turn = ConversationTurn(userInput: userInput, timestamp: Date())
        conversationHistory.append(turn)
        
        if conversationHistory.count > maxHistoryLength {
            conversationHistory.removeFirst()
        }
    }
    
    private func addToHistory(assistantResponse: ChatResponse) {
        if let lastIndex = conversationHistory.indices.last {
            conversationHistory[lastIndex].assistantResponse = assistantResponse
        }
    }
    
    // MARK: - Public Methods
    
    func resetConversation() {
        conversationHistory.removeAll()
        setupModelSession() // Reset session with fresh context
    }
    
    func getModelStatus() -> String {
        return modelStatus
    }
}

// MARK: - Structured Output Support

@Generable
struct EventCreationRequest {
    let title: String?
    let date: String? // ISO format or relative like "tomorrow"
    let startTime: String? // "2:00 PM" format
    let endTime: String?
    let duration: String? // "1 hour", "30 minutes"
    let location: String?
    let notes: String?
    let isAllDay: Bool?
}

// MARK: - Supporting Types
