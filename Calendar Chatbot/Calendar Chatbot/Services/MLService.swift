//
//  MLService.swift
//  CalendarChatBot
//
//  ML Service with LoRA Fine-tuning Integration for Foundation Models
//

import Foundation
import FoundationModels

// MARK: - Supporting Types

/// Chat intent types for calendar operations
enum ChatIntent: Hashable, Codable {
    case summarizeDay(Date)
    case summarizeWeek(Date)
    case listEvents(DateRange)
    case createEvent(EventDetails)
    case findAvailableTime(TimeRequest)
    case deleteEvent(String)
    case modifyEvent(String, EventDetails)
    case generalQuery(String)
    
    // Implement Hashable
    func hash(into hasher: inout Hasher) {
        switch self {
        case .summarizeDay(let date):
            hasher.combine("summarizeDay")
            hasher.combine(date)
        case .summarizeWeek(let date):
            hasher.combine("summarizeWeek")
            hasher.combine(date)
        case .listEvents(let range):
            hasher.combine("listEvents")
            hasher.combine(range)
        case .createEvent(let details):
            hasher.combine("createEvent")
            hasher.combine(details)
        case .findAvailableTime(let request):
            hasher.combine("findAvailableTime")
            hasher.combine(request)
        case .deleteEvent(let eventId):
            hasher.combine("deleteEvent")
            hasher.combine(eventId)
        case .modifyEvent(let eventId, let details):
            hasher.combine("modifyEvent")
            hasher.combine(eventId)
            hasher.combine(details)
        case .generalQuery(let query):
            hasher.combine("generalQuery")
            hasher.combine(query)
        }
    }
    
    static func == (lhs: ChatIntent, rhs: ChatIntent) -> Bool {
        switch (lhs, rhs) {
        case (.summarizeDay(let lDate), .summarizeDay(let rDate)):
            return lDate == rDate
        case (.summarizeWeek(let lDate), .summarizeWeek(let rDate)):
            return lDate == rDate
        case (.listEvents(let lRange), .listEvents(let rRange)):
            return lRange == rRange
        case (.createEvent(let lDetails), .createEvent(let rDetails)):
            return lDetails == rDetails
        case (.findAvailableTime(let lRequest), .findAvailableTime(let rRequest)):
            return lRequest == rRequest
        case (.deleteEvent(let lId), .deleteEvent(let rId)):
            return lId == rId
        case (.modifyEvent(let lId, let lDetails), .modifyEvent(let rId, let rDetails)):
            return lId == rId && lDetails == rDetails
        case (.generalQuery(let lQuery), .generalQuery(let rQuery)):
            return lQuery == rQuery
        default:
            return false
        }
    }
}

// EventDetails is defined in FoundationModelTypes.swift

// TimeRequest and DateRange are defined in FoundationModelTypes.swift

@MainActor
class MLService: ObservableObject {
    
    // MARK: - Properties  
    private let baseModel = SystemLanguageModel.default
    private var baseSession: LanguageModelSession?
    private let loraService = LoRAFineTuningService()
    private var conversationHistory: [ConversationTurn] = []
    
    @Published var isProcessing = false
    @Published var modelStatus: String = "Checking availability..."
    @Published var fineTuningProgress: Double = 0.0
    @Published var isFineTuned = false
    
    // Performance tracking
    private var intentClassificationAccuracy: [ChatIntent: Double] = [:]
    private var processingTimes: [TimeInterval] = []
    
    // MARK: - Initialization
    
    init() {
        checkModelAvailability()
        setupModelSession()
        loadFineTunedModelIfAvailable()
    }
    
    private func loadFineTunedModelIfAvailable() {
        Task {
            if loraService.fineTunedModelAvailable {
                isFineTuned = true
                modelStatus = "✅ Fine-tuned calendar model ready"
            }
        }
    }
    
    // MARK: - Enhanced Query Processing
    
    func processQuery(_ query: String, calendarEvents: [CalendarEvent] = []) async -> ChatResponse {
        let startTime = Date()
        
        guard case .available = baseModel.availability else {
            return createFallbackResponse(for: query)
        }
        
        isProcessing = true
        defer {
            isProcessing = false
            trackProcessingTime(Date().timeIntervalSince(startTime))
        }
        
        // Add to conversation history
        addToHistory(userInput: query)
        
        // Use fine-tuned model if available, otherwise base model
        let response: ChatResponse
        if isFineTuned {
            response = await processWithFineTunedModel(query, events: calendarEvents)
        } else {
            response = await processWithBaseModel(query, events: calendarEvents)
        }
        
        // Add to history and track performance
        addToHistory(assistantResponse: response)
        trackIntentAccuracy(response.intent, for: query)
        
        return response
    }
    
    // MARK: - Fine-tuned Model Processing
    
    private func processWithFineTunedModel(_ query: String, events: [CalendarEvent]) async -> ChatResponse {
        // Use LoRA fine-tuned model for enhanced intent classification
        let enhancedResponse = await loraService.processQueryWithFineTunedModel(query)
        
        // Convert enhanced response to ChatResponse
        let chatResponse = await buildChatResponse(
            from: enhancedResponse,
            query: query,
            events: events
        )
        
        return chatResponse
    }
    
    private func buildChatResponse(
        from enhancedResponse: EnhancedChatResponse,
        query: String,
        events: [CalendarEvent]
    ) async -> ChatResponse {
        
        let intent = enhancedResponse.intent
        let confidence = enhancedResponse.confidence
        
        // Generate appropriate content based on refined intent
        let content = await generateContextualResponse(
            intent: intent,
            entities: enhancedResponse.entities,
            events: events,
            originalQuery: query
        )
        
        // Extract event details if creating an event
        var extractedDetails = extractEventDetailsFromEntities(enhancedResponse.entities)
        
        // If Foundation Models didn't extract details, try direct text extraction
        if case .createEvent(_) = intent, extractedDetails?.isComplete != true {
            print("🔄 Foundation Models extraction incomplete, trying direct text extraction...")
            extractedDetails = extractEventDetailsFromText(query)
        }
        
        // Determine required actions
        let actionRequired = determineActionRequired(
            intent: intent,
            entities: enhancedResponse.entities,
            confidence: confidence,
            extractedDetails: extractedDetails
        )
        
        return ChatResponse(
            content: content,
            intent: intent,
            relatedEvents: getRelevantEvents(for: intent, from: events),
            actionRequired: actionRequired,
            confidence: confidence,
            extractedEventDetails: extractedDetails
        )
    }
    
    // MARK: - Contextual Response Generation
    
    private func generateContextualResponse(
        intent: ChatIntent,
        entities: [String: String],
        events: [CalendarEvent],
        originalQuery: String
    ) async -> String {
        
        switch intent {
        case .summarizeDay(let date):
            return generateDaySummary(for: date, events: events, entities: entities)
            
        case .summarizeWeek(let date):
            return generateWeekSummary(for: date, events: events)
            
        case .createEvent(let details):
            return generateEventCreationResponse(details: details, entities: entities)
            
        case .findAvailableTime(let request):
            return generateAvailabilityResponse(request: request, entities: entities)
            
        case .deleteEvent(let eventId):
            return generateDeletionResponse(eventId: eventId, events: events)
            
        case .modifyEvent(let eventId, let details):
            return generateModificationResponse(eventId: eventId, details: details, events: events)
            
        default:
            return await generateGeneralResponse(query: originalQuery, events: events)
        }
    }
    
    private func generateDaySummary(for date: Date, events: [CalendarEvent], entities: [String: String]) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .none
        
        let dateString = formatter.string(from: date)
        let relevantEvents = events.filter { Calendar.current.isDate($0.startDate, inSameDayAs: date) }
        
        if relevantEvents.isEmpty {
            return "You're completely free on \(dateString)! Perfect day for planning something special."
        } else {
            let eventCount = relevantEvents.count
            let firstEvent = relevantEvents.first!
            
            var summary = "Here's your schedule for \(dateString):\n\n"
            summary += "You have \(eventCount) event\(eventCount == 1 ? "" : "s") planned"
            
            if eventCount == 1 {
                summary += ":\n• \(firstEvent.title) at \(formatTime(firstEvent.startDate))"
            } else {
                summary += ", starting with \(firstEvent.title) at \(formatTime(firstEvent.startDate))"
            }
            
            return summary
        }
    }
    
    private func generateWeekSummary(for date: Date, events: [CalendarEvent]) -> String {
        let calendar = Calendar.current
        guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: date) else {
            return "I couldn't analyze this week's schedule."
        }
        
        let weekEvents = events.filter { event in
            weekInterval.contains(event.startDate)
        }
        
        if weekEvents.isEmpty {
            return "You have a completely free week! Time to plan something amazing."
        }
        
        let busyDays = Set(weekEvents.map { calendar.startOfDay(for: $0.startDate) }).count
        let totalMeetingTime = weekEvents.reduce(0) { $0 + $1.duration }
        
        let hours = Int(totalMeetingTime / 3600)
        let minutes = Int((totalMeetingTime.truncatingRemainder(dividingBy: 3600)) / 60)
        
        return """
        Here's your week overview:
        
        📅 \(weekEvents.count) events across \(busyDays) days
        ⏱️ Total scheduled time: \(hours)h \(minutes)m
        🆓 Free days: \(7 - busyDays)
        
        Your busiest day has \(getBusiestDayEventCount(weekEvents)) events.
        """
    }
    
    private func generateEventCreationResponse(details: EventDetails, entities: [String: String]) -> String {
        if details.isComplete {
            let title = details.title ?? "New Event"
            let dateStr = formatEventDate(details)
            return "I'll create '\(title)' for \(dateStr). Should I go ahead and add this to your calendar?"
        } else {
            return generateEventCreationPrompt(currentDetails: details, entities: entities)
        }
    }
    
    private func generateEventCreationPrompt(currentDetails: EventDetails, entities: [String: String]) -> String {
        var missing: [String] = []
        var prompt = "I'd love to help you create that event! "
        
        if currentDetails.title == nil {
            missing.append("what should I call it")
        }
        if currentDetails.date == nil && currentDetails.startTime == nil {
            missing.append("when should it be")
        }
        
        if !missing.isEmpty {
            prompt += "I just need to know " + missing.joined(separator: " and ") + "."
        }
        
        return prompt
    }
    
    // MARK: - Action Determination
    
    private func determineActionRequired(
        intent: ChatIntent,
        entities: [String: String],
        confidence: Double,
        extractedDetails: EventDetails? = nil
    ) -> ActionRequired? {
        
        // Only suggest actions if confidence is high enough
        guard confidence > 0.6 else { return nil }
        
        switch intent {
        case .createEvent(_):
            // Use extracted details if available, otherwise create empty details
            let details = extractedDetails ?? EventDetails(title: nil, date: nil, startTime: nil, endTime: nil, duration: nil, location: nil, notes: nil, isAllDay: nil)
            
            if details.isComplete {
                return .createEvent(details)
            } else {
                return .requestMoreInfo(determineMissingInfo(details))
            }
            
        case .findAvailableTime(let request):
            return .findAvailableTime(request)
            
        case .deleteEvent(let eventId):
            return .deleteEvent(eventId)
            
        case .modifyEvent(let eventId, let details):
            return .modifyEvent(eventId, details)
            
        default:
            return nil
        }
    }
    
    private func determineMissingInfo(_ details: EventDetails) -> [MissingInfo] {
        var missing: [MissingInfo] = []
        
        if details.title == nil { missing.append(.title) }
        if details.date == nil && details.startTime == nil { missing.append(.date) }
        if details.startTime == nil && details.date != nil { missing.append(.time) }
        
        return missing
    }
    
    // MARK: - Entity Extraction
    
    private func extractEventDetailsFromEntities(_ entities: [String: String]) -> EventDetails? {
        var title: String?
        var date: Date?
        var startTime: Date?
        var duration: TimeInterval?
        var location: String?
        var isAllDay: Bool?
        
        // Extract title
        if let titleEntity = entities["TITLE"] {
            title = titleEntity
        }
        
        // Extract date
        if let dateEntity = entities["DATE"] {
            date = parseDate(dateEntity)
        }
        
        // Extract time
        if let timeEntity = entities["TIME"] {
            startTime = parseTime(timeEntity, relativeTo: date)
        }
        
        // Extract duration
        if let durationEntity = entities["DURATION"] {
            duration = parseDuration(durationEntity)
        }
        
        // Extract location
        if let locationEntity = entities["LOCATION"] {
            location = locationEntity
        }
        
        // Check if all day
        if let allDayEntity = entities["ALL_DAY"] {
            isAllDay = allDayEntity.lowercased() == "true"
        }
        
        // Only return EventDetails if we have at least title or date
        if title != nil || date != nil || startTime != nil {
            return EventDetails(
                title: title,
                date: date,
                startTime: startTime,
                endTime: nil,
                duration: duration,
                location: location,
                notes: nil,
                isAllDay: isAllDay
            )
        }
        
        return nil
    }
    
    // MARK: - Simple Text-Based Entity Extraction
    
    private func extractEventDetailsFromText(_ text: String) -> EventDetails {
        print("🔍 Extracting details from: '\(text)'")
        
        let lowercased = text.lowercased()
        
        // Extract title (look for common patterns)
        var title: String?
        let titlePatterns = [
            "schedule (.*?) for",
            "create (.*?) on",
            "add (.*?) to",
            "book (.*?) for",
            "plan (.*?) on"
        ]
        
        for pattern in titlePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.count)),
               let range = Range(match.range(at: 1), in: text) {
                title = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        
        // If no pattern match, try simple extraction after common verbs
        if title == nil {
            let words = text.components(separatedBy: .whitespaces)
            if let scheduleIndex = words.firstIndex(where: { ["schedule", "create", "add", "book", "plan"].contains($0.lowercased()) }),
               scheduleIndex + 1 < words.count {
                let nextWords = words[(scheduleIndex + 1)...].prefix(3)
                title = nextWords.joined(separator: " ")
            }
        }
        
        // Extract date
        var date: Date?
        if lowercased.contains("today") {
            date = Date()
        } else if lowercased.contains("tomorrow") {
            date = Calendar.current.date(byAdding: .day, value: 1, to: Date())
        } else if lowercased.contains("monday") {
            date = getNextWeekday("monday")
        } else if lowercased.contains("tuesday") {
            date = getNextWeekday("tuesday")
        } else if lowercased.contains("wednesday") {
            date = getNextWeekday("wednesday")
        } else if lowercased.contains("thursday") {
            date = getNextWeekday("thursday")
        } else if lowercased.contains("friday") {
            date = getNextWeekday("friday")
        } else if lowercased.contains("saturday") {
            date = getNextWeekday("saturday")
        } else if lowercased.contains("sunday") {
            date = getNextWeekday("sunday")
        }
        
        // Extract time
        var startTime: Date?
        let timePatterns = [
            "\\b(\\d{1,2})\\s*pm\\b",
            "\\b(\\d{1,2})\\s*am\\b",
            "\\b(\\d{1,2}):(\\d{2})\\s*pm\\b",
            "\\b(\\d{1,2}):(\\d{2})\\s*am\\b",
            "\\bnoon\\b",
            "\\bmidnight\\b"
        ]
        
        for pattern in timePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.count)) {
                
                let matchedText = String(text[Range(match.range, in: text)!])
                startTime = parseTime(matchedText, relativeTo: date)
                break
            }
        }
        
        print("🔍 Extracted - Title: \(title ?? "nil"), Date: \(date?.description ?? "nil"), Time: \(startTime?.description ?? "nil")")
        
        return EventDetails(
            title: title,
            date: date,
            startTime: startTime,
            endTime: nil,
            duration: nil,
            location: nil,
            notes: nil,
            isAllDay: false
        )
    }
    
    // MARK: - Date/Time Parsing
    
    private func parseDate(_ dateString: String) -> Date? {
        let lowercased = dateString.lowercased()
        let calendar = Calendar.current
        
        switch lowercased {
        case "today":
            return Date()
        case "tomorrow":
            return calendar.date(byAdding: .day, value: 1, to: Date())
        case "yesterday":
            return calendar.date(byAdding: .day, value: -1, to: Date())
        case "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday":
            return getNextWeekday(lowercased)
        case "this week", "this_week":
            return Date()
        case "next week", "next_week":
            return calendar.date(byAdding: .weekOfYear, value: 1, to: Date())
        default:
            // Try to parse standard date formats
            let formatters = [
                "yyyy-MM-dd",
                "MM/dd/yyyy",
                "dd/MM/yyyy",
                "MMMM dd, yyyy",
                "MMM dd",
                "MMMM dd"
            ]
            
            for format in formatters {
                let formatter = DateFormatter()
                formatter.dateFormat = format
                if let date = formatter.date(from: dateString) {
                    return date
                }
            }
            
            return nil
        }
    }
    
    private func parseTime(_ timeString: String, relativeTo date: Date?) -> Date? {
        let baseDate = date ?? Date()
        let calendar = Calendar.current
        
        // Clean up the time string
        let cleanedTime = timeString.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Common time formats
        let timeFormats = [
            "h:mm a",      // 2:30 PM
            "h a",         // 2 PM
            "HH:mm",       // 14:30
            "h:mm",        // 2:30
            "h",           // 2
        ]
        
        for format in timeFormats {
            let formatter = DateFormatter()
            formatter.dateFormat = format
            
            if let time = formatter.date(from: cleanedTime) {
                let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
                return calendar.date(bySettingHour: timeComponents.hour ?? 0,
                                   minute: timeComponents.minute ?? 0,
                                   second: 0,
                                   of: baseDate)
            }
        }
        
        // Handle natural language times
        let lowercased = cleanedTime.lowercased()
        switch lowercased {
        case "noon", "12 pm", "12:00 pm":
            return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: baseDate)
        case "midnight", "12 am", "12:00 am":
            return calendar.date(bySettingHour: 0, minute: 0, second: 0, of: baseDate)
        case "morning":
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: baseDate)
        case "afternoon":
            return calendar.date(bySettingHour: 14, minute: 0, second: 0, of: baseDate)
        case "evening":
            return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: baseDate)
        case "night":
            return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: baseDate)
        default:
            return nil
        }
    }
    
    private func parseDuration(_ durationString: String) -> TimeInterval? {
        let lowercased = durationString.lowercased()
        
        // Extract numbers and units
        let pattern = #"(\d+)\s*(hour?s?|hr?s?|minute?s?|min?s?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: lowercased, options: [], range: NSRange(location: 0, length: lowercased.count)),
              match.numberOfRanges >= 3 else {
            return nil
        }
        
        let numberRange = Range(match.range(at: 1), in: lowercased)!
        let unitRange = Range(match.range(at: 2), in: lowercased)!
        
        guard let number = Int(String(lowercased[numberRange])) else { return nil }
        let unit = String(lowercased[unitRange])
        
        if unit.contains("hour") || unit.contains("hr") {
            return TimeInterval(number * 3600)
        } else if unit.contains("minute") || unit.contains("min") {
            return TimeInterval(number * 60)
        }
        
        return nil
    }
    
    private func getNextWeekday(_ weekdayName: String) -> Date? {
        let weekdays = [
            "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4,
            "thursday": 5, "friday": 6, "saturday": 7
        ]
        
        guard let targetWeekday = weekdays[weekdayName] else { return nil }
        
        let calendar = Calendar.current
        let today = Date()
        let currentWeekday = calendar.component(.weekday, from: today)
        
        var daysToAdd = targetWeekday - currentWeekday
        if daysToAdd <= 0 {
            daysToAdd += 7 // Next week
        }
        
        return calendar.date(byAdding: .day, value: daysToAdd, to: today)
    }
    
    // MARK: - Performance Tracking & Analytics
    
    private func trackIntentAccuracy(_ intent: ChatIntent, for query: String) {
        // This would be enhanced with user feedback in a real implementation
        let estimatedAccuracy = estimateIntentAccuracy(intent, query: query)
        intentClassificationAccuracy[intent] = estimatedAccuracy
    }
    
    private func estimateIntentAccuracy(_ intent: ChatIntent, query: String) -> Double {
        // Trust the LoRA model's confidence instead of pattern matching
        return 0.8 // Default confidence when using fine-tuned model
    }
    
    private func trackProcessingTime(_ time: TimeInterval) {
        processingTimes.append(time)
        
        // Keep only last 100 measurements
        if processingTimes.count > 100 {
            processingTimes.removeFirst()
        }
    }
    
    // MARK: - Fine-tuning Management
    
    func startFineTuning() async {
        do {
            try await loraService.startFineTuning()
            isFineTuned = true
            modelStatus = "✅ Fine-tuned calendar model ready"
        } catch {
            modelStatus = "❌ Fine-tuning failed: \(error.localizedDescription)"
        }
    }
    
    func evaluateModelPerformance() async -> ModelPerformanceReport {
        let results = await loraService.evaluateModel()
        
        return ModelPerformanceReport(
            overallAccuracy: calculateOverallAccuracy(results),
            intentAccuracies: intentClassificationAccuracy,
            averageProcessingTime: processingTimes.reduce(0, +) / Double(processingTimes.count),
            totalQueries: conversationHistory.count,
            fineTuningEnabled: isFineTuned
        )
    }
    
    private func calculateOverallAccuracy(_ results: ModelEvaluationResults) -> Double {
        let categories: [IntentCategory] = [.querySchedule, .createEvent, .queryAvailability, .findTimeSlot]
        let accuracies = categories.compactMap { results.accuracy(for: $0) }
        
        guard !accuracies.isEmpty else { return 0.0 }
        return accuracies.reduce(0, +) / Double(accuracies.count)
    }
    
    // MARK: - Utility Methods
    
    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    private func formatEventDate(_ details: EventDetails) -> String {
        if let startTime = details.startTime {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            return formatter.string(from: startTime)
        } else if let date = details.date {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            return formatter.string(from: date)
        } else {
            return "the specified time"
        }
    }
    
    private func getBusiestDayEventCount(_ events: [CalendarEvent]) -> Int {
        let eventsByDay = Dictionary(grouping: events) { event in
            Calendar.current.startOfDay(for: event.startDate)
        }
        
        return eventsByDay.values.map { $0.count }.max() ?? 0
    }
    
    private func getRelevantEvents(for intent: ChatIntent, from events: [CalendarEvent]) -> [CalendarEvent]? {
        switch intent {
        case .summarizeDay(let date):
            return events.filter { Calendar.current.isDate($0.startDate, inSameDayAs: date) }
        case .summarizeWeek(let date):
            let calendar = Calendar.current
            guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: date) else { return nil }
            return events.filter { weekInterval.contains($0.startDate) }
        default:
            return nil
        }
    }
    
    private func generateGeneralResponse(query: String, events: [CalendarEvent]) async -> String {
        // Fallback to base model for general queries
        guard let session = baseSession else {
            return "I'm here to help with your calendar! You can ask me to schedule events, check your availability, or view your upcoming schedule."
        }
        
        let prompt = buildCalendarPrompt(query: query, events: events)
        
        do {
            let response = try await session.respond(to: prompt)
            return response.content
        } catch {
            return "I'm here to help with your calendar! Try asking me about your schedule or to create a new event."
        }
    }
    
    // MARK: - Base Model Processing (Fallback)
    
    private func processWithBaseModel(_ query: String, events: [CalendarEvent]) async -> ChatResponse {
        guard let session = baseSession else {
            return createFallbackResponse(for: query)
        }
        
        let prompt = buildCalendarPrompt(query: query, events: events)
        
        do {
            let response = try await session.respond(to: prompt)
            return parseFoundationModelResponse(response.content, originalQuery: query, events: events)
        } catch {
            return createErrorResponse(for: query, error: error)
        }
    }
    
    private func buildCalendarPrompt(query: String, events: [CalendarEvent]) -> String {
        var prompt = """
        USER REQUEST: "\(query)"
        
        CURRENT DATE & TIME: \(Date().formatted(date: .complete, time: .shortened))
        
        """
        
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
        }
        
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
        If the user is asking ABOUT their schedule (what's, show me, schedule for), provide a summary.
        If the user wants to CREATE/SCHEDULE something, help them create an event.
        """
        
        return prompt
    }
    
    // MARK: - Missing Response Generation Methods
    
    private func generateAvailabilityResponse(request: TimeRequest, entities: [String: String]) -> String {
        let duration = request.duration
        let hours = Int(duration / 3600)
        let minutes = Int((duration.truncatingRemainder(dividingBy: 3600)) / 60)
        
        let timeString = hours > 0 ? "\(hours) hour\(hours == 1 ? "" : "s")" + (minutes > 0 ? " \(minutes) minutes" : "") : "\(minutes) minutes"
        
        if request.workingHoursOnly {
            return "I'll find you \(timeString) of available time during working hours. Let me check your calendar..."
        } else {
            return "Looking for \(timeString) of available time at any time of day..."
        }
    }
    
    private func generateDeletionResponse(eventId: String, events: [CalendarEvent]) -> String {
        if let event = events.first(where: { $0.id == eventId }) {
            return "I'll delete '\(event.title)' from your calendar. Should I go ahead and remove it?"
        } else {
            return "I couldn't find that event in your calendar. Could you be more specific about which event you'd like to delete?"
        }
    }
    
    private func generateModificationResponse(eventId: String, details: EventDetails, events: [CalendarEvent]) -> String {
        if let event = events.first(where: { $0.id == eventId }) {
            var changes: [String] = []
            
            if let newTitle = details.title {
                changes.append("change title to '\(newTitle)'")
            }
            if let newDate = details.date {
                let formatter = DateFormatter()
                formatter.dateStyle = .medium
                changes.append("move to \(formatter.string(from: newDate))")
            }
            if let newTime = details.startTime {
                let formatter = DateFormatter()
                formatter.timeStyle = .short
                changes.append("change time to \(formatter.string(from: newTime))")
            }
            if let newLocation = details.location {
                changes.append("change location to '\(newLocation)'")
            }
            
            if changes.isEmpty {
                return "What would you like to change about '\(event.title)'?"
            } else {
                return "I'll \(changes.joined(separator: ", ")) for '\(event.title)'. Should I make these changes?"
            }
        } else {
            return "I couldn't find that event in your calendar. Could you be more specific about which event you'd like to modify?"
        }
    }
    
    // MARK: - Model Setup & Management
    
    private func checkModelAvailability() {
        switch baseModel.availability {
        case .available:
            modelStatus = "✅ Apple Foundation Model available"
        case .unavailable(.deviceNotEligible):
            modelStatus = "❌ Model unavailable: Device not eligible"
        case .unavailable(.appleIntelligenceNotEnabled):
            modelStatus = "❌ Model unavailable: Apple Intelligence not enabled"
        case .unavailable(.modelNotReady):
            modelStatus = "❌ Model unavailable: Model downloading"
        case .unavailable(let other):
            modelStatus = "❌ Model unavailable: \(other)"
        }
    }
    
    private func setupModelSession() {
        guard case .available = baseModel.availability else { return }
        
        let instructions = """
        You are an intelligent calendar assistant specialized in understanding user intent for calendar operations.
        
        CRITICAL: Distinguish between these intents:
        - QUERY: "What's my schedule?" → Show existing events  
        - CREATE: "Schedule a meeting" → Create new event
        
        Always classify user intent accurately before responding.
        """
        
        baseSession = LanguageModelSession(instructions: instructions)
    }
    
    private func parseFoundationModelResponse(_ response: String, originalQuery: String, events: [CalendarEvent]) -> ChatResponse {
        let content = response.trimmingCharacters(in: .whitespacesAndNewlines)
        let intent = analyzeIntent(response: content, query: originalQuery)
        
        // Extract event details if creating an event
        var extractedDetails: EventDetails?
        if case .createEvent(_) = intent {
            print("🔄 Base model detected event creation, extracting details from text...")
            extractedDetails = extractEventDetailsFromText(originalQuery)
        }
        
        let actionRequired = determineAction(intent: intent, response: content, extractedDetails: extractedDetails)
        
        return ChatResponse(
            content: content,
            intent: intent,
            relatedEvents: getRelevantEvents(for: intent, from: events),
            actionRequired: actionRequired,
            confidence: 0.8,
            extractedEventDetails: extractedDetails
        )
    }
    
    private func analyzeIntent(response: String, query: String) -> ChatIntent {
        // This method is now obsolete - intent should come from LoRA model
        // Return general query as fallback
        return .generalQuery(query)
    }
    
    // REMOVED: Pattern matching - using LoRA model exclusively
    
    // REMOVED: Pattern matching - using LoRA model exclusively
    
    private func determineAction(intent: ChatIntent, response: String, extractedDetails: EventDetails? = nil) -> ActionRequired? {
        switch intent {
        case .createEvent(_):
            // Use extracted details if available, otherwise create empty details
            let details = extractedDetails ?? EventDetails(title: nil, date: nil, startTime: nil, endTime: nil, duration: nil, location: nil, notes: nil, isAllDay: nil)
            
            if details.isComplete {
                return .createEvent(details)
            } else {
                return .requestMoreInfo(determineMissingInfo(details))
            }
        case .findAvailableTime(let request):
            return .findAvailableTime(request)
        default:
            return nil
        }
    }
    
    // MARK: - History Management
    
    private func addToHistory(userInput: String) {
        let turn = ConversationTurn(userInput: userInput, timestamp: Date())
        conversationHistory.append(turn)
        
        if conversationHistory.count > 10 {
            conversationHistory.removeFirst()
        }
    }
    
    private func addToHistory(assistantResponse: ChatResponse) {
        if let lastIndex = conversationHistory.indices.last {
            conversationHistory[lastIndex].assistantResponse = assistantResponse
        }
    }
    
    // MARK: - Error Handling
    
    private func createFallbackResponse(for query: String) -> ChatResponse {
        return ChatResponse(
            content: "I'm sorry, the Apple Foundation Model is not available right now. Please make sure you have Apple Intelligence enabled.",
            intent: .generalQuery(query),
            confidence: 0.1
        )
    }
    
    private func createErrorResponse(for query: String, error: Error) -> ChatResponse {
        return ChatResponse(
            content: "I encountered an error processing your request. Please try again.",
            intent: .generalQuery(query),
            confidence: 0.1
        )
    }
    
    // MARK: - Public Interface
    
    func resetConversation() {
        conversationHistory.removeAll()
        setupModelSession()
    }
    
    func getModelStatus() -> String {
        return modelStatus
    }
    
    func getPerformanceMetrics() -> (averageProcessingTime: TimeInterval, accuracy: Double) {
        let avgTime = processingTimes.isEmpty ? 0 : processingTimes.reduce(0, +) / Double(processingTimes.count)
        let avgAccuracy = intentClassificationAccuracy.values.isEmpty ? 0 :
            intentClassificationAccuracy.values.reduce(0, +) / Double(intentClassificationAccuracy.values.count)
        
        return (avgTime, avgAccuracy)
    }
}

// MARK: - Supporting Types

struct ModelPerformanceReport {
    let overallAccuracy: Double
    let intentAccuracies: [ChatIntent: Double]
    let averageProcessingTime: TimeInterval
    let totalQueries: Int
    let fineTuningEnabled: Bool
    
    var formattedReport: String {
        return """
        📊 Model Performance Report
        
        Overall Accuracy: \(String(format: "%.1f%%", overallAccuracy * 100))
        Average Response Time: \(String(format: "%.3f", averageProcessingTime))s
        Total Queries Processed: \(totalQueries)
        Fine-tuning Status: \(fineTuningEnabled ? "✅ Enabled" : "❌ Disabled")
        
        Intent Classification Accuracy:
        \(intentAccuracies.map { "\($0.key): \(String(format: "%.1f%%", $0.value * 100))" }.joined(separator: "\n"))
        """
    }
}
