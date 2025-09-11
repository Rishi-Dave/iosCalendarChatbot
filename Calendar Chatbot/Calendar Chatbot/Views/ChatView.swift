//
//  ChatView.swift
//  CalendarChatBot
//
//  Updated for Foundation Models Integration
//

import SwiftUI
import Foundation

struct ChatView: View {
    @StateObject private var mlService = EnhancedMLService()
    @StateObject private var calendarService = CalendarService()
    @State private var messages: [ChatMessage] = []
    @State private var messageText = ""
    @State private var isProcessing = false
    @State private var showingPermissionAlert = false
    @State private var showingEventCreationDialog = false
    @State private var pendingEventDetails: EventDetails?
    
    var body: some View {
        NavigationView {
            VStack {
                // Chat Messages
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(messages) { message in
                                MessageBubbleView(message: message)
                                    .id(message.id)
                            }
                            
                            if isProcessing {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            TypingIndicatorView()
                                            Text(getProcessingStageText())
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        
                                        // Show stage progress
                                        ProcessingStageView(currentStage: mlService.processingStage)
                                    }
                                    Spacer()
                                }
                                .padding(.leading)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) { _ in
                        withAnimation {
                            proxy.scrollTo(messages.last?.id, anchor: .bottom)
                        }
                    }
                }
                
                // Message Input
                HStack {
                    TextField("Ask about your calendar...", text: $messageText)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .onSubmit {
                            sendMessage()
                        }
                    
                    Button(action: sendMessage) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundColor(messageText.isEmpty ? .gray : .blue)
                    }
                    .disabled(messageText.isEmpty || isProcessing)
                }
                .padding()
            }
            .navigationTitle("Calendar Assistant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear") {
                        clearConversation()
                    }
                }
            }
        }
        .task {
            await initializeChat()
        }
        .alert("Calendar Permission Required", isPresented: $showingPermissionAlert) {
            Button("Settings") {
                if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settingsUrl)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please enable calendar access in Settings to use this app.")
        }
        .alert("Create Event", isPresented: $showingEventCreationDialog) {
            Button("Create") {
                confirmEventCreation()
            }
            Button("Cancel", role: .cancel) {
                cancelEventCreation()
            }
        } message: {
            if let details = pendingEventDetails {
                Text("Create '\(details.title ?? "Event")' for \(formatEventTime(details))?")
            } else {
                Text("Create this event?")
            }
        }
    }
    
    // MARK: - Methods
    
    private func initializeChat() async {
        print("🚀 Initializing chat...")
        print("📅 Current calendar access: \(calendarService.hasAccess)")
        
        // Check calendar permission
        if !calendarService.hasAccess {
            print("📅 Requesting calendar access...")
            let granted = await calendarService.requestAccess()
            print("📅 Access granted: \(granted)")
            if !granted {
                showingPermissionAlert = true
                return
            }
        }
        
        // Add welcome message
        let welcomeMessage = ChatMessage(
            content: "Hello! I'm your intelligent calendar assistant powered by Apple's Foundation Models. I understand natural language, so you can talk to me like a personal assistant.\n\nTry asking:\n• \"Schedule lunch with Sarah tomorrow at noon\"\n• \"What's on my calendar today?\"\n• \"Find me time for a 2-hour meeting this week\"\n• \"Move my dentist appointment to Thursday\"\n\nHow can I help you today?",
            isUser: false
        )
        messages.append(welcomeMessage)
    }
    
    private func sendMessage() {
        guard !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        let userMessage = ChatMessage(content: messageText, isUser: true)
        messages.append(userMessage)
        
        let query = messageText
        messageText = ""
        
        Task {
            await processMessage(query)
        }
    }
    
    @MainActor
    private func processMessage(_ query: String) async {
        isProcessing = true
        
        // Get relevant calendar events for context
        let relevantEvents = await getRelevantCalendarEvents(for: query)
        
        // Process with Foundation Models
        let response = await mlService.processQuery(query, calendarEvents: relevantEvents)
        
        // Convert to ChatMessage and add to conversation
        let chatMessage = createChatMessage(from: response)
        messages.append(chatMessage)
        
        // Handle any required actions
        await handleResponse(response)
        
        isProcessing = false
    }
    
    private func getRelevantCalendarEvents(for query: String) async -> [CalendarEvent] {
        let lowercased = query.lowercased()
        
        if lowercased.contains("today") {
            return await calendarService.fetchTodaysEvents()
        } else if lowercased.contains("tomorrow") {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            let startOfDay = Calendar.current.startOfDay(for: tomorrow)
            let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay) ?? tomorrow
            return await calendarService.fetchEvents(from: startOfDay, to: endOfDay)
        } else if lowercased.contains("week") {
            return await calendarService.fetchThisWeeksEvents()
        } else {
            // Default to today's events for context
            return await calendarService.fetchTodaysEvents()
        }
    }
    
    private func createChatMessage(from response: ChatResponse) -> ChatMessage {
        var messageType: MessageType = .text
        
        // Determine message type based on response
        if let events = response.relatedEvents, !events.isEmpty {
            messageType = .eventList(events)
        }
        
        if let action = response.actionRequired {
            switch action {
            case .createEvent(_):
                messageType = .suggestion(["Yes, create it", "No, cancel", "Modify details"])
            case .findAvailableTime(_):
                messageType = .loading
            default:
                break
            }
        }
        
        return ChatMessage(
            content: response.content,
            isUser: false,
            relatedEvents: response.relatedEvents,
            messageType: messageType
        )
    }
    
    private func handleResponse(_ response: ChatResponse) async {
        print("🎯 AI Response - Intent: \(response.intent)")
        print("🎯 AI Response - Action Required: \(response.actionRequired?.description ?? "none")")
        print("🎯 AI Response - Confidence: \(response.confidence)")
        
        guard let action = response.actionRequired else { 
            print("🎯 No action required, just showing response")
            return 
        }
        
        switch action {
        case .createEvent(let eventDetails):
            print("🎯 Handling event creation...")
            await handleEventCreation(eventDetails, from: response)
            
        case .findAvailableTime(let request):
            print("🎯 Handling available time search...")
            await handleAvailableTimeSearch(request)
            
        case .requestMoreInfo(_):
            print("🎯 Requesting more info from user")
            // Already handled by the response content
            break
            
        default:
            print("🎯 Other action: \(action)")
            break
        }
    }
    
    private func handleEventCreation(_ eventDetails: EventDetails, from response: ChatResponse) async {
        // Use extracted details from Foundation Model if available
        let details = response.extractedEventDetails ?? eventDetails
        
        if details.isComplete {
            pendingEventDetails = details
            showingEventCreationDialog = true
        }
        // If not complete, the response content will ask for more info
    }
    
    private func handleAvailableTimeSearch(_ request: TimeRequest) async {
        let startDate = request.preferredDate ?? Date()
        let endDate = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: startDate) ?? startDate
        
        let availableSlots = await calendarService.findAvailableSlots(
            duration: request.duration,
            between: startDate,
            and: endDate,
            workingHoursOnly: request.excludeWeekends
        )
        
        let responseMessage: ChatMessage
        
        if availableSlots.isEmpty {
            responseMessage = ChatMessage(
                content: "I couldn't find any available slots for that duration in the next week. Would you like me to check a longer time period or consider shorter durations?",
                isUser: false
            )
        } else {
            let durationText = formatDuration(request.duration)
            let firstFew = Array(availableSlots.prefix(3))
            
            var content = "I found several \(durationText) time slots available:\n\n"
            
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            
            for slot in firstFew {
                content += "• \(formatter.string(from: slot.start))\n"
            }
            
            if availableSlots.count > 3 {
                content += "\nAnd \(availableSlots.count - 3) more slots. Would you like me to schedule something in one of these times?"
            }
            
            responseMessage = ChatMessage(
                content: content,
                isUser: false,
                messageType: .availableTimeSlots(availableSlots)
            )
        }
        
        // Update the last message (which was the loading message)
        if let lastIndex = messages.indices.last,
           case .loading = messages[lastIndex].messageType {
            messages[lastIndex] = responseMessage
        } else {
            messages.append(responseMessage)
        }
    }
    
    private func confirmEventCreation() {
        guard let eventDetails = pendingEventDetails else { return }
        
        Task {
            await createEventFromDetails(eventDetails)
            pendingEventDetails = nil
        }
    }
    
    private func cancelEventCreation() {
        pendingEventDetails = nil
        
        let cancelMessage = ChatMessage(
            content: "Okay, I won't create that event. Is there anything else I can help you with?",
            isUser: false
        )
        messages.append(cancelMessage)
    }
    
    private func createEventFromDetails(_ eventDetails: EventDetails) async {
        isProcessing = true
        
        let title = eventDetails.title ?? "New Event"
        let startDate = eventDetails.startTime ?? eventDetails.date ?? Date()
        let endDate: Date
        
        if let endTime = eventDetails.endTime {
            endDate = endTime
        } else if let duration = eventDetails.duration {
            endDate = startDate.addingTimeInterval(duration)
        } else {
            endDate = startDate.addingTimeInterval(3600) // Default 1 hour
        }
        
        print("🤖 Creating event with details:")
        print("   Title: \(title)")
        print("   Start: \(startDate)")
        print("   End: \(endDate)")
        print("   Notes: \(eventDetails.notes ?? "none")")
        print("   Location: \(eventDetails.location ?? "none")")
        print("   All Day: \(eventDetails.isAllDay ?? false)")
        
        let result = await calendarService.createEvent(
            title: title,
            startDate: startDate,
            endDate: endDate,
            notes: eventDetails.notes,
            location: eventDetails.location,
            isAllDay: eventDetails.isAllDay ?? false
        )
        
        let responseMessage: ChatMessage
        
        switch result {
        case .success(let event):
            responseMessage = ChatMessage(
                content: "Perfect! I've created '\(event.title)' for \(event.formattedDateRange). It's now in your calendar.",
                isUser: false,
                relatedEvents: [event],
                messageType: .eventCreated(event)
            )
            
        case .failure(let error):
            responseMessage = ChatMessage(
                content: "I'm sorry, I couldn't create the event. \(error.localizedDescription)",
                isUser: false,
                messageType: .error(error.localizedDescription)
            )
        }
        
        messages.append(responseMessage)
        isProcessing = false
    }
    
    private func clearConversation() {
        messages.removeAll()
        mlService.resetConversation()
        
        Task {
            await initializeChat()
        }
    }
    
    // MARK: - Utility Methods
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration / 3600)
        let minutes = Int((duration.truncatingRemainder(dividingBy: 3600)) / 60)
        
        if hours > 0 {
            if minutes > 0 {
                return "\(hours) hour\(hours == 1 ? "" : "s") and \(minutes) minute\(minutes == 1 ? "" : "s")"
            } else {
                return "\(hours) hour\(hours == 1 ? "" : "s")"
            }
        } else {
            return "\(minutes) minute\(minutes == 1 ? "" : "s")"
        }
    }
    
    private func formatEventTime(_ eventDetails: EventDetails) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        
        if let startTime = eventDetails.startTime {
            return formatter.string(from: startTime)
        } else if let date = eventDetails.date {
            return formatter.string(from: date)
        } else {
            return "the specified time"
        }
    }
    
    private func getProcessingStageText() -> String {
        switch mlService.processingStage {
        case .intentClassification:
            return "Understanding your request..."
        case .structuredExtraction:
            return "Extracting details..."
        case .actionExecution:
            return "Processing action..."
        }
    }
}

// MARK: - Processing Stage View

struct ProcessingStageView: View {
    let currentStage: ResponseStage
    
    var body: some View {
        HStack(spacing: 8) {
            StageIndicator(
                stage: .intentClassification,
                currentStage: currentStage,
                title: "Intent",
                icon: "brain.head.profile"
            )
            
            StageConnector()
            
            StageIndicator(
                stage: .structuredExtraction,
                currentStage: currentStage,
                title: "Extract",
                icon: "doc.text.magnifyingglass"
            )
            
            StageConnector()
            
            StageIndicator(
                stage: .actionExecution,
                currentStage: currentStage,
                title: "Action",
                icon: "checkmark.circle"
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.gray.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct StageIndicator: View {
    let stage: ResponseStage
    let currentStage: ResponseStage
    let title: String
    let icon: String
    
    private var isActive: Bool {
        switch (stage, currentStage) {
        case (.intentClassification, .intentClassification),
             (.structuredExtraction, .structuredExtraction),
             (.actionExecution, .actionExecution):
            return true
        default:
            return false
        }
    }
    
    private var isCompleted: Bool {
        switch (stage, currentStage) {
        case (.intentClassification, .structuredExtraction),
             (.intentClassification, .actionExecution),
             (.structuredExtraction, .actionExecution):
            return true
        default:
            return false
        }
    }
    
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundColor(isCompleted ? .green : (isActive ? .blue : .gray))
                .scaleEffect(isActive ? 1.2 : 1.0)
                .animation(.easeInOut(duration: 0.3), value: isActive)
            
            Text(title)
                .font(.caption2)
                .foregroundColor(isCompleted ? .green : (isActive ? .blue : .gray))
        }
    }
}

struct StageConnector: View {
    var body: some View {
        Rectangle()
            .fill(Color.gray.opacity(0.3))
            .frame(width: 20, height: 1)
    }
}

// MARK: - Supporting Views (Keep your existing ones)

struct MessageBubbleView: View {
    let message: ChatMessage
    
    var body: some View {
        HStack {
            if message.isUser {
                Spacer()
                Text(message.content)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity * 0.8, alignment: .trailing)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(message.content)
                        .padding()
                        .background(Color.gray.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    
                    // Show related events if any
                    if let events = message.relatedEvents, !events.isEmpty {
                        ForEach(events.prefix(3)) { event in
                            EventCardView(event: event)
                        }
                        
                        if events.count > 3 {
                            Text("And \(events.count - 3) more events...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity * 0.8, alignment: .leading)
                Spacer()
            }
        }
    }
}

struct EventCardView: View {
    let event: CalendarEvent
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(event.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if event.isInProgress {
                    Text("NOW")
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
            
            HStack {
                Image(systemName: "clock")
                    .foregroundColor(.secondary)
                Text(event.formattedDateRange)
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                if let location = event.location {
                    Image(systemName: "location")
                        .foregroundColor(.secondary)
                    Text(location)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding()
        .background(Color.blue.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct TypingIndicatorView: View {
    @State private var animationAmount = 0.0
    
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Color.gray)
                    .frame(width: 8, height: 8)
                    .scaleEffect(animationAmount)
                    .animation(
                        Animation.easeInOut(duration: 0.6)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.2),
                        value: animationAmount
                    )
            }
        }
        .padding()
        .background(Color.gray.opacity(0.2))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onAppear {
            animationAmount = 1.0
        }
    }
}

#Preview {
    ChatView()
}
