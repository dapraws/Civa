//
//  ResumeItemForm.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import SwiftData
import SwiftUI
import TipKit

/// Fields for whatever is selected in the outline. These are the resume's own copies; editing
/// them never touches the Career Profile (FR-034).
struct ResumeItemForm: View {
    let editor: RecordEditor<Resume>
    @Environment(UnsavedChangesGuard.self) private var changes
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.modelContext) private var modelContext
    @Binding var document: ResumeDocument
    @Binding var selection: ResumeOutlineItem?

    var body: some View {
        Form {
            if editor.error(for: \.title) != nil, selection != .info {
                Section {
                    FieldError(editor.error(for: \.title))
                    Button("Open Resume Info") { selection = .info }
                }
            }
            switch selection {
            case .info:
                infoFields
            case .header:
                headerFields
                summaryField
            case .section(let id):
                if let section = sectionBinding(id) {
                    SectionFields(section: section, format: document.format, selection: $selection) {
                        selection = .header
                        document.sections.removeAll { $0.id == id }
                    }
                }
            case .entry(let id):
                if let position = document.entryPosition(id), let entry = entryBinding(id) {
                    let section = document.sections[position.section]
                    EntryFields(entry: entry, format: $document.format, kind: section.kind) {
                        selection = .section(section.id)
                        document.sections[position.section].entries.removeAll { $0.id == id }
                    }
                }
            case nil:
                Text("Select an item in the outline.")
                    .foregroundStyle(.secondary)
            }
        }
        .civaForm(maxWidth: nil)
    }

    private var infoFields: some View {
        Group {
            Section {
                TextField("Resume Name", text: editor.binding(\.title), prompt: Text("Required"))
                FieldError(editor.error(for: \.title))
                TextField("Target Position", text: editor.binding(\.targetPosition), prompt: Text("iOS Developer"))
            } header: {
                SectionTitle("Resume Info")
            } footer: {
                Text("Only you see these. They don't appear on the resume.")
            }
            Section(civa: "Job Description") {
                TextField(
                    "Job Description",
                    text: editor.binding(\.jobDescription),
                    prompt: Text("Paste the job description for this version"),
                    axis: .vertical
                )
                .labelsHidden()
                .lineLimit(6...20)
            }
            if !editor.record.applications.isEmpty {
                Section {
                    ForEach(editor.record.applications.sorted { $0.company < $1.company }) { application in
                        Button {
                            changes.perform {
                                navigation.recordToOpen = application.id
                                navigation.section = .applications
                            }
                        } label: {
                            Label {
                                Text("\(application.position) · \(application.company)")
                            } icon: {
                                OrganizationLogo(name: application.company, size: 18)
                            }
                        }
                        .buttonStyle(.link)
                    }
                } header: {
                    SectionTitle("Sent With")
                } footer: {
                    Text("Applications that use this resume. Link one from the application.")
                }
            }
        }
    }

    private var headerFields: some View {
        Section {
            TipView(CivaTip.eye)
            TextField("Full Name", text: $document.header.fullName)
            // Label above, so a long headline isn't cut off in the narrow fields column.
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Headline")
                    TextField("Headline", text: $document.header.headline, prompt: Text("iOS Engineer"), axis: .vertical)
                        .labelsHidden()
                }
                eye(.headline)
            }
            HStack {
                TextField("Email", text: $document.header.email, prompt: Text("name@example.com"))
                eye(.email)
            }
            HStack {
                TextField("Phone", text: $document.header.phone)
                eye(.phone)
            }
            HStack {
                TextField("Location", text: $document.header.location, prompt: Text("City, Country"))
                eye(.location)
            }
            PairListEditor(
                items: $document.header.links,
                first: \.label,
                second: \.url,
                prompts: (String(localized: "Label"), String(localized: "URL")),
                addTitle: String(localized: "Add Link"),
                makeItem: { ProfileLink(label: "", url: "") }
            ) { link in
                EyeToggle(isShown: Binding(
                    get: { document.header.shows(link) },
                    set: { document.header.setShows(link, $0) }
                ))
            }
            Button("Update Header from Profile") {
                SuggestedChanges.copyHeader(into: &document, from: .current(in: modelContext))
            }
            .help("Copy your name, headline, contact details, and links from Personal Information.")
        } header: {
            SectionTitle("Header")
        } footer: {
            Text("The eye hides a detail on this resume and keeps what you typed.")
        }
    }

    private func eye(_ detail: ResumeHeader.Detail) -> some View {
        EyeToggle(isShown: Binding(
            get: { document.header.shows(detail) },
            set: { document.header.setShows(detail, $0) }
        ))
    }

    private var summaryTitle: some View {
        HStack {
            Text("Summary").fixedSize()
            if document.claudeTouchedSummary == true { ClaudeTag() }
        }
    }

    private var summaryEye: some View {
        EyeToggle(isShown: Binding(
            get: { document.hidesSummary != true },
            set: { document.hidesSummary = $0 ? nil : true }
        ))
    }

    @ViewBuilder private var summaryActions: some View {
        AskClaudeButton(
            title: "Write with Claude",
            ask: .init(kind: .writeSummary, category: .resumes, targetID: editor.record.id, targetTitle: editor.record.displayTitle),
            unavailable: summaryUnavailable,
            showsReason: false,
            saveFirst: editor.saveIfNeeded
        )
        CopyPromptButton { .writeSummary(document) }
    }

    private var summaryField: some View {
        Section {
            TextField(
                "Summary",
                text: Binding(get: { document.summary }, set: { document.setSummary($0) }),
                prompt: Text("Two or three sentences about your experience and focus"),
                axis: .vertical
            )
            .labelsHidden()
            .lineLimit(3...12)
            Toggle("Summary Heading", isOn: Binding(
                get: { document.format.showsSummaryHeading == true },
                set: { document.format.showsSummaryHeading = $0 }
            ))
        } header: {
            // The editor column is narrow: when the actions don't fit beside the title, they
            // move to a second line instead of squeezing "Summary" letter by letter.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center) {
                    summaryTitle
                    Spacer()
                    summaryActions
                    // Last, so it lines up with the eyes in the rows below.
                    summaryEye
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(alignment: .center) {
                        summaryTitle
                        Spacer()
                        summaryEye
                    }
                    HStack(spacing: Space.m) { summaryActions }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                ClaudeUnavailableNote(reason: summaryUnavailable)
                if document.hidesSummary == true {
                    Text("Hidden on this resume. The eye brings it back.")
                } else {
                    Text(document.format.showsSummaryHeading == true
                         ? "Appears under a “Summary” heading. Turn the heading off to keep it right under your contact details."
                         : "Appears right under your contact details, with no heading.")
                }
            }
        }
    }

    private var summaryUnavailable: String? {
        ClaudeAsk.unavailable()
    }

    // Bindings by id, not index: a row removed mid-update must not crash a field still reading it.
    private func sectionBinding(_ id: UUID) -> Binding<ResumeSection>? {
        guard let current = document.sections.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { document.sections.first { $0.id == id } ?? current },
            set: { new in
                if let index = document.sections.firstIndex(where: { $0.id == id }) { document.sections[index] = new }
            }
        )
    }

    private func entryBinding(_ id: UUID) -> Binding<ResumeEntry>? {
        guard let position = document.entryPosition(id) else { return nil }
        let current = document.sections[position.section].entries[position.entry]
        return Binding(
            get: { document.entryPosition(id).map { document.sections[$0.section].entries[$0.entry] } ?? current },
            set: { document.updateEntry(id, to: $0) }
        )
    }
}

/// A section (spec §5.3): its entries, its heading and style, a look for each element, and
/// removing it. Skills has no style controls.
private struct SectionFields: View {
    @Binding var section: ResumeSection
    let format: ResumeFormat
    @Binding var selection: ResumeOutlineItem?
    let onRemove: () -> Void
    @Query private var templates: [ResumeTemplate]
    @State private var isConfirmingRemove = false

    private var hasStyle: Bool { section.kind != .skills }
    private var labels: (title: String, organization: String) { SectionStyleLabels.labels(for: section.kind) }
    private var resolved: ResolvedSectionStyle {
        SectionStyleResolver.resolve(kind: section.kind, template: format.layout, hasOrganization: true, style: section.style)
    }

    var body: some View {
        Section {
            ForEach(section.entries) { entry in
                entryRow(entry)
            }
            AddButton(title: section.kind.addTitle) {
                let entry = ResumeEntry()
                section.entries.append(entry)
                selection = .entry(entry.id)
            }
        } header: {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionTitle(section.title)
                CaptionTitle(title: "Entries")
            }
        } footer: {
            Text("Drag entries in the outline to reorder them.")
        }
        Section {
            Picker("Heading", selection: heading) {
                ForEach(section.kind.headingOptions, id: \.self) { Text($0).tag($0) }
            }
            if hasStyle {
                choice("Order", selection: edit(\.order, resolved.order), value: resolved.order.title(labels)) {
                    ForEach(SectionStyle.Order.allCases, id: \.self) { Text($0.title(labels)).tag($0) }
                }
                choice("Layout", selection: edit(\.layout, resolved.layout), value: resolved.layout.title) {
                    ForEach(SectionStyle.Layout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                choice("Location", selection: edit(\.locationPlacement, resolved.locationPlacement), value: resolved.locationPlacement.title(labels)) {
                    ForEach(SectionStyle.LocationPlacement.allCases, id: \.self) { Text($0.title(labels)).tag($0) }
                }
                // Unset shows no segment: the template joins with both "," and "·".
                choice("Separator", selection: separator, value: section.style?.separator?.title ?? String(localized: "Template")) {
                    ForEach(SectionStyle.Separator.allCases, id: \.self) {
                        Text($0.symbol).tag(SectionStyle.Separator?.some($0)).accessibilityLabel($0.title)
                    }
                }
            }
        } header: {
            CaptionTitle(title: hasStyle ? "Heading & Style" : "Heading")
        } footer: {
            Text("Standard headings that applicant tracking systems recognize.")
        }
        if hasStyle {
            Section {
                look(labels.title, \.title, resolved.title)
                look(labels.organization, \.organization, resolved.organization)
                look(String(localized: "Dates"), \.dates, resolved.dates)
                look(String(localized: "Location Style"), \.location, resolved.location)
                Button("Reset to Template") { section.style = resetTarget }
                    .civaButton(.secondary, size: .small)
                    .disabled(section.style == resetTarget)
            }
        }
        Section {
            Button("Remove Section…", role: .destructive) { isConfirmingRemove = true }
                .foregroundStyle(.red)
                .confirmationDialog("Remove the \(section.title) section?", isPresented: $isConfirmingRemove) {
                    Button("Remove Section", role: .destructive, action: onRemove)
                } message: {
                    Text("Its entries leave this resume. Your Career Profile keeps them.")
                }
        }
    }

    /// Logo, title, and "organization · location · dates", opening the entry.
    private func entryRow(_ entry: ResumeEntry) -> some View {
        let details = [entry.organization, entry.location ?? "", entry.datesText(format.dateStyle ?? .short)]
            .filter { !$0.isBlank }
            .joined(separator: " · ")
        return Button {
            selection = .entry(entry.id)
        } label: {
            HStack(spacing: Space.s) {
                if section.kind.hasOrganization {
                    OrganizationLogo(name: entry.organization, size: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title.isBlank ? section.kind.newEntryTitle : entry.title)
                        .foregroundStyle(entry.title.isBlank ? Color.textSecondary : Color.textPrimary)
                    if !details.isEmpty {
                        Text(details)
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Segmented when it fits the column, a menu when it doesn't.
    private func choice<Value: Hashable, Items: View>(
        _ title: LocalizedStringKey, selection: Binding<Value>, value: String, @ViewBuilder items: () -> Items
    ) -> some View {
        LabeledContent(title) {
            ViewThatFits(in: .horizontal) {
                Picker(title, selection: selection) { items() }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                CivaMenuPicker(title, selection: selection, value: Text(value)) { items() } label: { Text(value) }
            }
        }
    }

    private func look(
        _ title: String, _ key: WritableKeyPath<SectionStyle, SectionStyle.ElementLook?>, _ resolved: ResolvedLook
    ) -> some View {
        LabeledContent(title) {
            ElementLookChip(look: edit(key), resolved: resolved)
                .accessibilityLabel(String(localized: "\(title) Look"))
        }
    }

    private var separator: Binding<SectionStyle.Separator?> {
        Binding(get: { section.style?.separator }, set: { value in setStyle { $0.separator = value } })
    }

    /// The linked custom template's style for this kind; the built-in base when there's none.
    private var resetTarget: SectionStyle? {
        ResumeTemplates.resetStyle(for: section.kind, linkedTo: ResumeTemplates.linked(format, among: templates))
    }

    /// Reads the resolved value; writes only this field, and drops the style when nothing is set.
    private func edit<Value>(_ key: WritableKeyPath<SectionStyle, Value?>, _ current: Value) -> Binding<Value> {
        Binding(get: { current }, set: { value in setStyle { $0[keyPath: key] = value } })
    }

    private func edit(_ key: WritableKeyPath<SectionStyle, SectionStyle.ElementLook?>) -> Binding<SectionStyle.ElementLook?> {
        Binding(get: { section.style?[keyPath: key] }, set: { look in setStyle { $0[keyPath: key] = look?.isEmpty == true ? nil : look } })
    }

    private func setStyle(_ change: (inout SectionStyle) -> Void) {
        var next = section.style ?? SectionStyle()
        change(&next)
        section.style = next.isEmpty ? nil : next
    }

    /// The default heading is stored as nil.
    private var heading: Binding<String> {
        Binding(
            get: { section.title },
            set: { section.heading = $0 == section.kind.heading ? nil : $0 }
        )
    }
}

private extension SectionStyle.Order {
    func title(_ labels: (title: String, organization: String)) -> String {
        switch self {
        case .titleFirst: String(localized: "\(labels.title) First")
        case .organizationFirst: String(localized: "\(labels.organization) First")
        }
    }
}

private extension SectionStyle.LocationPlacement {
    func title(_ labels: (title: String, organization: String)) -> String {
        switch self {
        case .right: String(localized: "Right")
        case .withOrganization: String(localized: "Next to \(labels.organization)")
        }
    }
}

private extension SectionStyle.Layout {
    var title: String {
        switch self {
        case .twoLines: String(localized: "Two Lines")
        case .oneLine: String(localized: "One Line")
        }
    }
}

private extension SectionStyle.Separator {
    var symbol: String { text.trimmingCharacters(in: .whitespaces) }

    var title: String {
        switch self {
        case .middot: String(localized: "Middle Dot")
        case .comma: String(localized: "Comma")
        case .dash: String(localized: "Dash")
        case .pipe: String(localized: "Vertical Bar")
        }
    }
}

private struct EntryFields: View {
    @Binding var entry: ResumeEntry
    @Binding var format: ResumeFormat
    let kind: ResumeSection.Kind
    let onDelete: () -> Void

    var body: some View {
        Section {
            if kind != .skills { TipView(CivaTip.eye) }
            TextField(kind.titleLabel, text: $entry.title, prompt: Text(kind.titlePrompt))
            if kind.hasOrganization {
                OrganizationField(title: LocalizedStringKey(kind.subtitleLabel), name: organization, prompt: Text(kind.organizationPrompt))
            } else {
                TextField(kind.subtitleLabel, text: $entry.subtitle, prompt: Text(kind.subtitlePrompt))
            }
            if kind == .experience {
                HStack {
                    TitlePicker("Employment Type", selection: $entry.employmentType, options: EmploymentType.allCases.map(\.title))
                    eye(.employmentType)
                }
            }
            if kind == .experience || kind == .organizational || kind == .education {
                HStack {
                    TextField("Location", text: location, prompt: Text("Jakarta, Indonesia"))
                    eye(.location)
                }
            }
            if kind == .experience || kind == .organizational {
                HStack {
                    TitlePicker("Work Arrangement", selection: $entry.workArrangement, options: WorkArrangement.allCases.map(\.title))
                    eye(.workArrangement)
                }
            }
        } header: {
            HStack {
                Text(kind.heading)
                if entry.claudeTouched == true { ClaudeTag() }
            }
        }
        if kind != .skills {
            datesSection
        }
        if kind == .education {
            Section(civa: "Academic Details") {
                HStack {
                    TextField("GPA or Score", text: optional(\.grade), prompt: Text("3.86/4.00"))
                    eye(.grade)
                }
                HStack {
                    TextField("Thesis", text: optional(\.thesis), prompt: Text("Title of your thesis"), axis: .vertical)
                    eye(.thesis)
                }
            }
            Section {
                StringListEditor(
                    items: Binding(get: { entry.coursework ?? [] }, set: { entry.coursework = $0.isEmpty ? nil : $0 }),
                    prompt: String(localized: "Course name"),
                    addTitle: String(localized: "Add Course")
                )
            } header: {
                HStack {
                    Text("Relevant Coursework")
                    Spacer()
                    eye(.coursework)
                }
            }
        }
        if kind != .skills {
            Section(civa: "Bullet Points") {
                StringListEditor(
                    items: $entry.bullets,
                    prompt: String(localized: "What you did and the result"),
                    addTitle: String(localized: "Add Bullet Point")
                )
            }
            Section {
                HStack {
                    TextField("Proof Link", text: optional(\.proofURL), prompt: Text("https://"))
                    eye(.proof)
                }
            } footer: {
                Text("The title gets a small check and opens this link in the PDF. Turn the check off for the whole resume with Proof Check in the ribbon.")
            }
        }
        Section {
            Button("Delete Entry", role: .destructive, action: onDelete)
        }
    }

    /// Month and year pickers. Achievements and certifications have one date; the rest a range.
    @ViewBuilder
    private var datesSection: some View {
        let isSingleDate = kind == .achievements || kind == .certifications
        Section {
            YearMonthField(title: isSingleDate ? String(localized: "Date") : String(localized: "Start"), value: date(\.start))
            if !isSingleDate {
                if kind != .projects {
                    Toggle("Present", isOn: Binding(
                        get: { entry.isCurrent == true },
                        set: { value in setDates { $0.isCurrent = value; if value { $0.end = nil } } }
                    ))
                }
                if entry.isCurrent != true {
                    YearMonthField(title: String(localized: "End"), value: date(\.end))
                }
            }
            // Resumes made before the pickers, or typed by hand, keep their text until a date is picked.
            if !entry.hasDateValues, !entry.dates.isBlank {
                TextField("Dates as Typed", text: $entry.dates)
            }
        } header: {
            HStack {
                Text("Dates")
                Spacer()
                eye(.dates)
            }
        }
    }

    private func date(_ field: WritableKeyPath<ResumeEntry, YearMonth?>) -> Binding<YearMonth?> {
        Binding(get: { entry[keyPath: field] }, set: { value in setDates { $0[keyPath: field] = value } })
    }

    /// Changes the date values and keeps the text in step, for history and suggestions.
    private func setDates(_ change: (inout ResumeEntry) -> Void) {
        var new = entry
        change(&new)
        new.dates = new.hasDateValues
            ? YearMonth.rangeText(start: new.start, end: new.end, isCurrent: new.isCurrent == true)
            : ""
        entry = new
    }

    /// Empty text is stored as nil.
    /// The location, kept in step with the end of the subtitle that also shows it.
    private var location: Binding<String> {
        Binding(
            get: { entry.location ?? "" },
            set: { new in
                let organization = entry.organization
                let hadLocation = organization != entry.subtitle
                entry.location = new.isBlank ? nil : new
                if hadLocation { entry.subtitle = [organization, new].filter { !$0.isBlank }.joined(separator: " · ") }
            }
        )
    }

    /// The organization without the location the subtitle also carries.
    private var organization: Binding<String> {
        Binding(
            get: { entry.organization },
            set: { new in
                let location = entry.location ?? ""
                let hadLocation = entry.organization != entry.subtitle
                entry.subtitle = hadLocation ? [new, location].filter { !$0.isBlank }.joined(separator: " · ") : new
            }
        )
    }

    /// Shows or hides one detail of this entry on the resume.
    private func eye(_ detail: ResumeEntry.Detail) -> some View {
        EyeToggle(isShown: Binding(
            get: { entry.shows(detail, in: format) },
            set: { entry.setShows(detail, $0) }
        ))
    }

    private func optional(_ field: WritableKeyPath<ResumeEntry, String?>) -> Binding<String> {
        Binding(get: { entry[keyPath: field] ?? "" }, set: { entry[keyPath: field] = $0.isBlank ? nil : $0 })
    }
}

/// An eye button: open shows the detail on the resume, crossed out hides it.
struct EyeToggle: View {
    @Binding var isShown: Bool

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: isShown ? "eye" : "eye.slash")
                .foregroundStyle(isShown ? .secondary : .tertiary)
                .frame(width: 20)
        }
        .buttonStyle(.borderless)
        .help(isShown ? "Shown on the resume. Click to hide it." : "Hidden on the resume. Click to show it.")
        .accessibilityLabel(isShown ? "Shown on resume" : "Hidden on resume")
    }
}

/// A dropdown that stores the chosen title as text; a value typed before the dropdown existed stays listed.
private struct TitlePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: String?
    let options: [String]

    init(_ title: LocalizedStringKey, selection: Binding<String?>, options: [String]) {
        self.title = title
        _selection = selection
        self.options = options
    }

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Not Set").tag(String?.none)
            Divider()
            ForEach(allOptions, id: \.self) { Text($0).tag(String?.some($0)) }
        }
    }

    private var allOptions: [String] {
        guard let selection, !selection.isBlank, !options.contains(selection) else { return options }
        return options + [selection]
    }
}

/// Labels and titles that say what each section actually holds.
extension ResumeSection.Kind {
    var systemImage: String {
        switch self {
        case .experience: "briefcase"
        case .organizational: "person.3"
        case .education: "graduationcap"
        case .projects: "hammer"
        case .achievements: "trophy"
        case .certifications: "checkmark.seal"
        case .skills: "star"
        }
    }

    var titleLabel: String {
        switch self {
        case .experience, .organizational: String(localized: "Role")
        case .education: String(localized: "Degree")
        case .projects: String(localized: "Project")
        case .achievements: String(localized: "Award")
        case .certifications: String(localized: "Certificate")
        case .skills: String(localized: "Category")
        }
    }

    var titlePrompt: String {
        switch self {
        case .experience: String(localized: "iOS Engineer")
        case .organizational: String(localized: "Event Lead")
        case .education: String(localized: "Bachelor of Computer Science")
        case .projects: String(localized: "Project name")
        case .achievements: String(localized: "Best Pitching Team")
        case .certifications: String(localized: "AWS Cloud Practitioner")
        case .skills: String(localized: "Languages (optional)")
        }
    }

    var subtitleLabel: String {
        switch self {
        case .experience: String(localized: "Company")
        case .organizational: String(localized: "Organization")
        case .education: String(localized: "School")
        case .projects: String(localized: "Your Role")
        case .achievements: String(localized: "Given By")
        case .certifications: String(localized: "Issuer")
        case .skills: String(localized: "Skills")
        }
    }

    /// Experience, organizations, and schools: the name gets brand suggestions, and the location has its own field.
    var hasOrganization: Bool {
        self == .experience || self == .organizational || self == .education
    }

    var organizationPrompt: String {
        switch self {
        case .education: String(localized: "Universitas Indonesia")
        default: String(localized: "Acme")
        }
    }

    var subtitlePrompt: String {
        switch self {
        case .experience, .organizational: String(localized: "Acme · Jakarta")
        case .education: String(localized: "Universitas Indonesia · Depok")
        case .projects: String(localized: "Lead Developer · link")
        case .achievements: String(localized: "Organizer")
        case .certifications: String(localized: "Amazon Web Services")
        case .skills: String(localized: "Swift, Kotlin, Python")
        }
    }

    var addTitle: String {
        switch self {
        case .experience: String(localized: "Add Experience")
        case .organizational: String(localized: "Add Organization")
        case .education: String(localized: "Add Education")
        case .projects: String(localized: "Add Project")
        case .achievements: String(localized: "Add Achievement")
        case .certifications: String(localized: "Add Certification")
        case .skills: String(localized: "Add Skill Line")
        }
    }

    var newEntryTitle: String {
        switch self {
        case .experience: String(localized: "New Experience")
        case .organizational: String(localized: "New Organization")
        case .education: String(localized: "New Education")
        case .projects: String(localized: "New Project")
        case .achievements: String(localized: "New Achievement")
        case .certifications: String(localized: "New Certification")
        case .skills: String(localized: "New Skill Line")
        }
    }
}

#Preview {
    @Previewable @State var selection: ResumeOutlineItem? = .header
    let editor = RecordEditor<Resume>.preview()
    ResumeItemForm(editor: editor, document: editor.binding(\.document), selection: $selection)
        .frame(width: 420, height: 600)
        .previewEnvironment()
}

/// The form with one section of `kind` selected, adding one when the sample resume has none.
private struct SectionFormPreview: View {
    let kind: ResumeSection.Kind
    @State private var selection: ResumeOutlineItem?
    private let editor = RecordEditor<Resume>.preview()

    var body: some View {
        let document = editor.binding(\.document)
        ResumeItemForm(editor: editor, document: document, selection: $selection)
            .frame(width: 420, height: 760)
            .previewEnvironment()
            .onAppear {
                if let id = document.wrappedValue.sections.first(where: { $0.kind == kind })?.id {
                    selection = .section(id)
                } else {
                    let section = ResumeSection(kind: kind)
                    document.wrappedValue.sections.append(section)
                    selection = .section(section.id)
                }
            }
    }
}

#Preview("Experience") { SectionFormPreview(kind: .experience) }
#Preview("Certifications") { SectionFormPreview(kind: .certifications) }
#Preview("Skills") { SectionFormPreview(kind: .skills) }
