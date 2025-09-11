//
//  EnhancedMLService.swift
//  Calendar Chatbot
//
//  Three-stage ML processing: Intent -> Structured Extraction -> Action
//

import Foundation
import FoundationModels

// MARK: - Local Type Definitions (temporary fix for import issues)
struct ConversationContext {
    let pendingAction: PendingAction?
    let lastIntent: String?
    let extractedData: ExtractedCalendarData?
    let timestamp: Date
    let requiresConfirmation: Bool
}

struct PendingAction {
    let actionType: String  // "create_event", "modify_event", etc.
    let actionData: ExtractedCalendarData
    let confirmationMessage: String
}

@MainActor
class EnhancedMLService: ObservableObject {
    
    // MARK: - Properties
    
    private let baseModel = SystemLanguageModel.default
    private var baseSession: LanguageModelSession?
    private let loraService = LoRAFineTuningService()
    
    @Published var isProcessing = false
    @Published var modelStatus: String = "Ready"
    @Published var processingStage: ResponseStage = .structuredExtraction
    
    // Context management
    private var conversationContext: ConversationContext?
    private var conversationHistory: [(query: String, response: ChatResponse?, timestamp: Date)] = []
    
    // MARK: - Initialization
    
    init() {
        setupBaseModel()
    }
    
    private func setupBaseModel() {
        guard case .available = baseModel.availability else {
            modelStatus = "❌ Foundation Models not available"
            return
        }
        
        let instructions = """
        You are a calendar assistant that provides structured JSON responses for calendar operations.
        Always respond with valid JSON in the exact format requested.
        Be precise with date/time extraction and intent classification.
        """
        
        baseSession = LanguageModelSession(instructions: instructions)
        modelStatus = "✅ Foundation Models ready"
    }
    
    // MARK: - Main Processing Pipeline
    
    func processQuery(_ query: String, calendarEvents: [CalendarEvent] = []) async -> ChatResponse {
        isProcessing = true
        defer { isProcessing = false }
        
        print("\n" + String(repeating: "=", count: 80))
        print("🚀 STARTING TWO-STAGE PROCESSING")
        print("Query: '\(query)'")
        print("Available Events: \(calendarEvents.count)")
        print("Has Context: \(conversationContext != nil)")
        if let context = conversationContext {
            print("Context - Pending Action: \(context.pendingAction?.actionType ?? "none")")
            print("Context - Requires Confirmation: \(context.requiresConfirmation)")
        }
        print(String(repeating: "=", count: 80) + "\n")
        
        // Combined Stage: Intent Classification + Data Extraction using Foundation Models
        print("📋 COMBINED STAGE: INTENT CLASSIFICATION + DATA EXTRACTION")
        print("🔄 Using Foundation Models for both intent detection and data extraction...")
        processingStage = .structuredExtraction
        let structuredResponse = await extractStructuredData(
            query: query,
            context: conversationContext,
            events: calendarEvents
        )
        print("✅ Stage 1 Complete - Intent & Data Extraction Complete")
        printStructuredResponse(structuredResponse)
        print("")
        
        // Stage 2: Action Determination and Execution
        print("⚡ STAGE 2: ACTION PROCESSING")
        print("🔄 Switching to action execution stage...")
        processingStage = .actionExecution
        let chatResponse = await processStructuredResponse(
            structuredResponse,
            originalQuery: query,
            events: calendarEvents
        )
        print("✅ Stage 2 Complete - Chat Response Generated")
        printChatResponse(chatResponse)
        print("")
        
        // Update conversation history
        updateConversationHistory(query: query, response: chatResponse, structured: structuredResponse)
        print("💾 Conversation history updated")
        print("📚 Total conversation turns: \(conversationHistory.count)")
        
        print("\n" + String(repeating: "=", count: 80))
        print("✅ TWO-STAGE PROCESSING COMPLETE")
        print(String(repeating: "=", count: 80) + "\n")
        return chatResponse
    }
    
    // MARK: - Removed: LoRA Intent Classification
    // Intent classification now handled directly by Foundation Models in extractStructuredData
    
    // MARK: - Combined: Intent Classification + Data Extraction
    
    private func extractStructuredData(
        query: String,
        context: ConversationContext?,
        events: [CalendarEvent]
    ) async -> CalendarStructuredResponse {
        
        print("📋 Intent Classification + Data Extraction Starting...")
        print("📅 Available events: \(events.count)")
        print("🧠 Has context: \(context != nil)")
        
        guard let session = baseSession else {
            print("❌ No Foundation Models session available - using fallback")
            return createFallbackStructuredResponse(query: query)
        }
        
        print("✅ Foundation Models session available")
        
        let prompt = buildStructuredExtractionPrompt(
            query: query,
            context: context,
            events: events
        )
        
        print("📝 Generated Prompt:")
        print("---")
        print(prompt)
        print("---")
        
        do {
            print("🤖 Sending prompt to Foundation Models...")
            let response = try await session.respond(to: prompt)
            print("✅ Raw Foundation Models Response:")
            print("---")
            print(response.content)
            print("---")
            
            print("🔄 Parsing JSON response...")
            let parsedResponse = try parseJSONResponse(response.content, query: query)
            print("✅ JSON parsing successful")
            return parsedResponse
        } catch {
            print("❌ Structured extraction failed: \(error)")
            print("🔄 Using fallback response")
            return createFallbackStructuredResponse(query: query)
        }
    }
    
    private func buildStructuredExtractionPrompt(
        query: String,
        context: ConversationContext?,
        events: [CalendarEvent]
    ) -> String {
        
        let currentDate = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d, yyyy 'at' h:mm a"
        let currentTimeString = formatter.string(from: currentDate)
        
        var prompt = """
        Analyze this calendar request and extract structured information:
        
        User Request: "\(query)"
        Current time: \(currentTimeString)
        
        """
        
        // Add events context if available
        if !events.isEmpty {
            prompt += "Your current events (for context):\n"
            for event in events.prefix(3) {
                prompt += "- \(event.title): \(event.formattedDateRange)\n"
            }
            prompt += "\n"
        }
        
        prompt += "Determine the correct intent and extract relevant data.\n\n"
        prompt += buildDynamicJSONSchema()
        
        return prompt
    }
    
    private func buildDynamicJSONSchema() -> String {
        let currentDate = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let todayString = formatter.string(from: currentDate)
        
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        let todayReadable = formatter.string(from: currentDate)
        
        return """
        You are a calendar assistant. Today is \(todayReadable) (\(todayString)).
        
        Analyze the request and respond with this JSON structure:
        {
          "intent": "create_event|query_schedule|find_available_time|modify_event|delete_event|confirm_action|cancel_action|general_query",
          "confidence": 0.0_to_1.0,
          "needs_confirmation": true_or_false,
          "extracted_data": {
            "title": "event_title_or_null",
            "start_datetime_iso": "YYYY-MM-DDTHH:mm:ss.000Z_or_null",
            "end_datetime_iso": "YYYY-MM-DDTHH:mm:ss.000Z_or_null",
            "duration_minutes": number_or_null,
            "location": "location_or_null",
            "query_date_iso": "YYYY-MM-DDTHH:mm:ss.000Z_or_null"
          },
          "missing_fields": ["list_of_missing_required_fields"],
          "user_message": "helpful_response_to_user",
          "context_retained": false
        }
        
        CRITICAL: Parse dates and times correctly:
        - "today at 5pm" → "start_datetime_iso": "\(todayString)T17:00:00.000Z"
        - "tomorrow at 9:30am" → calculate tomorrow's date with 09:30 time
        - "dentist appointment at 5pm today" → "start_datetime_iso": "\(todayString)T17:00:00.000Z"
        - Always use 24-hour time in ISO format
        - If no time specified, use null for start_datetime_iso
        
        Guidelines:
        - "Schedule a meeting" = create_event
        - "What's my schedule" = query_schedule  
        - "Yes" or "OK" = confirm_action
        - "No" or "Cancel" = cancel_action
        """
    }
    }
    
    // REMOVED: buildJSONSchema - now using buildDynamicJSONSchema()
    
    private func parseJSONResponse(_ response: String, query: String) throws -> CalendarStructuredResponse {
        let cleanedResponse = response.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Try to extract JSON if response contains extra text
        var jsonString = cleanedResponse
        if let jsonStart = cleanedResponse.firstIndex(of: "{"),
           let jsonEnd = cleanedResponse.lastIndex(of: "}") {
            jsonString = String(cleanedResponse[jsonStart...jsonEnd])
        }
        
        do {
            let data = jsonString.data(using: .utf8)!
            return try JSONDecoder().decode(CalendarStructuredResponse.self, from: data)
        } catch {
            print("⚠️ JSON parsing failed, creating fallback response")
            return createFallbackStructuredResponse(query: query)
        }
    }
    
    // MARK: - Stage 2: Action Processing
    
    private func processStructuredResponse(
        _ structured: CalendarStructuredResponse,
        originalQuery: String,
        events: [CalendarEvent]
    ) async -> ChatResponse {
        
        let intent = structured.calendarIntent
        print("⚡ Action Processing Starting...")
        print("🎯 Processing action for intent: \(intent.rawValue)")
        print("🤔 Needs confirmation: \(structured.needsConfirmation)")
        print("📊 Confidence: \(structured.confidence)")
        print("📋 Has complete event data: \(structured.hasCompleteEventData)")
        print("❌ Missing fields: \(structured.missingFields ?? [])")
        
        // Handle confirmation/cancellation
        if intent == .confirmAction {
            print("✅ Handling user confirmation...")
            return await handleConfirmation(structured, events: events)
        } else if intent == .cancelAction {
            print("❌ Handling user cancellation...")
            return handleCancellation(structured)
        }
        
        // Check if action needs confirmation
        if structured.needsConfirmation && structured.hasCompleteEventData {
            print("🤔 Action needs confirmation - creating confirmation response")
            return createConfirmationResponse(structured)
        }
        
        // Check for missing data  
        if let missingFields = structured.missingFields, !missingFields.isEmpty {
            print("❌ Missing required data - requesting more info")
            print("   Missing: \(missingFields)")
            return createMissingDataResponse(structured, missingFields: missingFields)
        }
        
        // Execute action if data is complete
        print("⚡ Data complete - executing action")
        return await executeAction(structured, events: events)
    }
    
    private func executeAction(_ structured: CalendarStructuredResponse, events: [CalendarEvent]) async -> ChatResponse {
        let intent = structured.calendarIntent
        print("🎯 Executing action for intent: \(intent.rawValue)")
        
        switch intent {
        case .createEvent:
            guard let eventData = structured.extractedData else {
                print("❌ Missing event data for creation")
                return createErrorResponse("Missing event data")
            }
            
            let eventDetails = eventData.toEventDetails()
            print("📅 Event details created: \(eventDetails.title ?? "nil")")
            print("📅 Event is complete: \(eventDetails.isComplete)")
            
            // If event is complete and no confirmation needed, create it directly
            if eventDetails.isComplete && !structured.needsConfirmation {
                print("⚡ Creating event directly (no confirmation needed)")
                return ChatResponse(
                    content: structured.userMessage,
                    intent: .createEvent(eventDetails),
                    actionRequired: .createEvent(eventDetails),
                    confidence: structured.confidence,
                    extractedEventDetails: eventDetails
                )
            } else {
                print("🤔 Event needs confirmation or is incomplete")
                return ChatResponse(
                    content: structured.userMessage,
                    intent: .createEvent(eventDetails),
                    actionRequired: .createEvent(eventDetails), // Provide action so ChatView can handle confirmation
                    confidence: structured.confidence,
                    extractedEventDetails: eventDetails
                )
            }
            
        case .querySchedule:
            return createScheduleQueryResponse(structured, events: events)
            
        case .findAvailableTime:
            return createAvailabilityResponse(structured)
            
        default:
            return ChatResponse(
                content: structured.userMessage,
                intent: .generalQuery(structured.userMessage),
                confidence: structured.confidence
            )
        }
    }
    
    // MARK: - Response Builders
    
    private func createConfirmationResponse(_ structured: CalendarStructuredResponse) -> ChatResponse {
        print("🤔 Creating confirmation response...")
        
        // Store context for confirmation
        if let eventData = structured.extractedData {
            let eventDetails = eventData.toEventDetails()
            
            conversationContext = ConversationContext(
                pendingAction: PendingAction(
                    actionType: structured.intent,
                    actionData: eventData,
                    confirmationMessage: structured.userMessage
                ),
                lastIntent: structured.intent,
                extractedData: eventData,
                timestamp: Date(),
                requiresConfirmation: true
            )
            
            print("💾 Stored pending action in context")
            print("📅 Pending event: \(eventDetails.title ?? "nil")")
            
            return ChatResponse(
                content: structured.userMessage,
                intent: .createEvent(eventDetails),
                actionRequired: nil, // Don't trigger immediate action, wait for confirmation
                confidence: structured.confidence,
                extractedEventDetails: eventDetails
            )
        }
        
        print("❌ No event data to confirm")
        return ChatResponse(
            content: structured.userMessage,
            intent: .generalQuery(structured.userMessage),
            actionRequired: nil,
            confidence: structured.confidence
        )
    }
    
    private func createMissingDataResponse(_ structured: CalendarStructuredResponse, missingFields: [String]) -> ChatResponse {
        print("❌ Creating missing data response for fields: \(missingFields)")
        
        let missingInfo = missingFields.compactMap { field -> MissingInfo? in
            switch field {
            case "title": return .title
            case "start_date", "date": return .date
            case "start_time", "time": return .time
            case "duration": return .duration
            case "location": return .location
            default: return nil
            }
        }
        
        // Create a custom message asking for missing information
        var customMessage = structured.userMessage
        
        // Override with specific missing field questions if Foundation Models didn't ask properly
        if missingFields.contains("title") && missingFields.contains("date") && missingFields.contains("time") {
            customMessage = "I'd be happy to help you schedule an event! I need a few details: What should I call this event, what date, and what time?"
        } else if missingFields.contains("title") {
            customMessage = "What should I call this event?"
        } else if missingFields.contains("date") {
            customMessage = "What date would you like to schedule this for?"
        } else if missingFields.contains("time") {
            customMessage = "What time should this be scheduled?"
        } else if missingFields.count > 1 {
            let fieldNames = missingFields.map { field in
                switch field {
                case "title": return "event title"
                case "date", "start_date": return "date"  
                case "time", "start_time": return "time"
                default: return field
                }
            }
            customMessage = "I need a few more details: \(fieldNames.joined(separator: ", ")). Can you provide those?"
        }
        
        let eventDetails = structured.extractedData?.toEventDetails() ?? 
                          EventDetails(title: nil, date: nil, startTime: nil, endTime: nil, duration: nil, location: nil, notes: nil, isAllDay: nil)
        
        print("📝 Using custom message: '\(customMessage)'")
        
        return ChatResponse(
            content: customMessage,
            intent: .createEvent(eventDetails),
            actionRequired: .requestMoreInfo(missingInfo),
            confidence: structured.confidence,
            extractedEventDetails: eventDetails
        )
    }
    
    // MARK: - Context Management
    
    private func updateConversationHistory(query: String, response: ChatResponse, structured: CalendarStructuredResponse) {
        let turn = (query: query, response: response, timestamp: Date())
        conversationHistory.append(turn)
        
        // Keep last 10 turns
        if conversationHistory.count > 10 {
            conversationHistory.removeFirst()
        }
        
        // Clear context if action was executed
        if response.actionRequired != nil && structured.intent != "confirm_action" {
            conversationContext = nil
        }
    }
    
    // MARK: - Utility Methods
    
    // REMOVED: Pattern matching functions - relying entirely on LoRA model
    
    private func createFallbackStructuredResponse(query: String) -> CalendarStructuredResponse {
        return CalendarStructuredResponse(
            intent: "general_query",
            confidence: 0.5,
            needsConfirmation: false,
            extractedData: nil,
            missingFields: [],
            userMessage: "I need more information to help you with that.",
            contextRetained: false
        )
    }
    
    private func createErrorResponse(_ message: String) -> ChatResponse {
        return ChatResponse(
            content: message,
            intent: .generalQuery(message),
            confidence: 0.1
        )
    }
    
    // MARK: - Placeholder Methods (to be implemented)
    
    private func handleConfirmation(_ structured: CalendarStructuredResponse, events: [CalendarEvent]) async -> ChatResponse {
        print("✅ Handling user confirmation...")
        
        guard let context = conversationContext,
              let pendingAction = context.pendingAction else {
            print("❌ No pending action to confirm")
            return ChatResponse(
                content: "I don't have any pending actions to confirm. What would you like me to help you with?",
                intent: .generalQuery("no pending action"),
                confidence: 1.0
            )
        }
        
        print("📋 Found pending action: \(pendingAction.actionType)")
        
        // Execute the pending action
        switch pendingAction.actionType {
        case "create_event":
            let eventDetails = pendingAction.actionData.toEventDetails()
            print("🎯 Creating confirmed event: \(eventDetails.title ?? "nil")")
            
            // Clear the context since we're executing the action
            conversationContext = nil
            
            return ChatResponse(
                content: "Perfect! I'll create that event for you now.",
                intent: .createEvent(eventDetails),
                actionRequired: .createEvent(eventDetails),
                confidence: 1.0,
                extractedEventDetails: eventDetails
            )
            
        default:
            print("❌ Unknown pending action type: \(pendingAction.actionType)")
            conversationContext = nil
            return createErrorResponse("Unknown action type")
        }
    }
    
    private func handleCancellation(_ structured: CalendarStructuredResponse) -> ChatResponse {
        conversationContext = nil
        return ChatResponse(
            content: "Okay, I've cancelled that action. How else can I help you?",
            intent: .generalQuery("cancelled"),
            confidence: 1.0
        )
    }
    
    private func createScheduleQueryResponse(_ structured: CalendarStructuredResponse, events: [CalendarEvent]) -> ChatResponse {
        print("📅 Creating schedule query response...")
        print("📊 Available events: \(events.count)")
        
        let content: String
        if events.isEmpty {
            content = "You're free! No events scheduled."
        } else {
            let eventCount = events.count
            let eventWord = eventCount == 1 ? "event" : "events"
            content = "Here's your schedule - you have \(eventCount) \(eventWord):"
        }
        
        return ChatResponse(
            content: content,
            intent: .summarizeDay(Date()),
            relatedEvents: events.isEmpty ? nil : events,
            confidence: structured.confidence
        )
    }
    
    private func createAvailabilityResponse(_ structured: CalendarStructuredResponse) -> ChatResponse {
        // Implementation for availability queries
        return createErrorResponse("Availability query handling not yet implemented")
    }
    
    // MARK: - Debug Helper Methods
    
    private func printStructuredResponse(_ response: CalendarStructuredResponse) {
        print("📋 STRUCTURED RESPONSE DETAILS:")
        print("   Intent: \(response.intent)")
        print("   Confidence: \(response.confidence)")
        print("   Needs Confirmation: \(response.needsConfirmation)")
        print("   User Message: '\(response.userMessage)'")
        print("   Missing Fields: \(response.missingFields ?? [])")
        print("   Context Retained: \(response.contextRetained ?? false)")
        
        if let data = response.extractedData {
            print("   📊 EXTRACTED DATA:")
            print("      Title: \(data.title ?? "nil")")
            print("      Start Datetime ISO: \(data.startDatetimeISO ?? "nil")")
            print("      End Datetime ISO: \(data.endDatetimeISO ?? "nil")")
            print("      Duration Minutes: \(data.durationMinutes?.description ?? "nil")")
            print("      Location: \(data.location ?? "nil")")
            print("      Notes: \(data.notes ?? "nil")")
            print("      All Day: \(data.isAllDay?.description ?? "nil")")
            print("      Query Date ISO: \(data.queryDateISO ?? "nil")")
            print("      Event ID: \(data.eventId ?? "nil")")
            print("      Search Criteria: \(data.searchCriteria ?? "nil")")
        } else {
            print("   📊 EXTRACTED DATA: nil")
        }
    }
    
    private func printChatResponse(_ response: ChatResponse) {
        print("💬 CHAT RESPONSE DETAILS:")
        print("   Content: '\(response.content)'")
        print("   Intent: \(response.intent)")
        print("   Confidence: \(response.confidence)")
        print("   Related Events: \(response.relatedEvents?.count ?? 0)")
        
        if let action = response.actionRequired {
            print("   Action Required: \(action.description)")
        } else {
            print("   Action Required: nil")
        }
        
        if let extractedDetails = response.extractedEventDetails {
            print("   📅 EXTRACTED EVENT DETAILS:")
            print("      Title: \(extractedDetails.title ?? "nil")")
            print("      Date: \(extractedDetails.date?.description ?? "nil")")
            print("      Start Time: \(extractedDetails.startTime?.description ?? "nil")")
            print("      End Time: \(extractedDetails.endTime?.description ?? "nil")")
            print("      Duration: \(extractedDetails.duration?.description ?? "nil") seconds")
            print("      Location: \(extractedDetails.location ?? "nil")")
            print("      Notes: \(extractedDetails.notes ?? "nil")")
            print("      All Day: \(extractedDetails.isAllDay?.description ?? "nil")")
            print("      Is Complete: \(extractedDetails.isComplete)")
        } else {
            print("   📅 EXTRACTED EVENT DETAILS: nil")
        }
    }
    
    // MARK: - Public Methods
    
    func resetConversation() {
        print("🔄 Resetting conversation...")
        conversationHistory.removeAll()
        conversationContext = nil
        print("✅ Conversation reset complete")
    }

