import PhotosUI
import SwiftUI

/// A family member's profile (editable by either parent) and what Bexson knows about them.
struct PersonView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let personID: UUID

    @State private var isEditing = false
    @State private var draft: Person?
    @State private var photoItem: PhotosPickerItem?
    @State private var isUploading = false

    @State private var facts: [MemoryFact] = []
    @State private var factsState: LoadState = .loading
    @State private var correcting: MemoryFact?
    @State private var correction = ""
    @State private var deleting: MemoryFact?

    enum LoadState { case loading, loaded, failed }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onSidebar: { router.isSidebarOpen = true }) {
                Button(isEditing ? "Done" : "Edit") { toggleEdit() }
                    .font(.geist(16, .medium, relativeTo: .body))
                    .foregroundStyle(Color.bxAccentText)
                    .frame(minWidth: Spacing.tapTarget, minHeight: Spacing.tapTarget)
                    .disabled(person == nil)
            }
            if let person {
                List {
                    header(person).bxListRow()
                    if isEditing, draft != nil {
                        editor.bxListRow()
                    } else {
                        details(person).bxListRow()
                    }
                    knowsSection(person)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 0)
                .contentMargins(.bottom, 120, for: .scrollContent)
            } else {
                Spacer()
            }
        }
        .task(id: personID) {
            isEditing = false
            await loadFacts()
        }
        .onChange(of: photoItem) { _, item in
            guard let item, let person else { return }
            photoItem = nil
            Task {
                isUploading = true
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await model.uploadAvatar(data, for: person)
                }
                isUploading = false
            }
        }
        .alert("Correct this", isPresented: Binding(get: { correcting != nil }, set: { if !$0 { correcting = nil } })) {
            TextField("What's right", text: $correction)
            Button("Save") { saveCorrection() }
            Button("Cancel", role: .cancel) { correcting = nil }
        } message: {
            Text("Bexson keeps the old version in its history.")
        }
        .confirmationDialog("Forget this?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { fact in
            Button("Forget", role: .destructive) { forget(fact) }
        } message: { fact in
            Text(fact.statement)
        }
    }

    private var person: Person? { model.person(personID) }

    // MARK: Header

    private func header(_ person: Person) -> some View {
        HStack(spacing: 16) {
            let uploading = isUploading
            PhotosPicker(selection: $photoItem, matching: .images) {
                EditableAvatar(person: person, isUploading: uploading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change \(person.displayName)'s photo")

            VStack(alignment: .leading, spacing: 4) {
                Text(person.displayName)
                    .bxType(.greeting)
                    .foregroundStyle(Color.bxInk)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle(person))
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxMuted)
            }
        }
        .padding(.top, 14)
    }

    private func subtitle(_ person: Person) -> String {
        var parts: [String] = []
        if person.isParent { parts.append("Parent") }
        if let age = person.age() { parts.append(person.isParent ? "\(age)" : "Age \(age)") }
        if let birth = person.birthDate { parts.append("Born \(birth.formatted(.dateTime.month(.abbreviated).day().year()))") }
        return parts.joined(separator: " · ")
    }

    // MARK: Details

    private func details(_ person: Person) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            TagSection(title: "Likes", values: person.likes, empty: "Nothing yet")
            TagSection(title: "Dislikes", values: person.dislikes, empty: "Nothing yet")
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Notes")
                Text(person.notes.isEmpty ? "No notes" : person.notes)
                    .font(.geist(17, relativeTo: .body))
                    .lineSpacing(5)
                    .foregroundStyle(person.notes.isEmpty ? Color.bxMuted : Color.bxInk)
            }
        }
        .padding(.top, 26)
    }

    private var editor: some View {
        let binding = Binding<Person> { draft ?? person! } set: { draft = $0 }
        return VStack(alignment: .leading, spacing: 22) {
            FieldBlock(title: "Name") {
                TextField("Name", text: binding.displayName)
                    .font(.geist(17, relativeTo: .body))
                    .textContentType(.givenName)
            }
            FieldBlock(title: "Birthday") {
                DatePicker("Birthday", selection: Binding {
                    binding.wrappedValue.birthDate ?? .now
                } set: {
                    binding.wrappedValue.birthdate = DayString.string(from: $0)
                }, in: ...Date.now, displayedComponents: .date)
                .labelsHidden()
                .font(.geist(17, relativeTo: .body))
            }
            TagEditor(title: "Likes", values: binding.likes)
            TagEditor(title: "Dislikes", values: binding.dislikes)
            FieldBlock(title: "Notes") {
                TextField("Add notes", text: binding.notes, axis: .vertical)
                    .font(.geist(17, relativeTo: .body))
                    .lineLimit(2...8)
            }
        }
        .padding(.top, 26)
    }

    // MARK: What Bexson knows

    @ViewBuilder
    private func knowsSection(_ person: Person) -> some View {
        SectionHeader(title: "What Bexson knows about \(person.displayName)")
            .padding(.top, 30)
            .bxListRow()
        switch factsState {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 16).bxListRow()
        case .failed:
            Text("Couldn't load this. Pull down to try again.")
                .font(.geist(15, relativeTo: .subheadline)).foregroundStyle(Color.bxMuted)
                .padding(.top, 12).bxListRow()
        case .loaded where facts.isEmpty:
            Text("Nothing yet. Tell Bexson something about \(person.displayName) in Chat.")
                .font(.geist(15, relativeTo: .subheadline)).foregroundStyle(Color.bxMuted)
                .padding(.top, 12).bxListRow()
        case .loaded:
            ForEach(facts) { fact in
                FactRow(fact: fact, onCorrect: { startCorrecting(fact) }, onDelete: { deleting = fact })
                    .bxListRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Forget", role: .destructive) { deleting = fact }
                        Button("Correct") { startCorrecting(fact) }.tint(Color.bxMuted)
                    }
            }
        }
    }

    // MARK: Actions

    private func toggleEdit() {
        if isEditing, let draft {
            Task { await model.update(draft) }
            self.draft = nil
        } else {
            draft = person
        }
        withAnimation(Motion.dim) { isEditing.toggle() }
    }

    private func loadFacts() async {
        guard let person else { return }
        factsState = .loading
        do {
            facts = try await model.facts(about: person)
            factsState = .loaded
        } catch {
            factsState = .failed
        }
    }

    private func startCorrecting(_ fact: MemoryFact) {
        correction = fact.statement
        correcting = fact
    }

    private func saveCorrection() {
        guard let fact = correcting else { return }
        let text = correction
        correcting = nil
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, text != fact.statement else { return }
        Task {
            do {
                let updated = try await model.correct(fact, statement: text)
                if let index = facts.firstIndex(where: { $0.id == fact.id }) { facts[index] = updated }
            } catch {
                model.errorMessage = "Couldn't save that correction."
            }
        }
    }

    private func forget(_ fact: MemoryFact) {
        deleting = nil
        withAnimation(Motion.dim) { facts.removeAll { $0.id == fact.id } }
        Task {
            do { try await model.forget(fact.id) } catch {
                model.errorMessage = "Couldn't forget that."
                facts.append(fact)
            }
        }
    }
}

// MARK: - Pieces

private struct EditableAvatar: View {
    let person: Person
    let isUploading: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            PersonAvatar(person: person, size: 72)
            Image(systemName: "camera.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.bxInk)
                .frame(width: 26, height: 26)
                .background(Color.bxSurface, in: Circle())
                .bxPill(Circle())
        }
        .overlay { if isUploading { ProgressView() } }
    }
}

private struct FactRow: View {
    let fact: MemoryFact
    let onCorrect: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(fact.statement)
                .font(.geist(17, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
            HStack(spacing: 0) {
                Text(fact.sourceLine + (fact.visibility == "private" ? " · Just me" : ""))
                    .bxType(.meta)
                    .foregroundStyle(Color.bxMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextAction(title: "Correct", color: .bxInk72, action: onCorrect)
                TextAction(title: "Forget", color: .bxDueOverdue, action: onDelete)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }
}

private struct TextAction: View {
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.geist(14, relativeTo: .footnote))
                .foregroundStyle(color)
                .padding(.horizontal, 8)
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }
}

private struct TagSection: View {
    let title: String
    let values: [String]
    let empty: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            if values.isEmpty {
                Text(empty).font(.geist(15, relativeTo: .subheadline)).foregroundStyle(Color.bxMuted)
            } else {
                FlowRow(spacing: 6) {
                    ForEach(values, id: \.self) { value in
                        Text(value)
                            .font(.geist(15, relativeTo: .subheadline))
                            .foregroundStyle(Color.bxInk)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(Color.bxDeep, in: Capsule())
                    }
                }
            }
        }
    }
}

private struct TagEditor: View {
    let title: String
    @Binding var values: [String]
    @State private var newValue = ""

    var body: some View {
        FieldBlock(title: title) {
            VStack(alignment: .leading, spacing: 8) {
                FlowRow(spacing: 6) {
                    ForEach(values, id: \.self) { value in
                        Button {
                            values.removeAll { $0 == value }
                        } label: {
                            HStack(spacing: 6) {
                                Text(value)
                                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                            }
                            .font(.geist(15, relativeTo: .subheadline))
                            .foregroundStyle(Color.bxInk)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(Color.bxDeep, in: Capsule())
                            .frame(minHeight: Spacing.tapTarget)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(value)")
                    }
                }
                TextField("Add one", text: $newValue)
                    .font(.geist(17, relativeTo: .body))
                    .submitLabel(.done)
                    .onSubmit {
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty, !values.contains(trimmed) { values.append(trimmed) }
                        newValue = ""
                    }
            }
        }
    }
}

private struct FieldBlock<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).bxType(.label).foregroundStyle(Color.bxMuted)
            content
                .foregroundStyle(Color.bxInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget, alignment: .leading)
                .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
                .bxPill(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
        }
    }
}

extension View {
    /// A plain List row on the page background with the 24pt margin.
    func bxListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Spacing.page, bottom: 0, trailing: Spacing.page))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.bxBg)
    }
}

#Preview("Person · Light") {
    PreviewHost { PersonView(personID: SampleData.theo.id) }
}

#Preview("Person · Dark") {
    PreviewHost(scheme: .dark) { PersonView(personID: SampleData.theo.id) }
}
