import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Chat thread (or Bexson's open questions) with the composer pinned to the bottom.
struct ChatView: View {
    enum Mode { case thread, questions }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let mode: Mode
    var chat: ChatModel = .shared

    @FocusState private var composerFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "Chat", onBack: { router.back() })

            Group {
                switch mode {
                case .thread: ThreadList(chat: chat)
                case .questions: QuestionsList()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            // Tapping anywhere outside the message field closes the keyboard.
            .simultaneousGesture(TapGesture().onEnded { composerFocused = false })

            Composer(chat: chat, focused: $composerFocused)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
        .onChange(of: chat.replyingTo?.id, initial: true) { _, id in
            // Next run loop, so the tap that started the reply can't immediately close the keyboard.
            if id != nil { Task { @MainActor in composerFocused = true } }
        }
        .task {
            if let draft = router.chatDraft {
                chat.draft = draft
                router.chatDraft = nil
            }
            await chat.loadLatest(app: model)
        }
    }
}

// MARK: - Thread

private struct ThreadList: View {
    @Environment(AppModel.self) private var model
    let chat: ChatModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 36) {
                    if chat.items.isEmpty {
                        EmptyThread()
                    }
                    ForEach(Array(chat.items.enumerated()), id: \.element.id) { index, item in
                        if startsNewDay(at: index) {
                            Text(DateText.relativeDay(item.date))
                                .bxType(.meta)
                                .foregroundStyle(Color.bxMuted)
                                .frame(maxWidth: .infinity)
                                .accessibilityAddTraits(.isHeader)
                        }
                        switch item.role {
                        case .user: UserMessage(item: item)
                        case .assistant: BexsonMessage(item: item, chat: chat)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.items.last?.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: chat.items.count) { _, _ in
                withAnimation(Motion.dim) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }
}

extension ThreadList {
    /// One continuous chat spans days: show "Today" / "Yesterday" / "Nov 20" where the day changes.
    fileprivate func startsNewDay(at index: Int) -> Bool {
        let items = chat.items
        guard index < items.count else { return false }
        guard index > 0 else { return true }
        return !Calendar.current.isDate(items[index].date, inSameDayAs: items[index - 1].date)
    }
}

private struct EmptyThread: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BexsonHeader(detail: nil)
            Text("Ask about the family, or tell me something to remember. I can add to-dos too.")
                .font(.geist(16, relativeTo: .body))
                .lineSpacing(4)
                .foregroundStyle(Color.bxInk72)
            if !model.openQuestions.isEmpty {
                Button { router.go(.questions) } label: {
                    QuestionBadge(count: model.openQuestions.count)
                        .frame(minHeight: Spacing.tapTarget)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct UserMessage: View {
    @Environment(AppModel.self) private var model
    let item: ChatModel.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let me = model.me { PersonAvatar(person: me, size: 20) }
                Text(model.me?.displayName ?? "You").font(.geist(14, .medium, relativeTo: .subheadline))
                Text(DateText.time(item.date)).bxType(.meta).foregroundStyle(Color.bxMuted)
            }
            .foregroundStyle(Color.bxInk)
            Text(item.text)
                .font(.geist(16, relativeTo: .body))
                .lineSpacing(4)
                .foregroundStyle(Color.bxInk)
                .textSelection(.enabled)
            if !item.attachmentLabels.isEmpty {
                Text(item.attachmentLabels.joined(separator: " · "))
                    .bxType(.meta).foregroundStyle(Color.bxMuted)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .bxPill(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .padding(.horizontal, -12)
        .accessibilityElement(children: .combine)
    }
}

struct BexsonHeader: View {
    let detail: String?

    var body: some View {
        HStack(spacing: 8) {
            BexsonMark(size: 20)
            Text("Bexson").font(.geist(14, .medium, relativeTo: .subheadline)).foregroundStyle(Color.bxInk)
            if let detail { Text(detail).bxType(.meta).foregroundStyle(Color.bxMuted) }
        }
    }
}

private struct BexsonMessage: View {
    @Environment(AppModel.self) private var model
    let item: ChatModel.Item
    let chat: ChatModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BexsonHeader(detail: DateText.time(item.date))

            ForEach(item.notices, id: \.self) { notice in
                Text(notice).bxType(.meta).foregroundStyle(Color.bxMuted)
            }

            if item.text.isEmpty && item.isStreaming {
                TypingDots()
            } else if !item.text.isEmpty {
                Text(CitationText.render(item.text, citations: item.citations, streaming: item.isStreaming))
                    .font(.geist(16, relativeTo: .body))
                    .lineSpacing(5)
                    .foregroundStyle(Color.bxInk)
                    .textSelection(.enabled)
            }

            if !item.citations.isEmpty && !item.isStreaming {
                SourcesList(citations: item.citations)
            }

            ForEach(item.todoIDs.filter { item.undoneTodoIDs.contains($0) }, id: \.self) { _ in
                MutedActionLine(text: "To-do removed", action: nil) {}
            }
            ForEach(item.todoIDs.filter { !item.undoneTodoIDs.contains($0) && model.todo($0) != nil }, id: \.self) { todoID in
                ChatTodoCard(todoID: todoID)
                    // Same outer edges as the user's message cards.
                    .padding(.horizontal, -12)
                    .padding(.bottom, 4)
                MutedActionLine(text: "To-do added", action: "Undo") {
                    chat.undoTodo(todoID, in: item.id, app: model)
                }
            }

            ForEach(item.questionIDs, id: \.self) { questionID in
                if let question = model.openQuestions.first(where: { $0.id == questionID }) {
                    QuestionCard(question: question)
                }
            }

            ForEach(item.memoryUpdates, id: \.factId) { update in
                if item.undoneFactIDs.contains(update.factId) {
                    MutedActionLine(text: "Forgotten · \(update.statement)", action: nil) {}
                } else {
                    MutedActionLine(text: "Memory updated · \(update.statement)", action: "Undo") {
                        chat.undoMemory(update.factId, in: item.id, app: model)
                    }
                }
            }

            if let error = item.error {
                Text(error)
                    .font(.geist(14, relativeTo: .footnote))
                    .foregroundStyle(Color.bxDueOverdue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Memory updated · … · Undo" — muted, 12pt, one line.
private struct MutedActionLine: View {
    let text: String
    let action: String?
    let onAction: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.bxMuted)
                .accessibilityHidden(true)
            Text(text)
                .font(.geist(12, relativeTo: .caption))
                .foregroundStyle(Color.bxMuted)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action: onAction) {
                    Text(action)
                        .font(.geist(12, relativeTo: .caption))
                        .underline()
                        .foregroundStyle(Color.bxMuted)
                        .padding(.horizontal, 4)
                        .frame(minWidth: Spacing.tapTarget, minHeight: 32)
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(action): \(text)")
            }
        }
        .frame(minHeight: 28)
    }
}

private struct SourcesList: View {
    let citations: [BexsonAPI.Citation]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sources · \(citations.count)")
                .font(.geistMono(10, relativeTo: .caption2))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(Color.bxMuted)
                .padding(.top, 4)
                .padding(.bottom, 2)
            ForEach(citations.sorted { $0.n < $1.n }, id: \.n) { citation in
                HStack(spacing: 8) {
                    CiteBadge(n: citation.n, size: 16)
                    Text(citation.label)
                        .font(.geist(13, relativeTo: .footnote))
                        .foregroundStyle(Color.bxInk72)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let date = citation.date.flatMap({ DayString.date(from: $0) }) {
                        Text(DateText.relativeDay(date)).bxType(.meta).foregroundStyle(Color.bxMuted)
                    }
                }
                .frame(minHeight: 26)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A to-do Bexson created, editable in place.
private struct ChatTodoCard: View {
    @Environment(AppModel.self) private var model
    let todoID: UUID
    @State private var showsWhen = false

    var body: some View {
        if let current = model.todo(todoID) {
            TodoCard(todo: Binding { model.todo(todoID) ?? current } set: { model.edit($0) },
                     inChat: true, onPickDate: { showsWhen = true }, onClose: { model.commit(todoID) })
                .sheet(isPresented: $showsWhen, onDismiss: { model.commit(todoID) }) {
                    WhenSheet(todo: Binding { model.todo(todoID) ?? current } set: { model.edit($0) },
                              onClose: { showsWhen = false })
                        .padding(.horizontal, 12)
                        .presentationDetents([.large])
                        .presentationBackground(Color.bxSheetScrim)
                }
        }
    }
}

private struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(Color.bxMuted).frame(width: 6, height: 6)
                    .opacity(reduceMotion ? 0.6 : (phase ? 1 : 0.3))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: phase)
            }
        }
        .frame(minHeight: 24)
        .onAppear { phase = true }
        .accessibilityLabel("Bexson is writing")
    }
}

// MARK: - Questions

private struct QuestionsList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                let questions = model.openQuestions
                BexsonHeader(detail: questions.count == 1 ? "1 question" : "\(questions.count) questions")
                    .padding(.horizontal, 4)
                Text(intro(questions.count))
                    .font(.geist(17, relativeTo: .body))
                    .lineSpacing(4)
                    .foregroundStyle(Color.bxInk)
                    .padding(.horizontal, 4)
                ForEach(questions) { question in
                    QuestionCard(question: question)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .animation(Motion.sheet, value: model.openQuestions.map(\.id))
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.refreshQuestions() }
    }

    private func intro(_ count: Int) -> String {
        switch count {
        case 0: "Nothing to check right now."
        case 1: "One thing to check before I remember it."
        case 2: "Two things to check before I remember them."
        default: "\(count) things to check before I remember them."
        }
    }
}

/// "Which is right?" / "Okay to save?" card with option buttons.
struct QuestionCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let question: MemoryQuestion
    var chat: ChatModel = .shared
    @State private var isResolving = false
    /// Horizontal drag; a left swipe past the threshold slides the card away and dismisses it.
    /// Live drag; @GestureState snaps back on its own if the gesture is cancelled
    /// (e.g. the list takes over a diagonal drag), so a card can't get stuck half-swiped.
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.3, dampingFraction: 0.8)))
    private var liveDragX: CGFloat = 0
    /// Set once a swipe commits: slides the card off-screen.
    @State private var dismissX: CGFloat = 0
    @State private var isSwipingAway = false
    private var dragX: CGFloat { isSwipingAway ? dismissX : liveDragX }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Color.bxAccent).frame(width: 6, height: 6).accessibilityHidden(true)
                Text(question.heading).bxType(.label).foregroundStyle(Color.bxMuted)
            }
            .accessibilityAddTraits(.isHeader)
            Text(question.prompt)
                .font(.geist(17, relativeTo: .body))
                .lineSpacing(3)
                .foregroundStyle(Color.bxInk)
            if let source = question.sourceLine {
                Text(source).bxType(.meta).foregroundStyle(Color.bxMuted)
            }
            HStack(alignment: .top, spacing: 6) {
                FlowRow(spacing: 6) {
                    ForEach(Array(answerOptions.enumerated()), id: \.element.id) { index, option in
                        OptionButton(title: option.label, primary: index == 0) { answer(option.id) }
                            .disabled(isResolving)
                    }
                }
                Spacer(minLength: 0)
                Button { answer("dismiss") } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.bxMuted)
                        .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isResolving)
                .accessibilityLabel("Dismiss")
                .accessibilityHint("Keeps what Bexson already knows and saves nothing new")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .bxPill(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .bxCardLift()
        .opacity(isSwipingAway ? 1 : (isResolving ? 0.6 : 1))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        // Tapping the card (not a button) answers it in Chat, in your own words.
        .onTapGesture { replyInChat() }
        .offset(x: dragX)
        .opacity(1 - min(0.6, Double(-dragX) / 600))
        .simultaneousGesture(swipeToDismiss)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Reply in Chat") { replyInChat() }
        .accessibilityAction(named: "Dismiss") { answer("dismiss") }
    }

    private var swipeToDismiss: some Gesture {
        DragGesture(minimumDistance: 16)
            .updating($liveDragX) { value, state, _ in
                guard !isResolving, !isSwipingAway else { return }
                let dx = value.translation.width, dy = value.translation.height
                guard abs(dx) > abs(dy) else { return }
                // Left only; a little rubber band to the right.
                state = dx < 0 ? dx : dx / 6
            }
            .onEnded { value in
                guard !isResolving, !isSwipingAway else { return }
                let farEnough = value.translation.width < -110 || value.predictedEndTranslation.width < -260
                guard farEnough, abs(value.translation.width) > abs(value.translation.height) else { return }
                dismissX = value.translation.width
                isSwipingAway = true
                withAnimation(.easeIn(duration: 0.22)) { dismissX = -520 }
                Task {
                    try? await Task.sleep(for: .milliseconds(220))
                    answer("dismiss")
                }
            }
    }

    private func replyInChat() {
        guard !isResolving, !isSwipingAway else { return }
        chat.reply(to: question)
        router.go(.chat)
    }

    /// "Don't save" / "Not now" are covered by the × so the answers fit on one line.
    private var answerOptions: [MemoryQuestion.Option] {
        question.options.filter { $0.id != "skip" && $0.id != "dismiss" }
    }

    private func answer(_ choice: String) {
        isResolving = true
        Task {
            await model.resolve(question, choice: choice)
            isResolving = false
        }
    }
}

// MARK: - Composer

private struct Composer: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let chat: ChatModel
    var focused: FocusState<Bool>.Binding
    @State private var photoItem: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var showsFileImporter = false
    @State private var dictationHint = false

    var body: some View {
        @Bindable var chat = chat
        VStack(alignment: .leading, spacing: 8) {
            if let question = chat.replyingTo {
                HStack(alignment: .top, spacing: 8) {
                    Rectangle().fill(Color.bxAccent).frame(width: 2).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Replying to Bexson's question")
                            .bxType(.meta).foregroundStyle(Color.bxMuted)
                        Text(question.prompt)
                            .font(.geist(14, relativeTo: .footnote))
                            .foregroundStyle(Color.bxInk72)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Button { chat.replyingTo = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.bxMuted)
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop replying to this question")
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            if !chat.pending.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(chat.pending) { item in
                            HStack(spacing: 6) {
                                if item.isUploading { ProgressView().controlSize(.mini) }
                                Text(item.label).font(.geist(13, relativeTo: .footnote))
                                Button { chat.removePending(item.id) } label: {
                                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                                        .frame(width: 28, height: 28).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(item.label)")
                            }
                            .foregroundStyle(Color.bxInk)
                            .padding(.leading, 10)
                            .padding(.trailing, 2)
                            .frame(minHeight: 30)
                            .background(Color.bxDeep, in: Capsule())
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }

            TextField("Ask, or tell Bexson something", text: $chat.draft, axis: .vertical)
                .font(.geist(18, relativeTo: .body))
                .lineSpacing(3)
                .foregroundStyle(Color.bxInk)
                .lineLimit(1...6)
                .focused(focused)
                .tint(.bxAccent)

            if dictationHint {
                Text("Tap the microphone on the keyboard to dictate.")
                    .bxType(.meta).foregroundStyle(Color.bxMuted)
            }

            HStack(spacing: 2) {
                Menu {
                    Button { showsPhotoPicker = true } label: { Label("Photo", systemImage: "photo") }
                    Button { showsFileImporter = true } label: { Label("PDF", systemImage: "doc") }
                } label: {
                    ComposerTool(title: "Attach", systemImage: "paperclip")
                }
                .accessibilityLabel("Attach a photo or PDF")

                Button {
                    focused.wrappedValue = true
                    dictationHint = true
                } label: {
                    ComposerTool(title: "Dictate", systemImage: "mic")
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the keyboard; use its microphone to dictate")

                Spacer()

                Button { send() } label: {
                    Text("Send")
                        .font(.geist(16, .medium, relativeTo: .body))
                        .foregroundStyle(Color.bxOnAccent)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 40)
                        .background(Color.bxAccent, in: Capsule())
                        .frame(minHeight: Spacing.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .disabled(!chat.canSend)
                .opacity(chat.canSend ? 1 : 0.5)
            }
            .padding(.leading, -6)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.composer, style: .continuous))
        .bxPill(RoundedRectangle(cornerRadius: Radius.composer, style: .continuous))
        .bxCardLift()
        .photosPicker(isPresented: $showsPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = ChatModel.photoJPEG(from: data) else {
                    model.errorMessage = "That photo couldn't be read."
                    return
                }
                await chat.attach(data: jpeg, kind: "photo", ext: "jpg", label: "Photo", contentType: "image/jpeg", app: model)
            }
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            Task { await attachPDF(url) }
        }
        .onChange(of: chat.draft) { _, new in if new.isEmpty { dictationHint = false } }
    }

    private func send() {
        focused.wrappedValue = false
        dictationHint = false
        chat.send(app: model)
        // Sent from Bexson's questions: show the conversation, where the reply appears.
        if router.route == .questions { router.go(.chat) }
    }

    private func attachPDF(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            model.errorMessage = "That PDF couldn't be read."
            return
        }
        guard data.count <= 20 * 1024 * 1024 else {
            model.errorMessage = "PDFs can be up to 20 MB."
            return
        }
        await chat.attach(data: data, kind: "pdf", ext: "pdf", label: url.deletingPathExtension().lastPathComponent,
                          contentType: "application/pdf", app: model)
    }
}

private struct ComposerTool: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).font(.system(size: 15))
            Text(title).font(.geist(15, relativeTo: .subheadline))
        }
        .foregroundStyle(Color.bxInk72)
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .frame(minHeight: Spacing.tapTarget)
        .contentShape(Rectangle())
    }
}

// MARK: - Citation markers

/// Turns "[F3]" / "[F3, F7]" markers into small numbered chips; unknown ids are hidden.
enum CitationText {
    static func render(_ text: String, citations: [BexsonAPI.Citation], streaming: Bool) -> AttributedString {
        var source = text
        // Hide a marker that is still arriving.
        if streaming, let range = source.range(of: #"\[F?[0-9, F]*$"#, options: .regularExpression) {
            source.removeSubrange(range)
        }
        let byID = Dictionary(citations.compactMap { c in c.id.map { ($0, c.n) } }, uniquingKeysWith: { a, _ in a })
        var result = AttributedString()
        var rest = source[...]
        while let match = rest.range(of: #"\s?\[F[0-9]+(?:\s*,\s*F[0-9]+)*\]"#, options: .regularExpression) {
            result += AttributedString(String(rest[..<match.lowerBound]))
            let ids = rest[match].components(separatedBy: CharacterSet(charactersIn: "[], ")).filter { !$0.isEmpty }
            for n in ids.compactMap({ byID[$0] }) {
                result += AttributedString("\u{2009}")
                var chip = AttributedString("\u{2009}\(n)\u{2009}")
                chip.font = .geistMono(11, .medium, relativeTo: .caption2)
                chip.foregroundColor = .bxAccentTintText
                chip.backgroundColor = .bxAccentTint
                chip.baselineOffset = 2
                result += chip
            }
            rest = rest[match.upperBound...]
        }
        result += AttributedString(String(rest))
        return result
    }
}

#Preview("Chat · Light") {
    PreviewHost(route: .chat) { ChatView(mode: .thread, chat: .preview()) }
}

#Preview("Chat · Dark") {
    PreviewHost(scheme: .dark, route: .chat) { ChatView(mode: .thread, chat: .preview()) }
}

#Preview("Questions · Light") {
    PreviewHost(route: .questions) { ChatView(mode: .questions, chat: .preview()) }
}

#Preview("Questions · Dark") {
    PreviewHost(scheme: .dark, route: .questions) { ChatView(mode: .questions, chat: .preview()) }
}
