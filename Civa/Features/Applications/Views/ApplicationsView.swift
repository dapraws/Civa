//
//  ApplicationsView.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import SwiftData
import SwiftUI

/// How the Applications page shows its records (DESIGN.md §8.7), remembered between launches.
enum ApplicationsMode: String, CaseIterable, Identifiable {
    case board
    case list

    static let key = "ApplicationsMode"

    var id: Self { self }

    var title: String {
        switch self {
        case .board: String(localized: "Board")
        case .list: String(localized: "List")
        }
    }
}

/// Job application tracking (FR-060 to FR-062): a board by status, or a list plus detail filterable
/// by status (DESIGN.md §8.7).
struct ApplicationsView: View {
    @Environment(UnsavedChangesGuard.self) private var changes
    @Environment(AppNavigation.self) private var navigation
    @AppStorage(ApplicationsMode.key) private var mode = ApplicationsMode.board
    @AppStorage(ApplicationBoard.showsClosedKey) private var showsClosed = false
    /// The mode picked while the unsaved-changes prompt is up.
    @State private var pendingMode: ApplicationsMode?
    /// nil shows every status.
    @State private var status: ApplicationStatus?
    /// The filter picked while the unsaved-changes prompt is up.
    @State private var pendingStatus: ApplicationStatus??
    @State private var addAction: PageAction?

    var body: some View {
        Group {
            switch mode {
            case .board: board
            case .list: list
            }
        }
        .onChange(of: navigation.applicationStatusFilter, initial: true) { _, next in
            guard let next else { return }
            // A request for one status (a Dashboard pipeline cell) is the filtered list.
            mode = .list
            status = next
            navigation.applicationStatusFilter = nil
        }
    }

    private var modePicker: some View {
        SegmentedTabs(ApplicationsMode.allCases, selection: changes.selection($mode, pending: $pendingMode), title: \.title)
            .help("Show applications as a board or a list")
    }

    private var board: some View {
        RecordGallery<JobApplication, EmptyView, ApplicationForm, _>(
            title: String(localized: "Applications"),
            addTitle: String(localized: "Add Application"),
            empty: ApplicationList.allEmpty,
            order: JobApplication.listOrder,
            cardWidth: 0,
            makeRecord: { JobApplication(company: "", position: "") },
            editorHasHeader: true,
            layout: { applications, open in
                AnyView(ApplicationBoardView(applications: applications, open: open))
            },
            headerActions: {
                Toggle("Show Closed", isOn: $showsClosed)
                    .toggleStyle(.checkbox)
                    .help("Show the Rejected and Withdrawn columns")
                modePicker
            },
            card: { _ in EmptyView() },
            editor: { editor in ApplicationForm(editor: editor, showsBack: true) }
        )
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(String(localized: "Applications")) {
                CivaMenuPicker(
                    "Status",
                    selection: changes.selection($status, pending: $pendingStatus),
                    value: Text(status?.title ?? String(localized: "All Statuses"))
                ) {
                    Text("All Statuses").tag(ApplicationStatus?.none)
                    Divider()
                    ForEach(ApplicationStatus.allCases) { status in
                        Text(status.title).tag(ApplicationStatus?.some(status))
                    }
                } label: {
                    if let status { StatusMark(status, emphasized: true) } else { Text("All Statuses") }
                }
                .help("Show applications with this status")
                modePicker
                PageActionButton(action: addAction)
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, 20)
            .padding(.bottom, Space.m)
            Rectangle().fill(Color.hairline).frame(height: 1)
            ApplicationList(status: status)
                .id(status)
        }
        .background(Color.canvas)
        .onPreferenceChange(PageActionKey.self) { action in
            MainActor.assumeIsolated { addAction = action }
        }
    }
}

struct ApplicationList: View {
    let status: ApplicationStatus?

    static let allEmpty = RecordEmptyState(
        title: String(localized: "No applications yet"),
        message: String(localized: "Track the jobs you're interested in and where each one stands."),
        systemImage: "tray"
    )

    var body: some View {
        RecordListDetail(
            addTitle: String(localized: "Add Application"),
            empty: status == nil
                ? Self.allEmpty
                : .init(
                    title: String(localized: "No applications here"),
                    message: String(localized: "None of your applications have this status."),
                    systemImage: "line.3.horizontal.decrease.circle"
                ),
            filter: JobApplication.withStatus(status),
            order: JobApplication.listOrder,
            subtitle: \.company,
            makeRecord: { JobApplication(company: "", position: "", status: status ?? .wishlist) },
            showsTitle: false,
            row: { application, isSelected in
                AnyView(RecordRow(
                    title: application.position.isBlank ? String(localized: "New Application") : application.position,
                    subtitle: application.company,
                    isSelected: isSelected,
                    status: application.status
                ) {
                    OrganizationLogo(name: application.company, size: 28)
                })
            }
        ) { editor in
            ApplicationForm(editor: editor)
        }
    }
}

struct ApplicationForm: View {
    let editor: RecordEditor<JobApplication>
    /// Opened from the board, which the form replaces: Back returns to it.
    var showsBack = false

    @Environment(UnsavedChangesGuard.self) private var changes
    @Environment(\.closeRecordEditor) private var closeEditor
    @Environment(AppNavigation.self) private var navigation
    @Query(sort: \Resume.updatedAt, order: .reverse) private var resumes: [Resume]
    @State private var filler = JobPostingFiller()
    /// Decided when the form opens: a blank application gets the paste box, which then stays.
    @State private var showsJobBox = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            form
        }
    }

    /// Logo, position, company and status (DESIGN.md §8.7); the form below doesn't repeat them.
    private var header: some View {
        HStack(spacing: Space.m) {
            if showsBack {
                Button("Back", systemImage: "chevron.left") { changes.perform(closeEditor) }
                    .labelStyle(.iconOnly)
                    .civaButton(.textLink)
                    .frame(width: Size.minTarget, height: Size.minTarget)
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back to the board (⌘[)")
            }
            OrganizationLogo(name: editor.record.company, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(editor.record.displayTitle)
                    .font(.detailTitle)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if !editor.record.company.isBlank {
                    Text(editor.record.company)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Space.l)
            CivaMenuPicker("Status", selection: editor.binding(\.status), value: Text(editor.record.status.title)) {
                ForEach(ApplicationStatus.allCases) { status in
                    Text(status.title).tag(status)
                }
            } label: {
                StatusMark(editor.record.status, emphasized: true)
            }
            .help("Status")
        }
        .frame(maxWidth: Size.formMaxWidth, alignment: .leading)
        .padding(.horizontal, Space.xl)
        .padding(.top, 20)
        .padding(.bottom, Space.s)
    }

    private var form: some View {
        Form {
            if showsJobBox {
                JobPostingBox(editor: editor, filler: filler) {
                    filler.close()
                    showsJobBox = false
                }
            }
            Section {
                TextField("Position", text: editor.binding(\.position), prompt: Text("Required"))
                FieldError(editor.error(for: \.position))
                OrganizationField(title: "Company", name: editor.binding(\.company), prompt: Text("Required"))
                FieldError(editor.error(for: \.company))
                jobLinkRow
                if !showsJobBox, let message = filler.message {
                    Text(message).font(.caption).foregroundStyle(Color.textSecondary)
                }
                TextField("Location", text: editor.binding(\.location))
            }
            Section {
                Picker("Resume", selection: editor.binding(\.resume)) {
                    Text("None").tag(Resume?.none)
                    if !resumes.isEmpty { Divider() }
                    ForEach(resumes) { resume in
                        Text(resume.displayTitle).tag(Resume?.some(resume))
                    }
                }
                if let resume = editor.record.resume {
                    // The resume's first page, as on the Resumes page, so you see which one went out.
                    HStack(alignment: .bottom, spacing: 14) {
                        Button { open(resume) } label: {
                            ResumeCard(resume: resume)
                                .frame(width: 150)
                        }
                        .buttonStyle(.plain)
                        .help("Open this resume")
                        Button("Open Resume") { open(resume) }
                            .civaButton(.secondary)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                AskClaudeButton(
                    title: "Draft a Resume with Claude",
                    ask: .init(kind: .draftResume, category: .resumes, targetID: editor.record.id, targetTitle: editor.record.displayTitle),
                    unavailable: ClaudeAsk.unavailable(
                        missing: editor.record.jobDescription.isBlank ? String(localized: "Add the job description first.") : nil
                    ),
                    tip: .draft,
                    saveFirst: editor.saveIfNeeded
                )
                CopyPromptButton {
                    // The resume sent for this job, or else the Master to start from.
                    let resume = editor.record.resume ?? resumes.first(where: \.isMaster)
                    return .tailor(
                        position: editor.record.position,
                        company: editor.record.company,
                        jobDescription: editor.record.jobDescription,
                        resume: resume?.document
                    )
                }
            } footer: {
                Text("The resume you sent for this job. Claude can draft one from your Career Profile for this job description; you keep or discard it.")
            }
            Section {
                Toggle("Date Applied", isOn: hasDate)
                if let date = editor.record.applicationDate {
                    DatePicker(
                        "Application Date",
                        selection: Binding(get: { date }, set: { editor.binding(\.applicationDate).wrappedValue = $0 }),
                        displayedComponents: .date
                    )
                }
            }
            Section(civa: "Job Description") {
                TextField(
                    "Job Description",
                    text: editor.binding(\.jobDescription),
                    prompt: Text("Paste the job description"),
                    axis: .vertical
                )
                .labelsHidden()
                .lineLimit(6...24)
            }
            DocumentsSection(editor: editor)
        }
        .civaForm()
        .task(id: editor.record.id) {
            let application = editor.record
            showsJobBox = application.position.isBlank && application.company.isBlank && application.jobDescription.isBlank
        }
        // Saving a new application ends the session the box belongs to; Revert doesn't.
        .onChange(of: editor.isNew) { _, isNew in
            if !isNew, showsJobBox {
                filler.close()
                showsJobBox = false
            }
        }
        // A read still running must not fill a record that was saved, reverted or left behind.
        .onChange(of: editor.isDirty) { _, dirty in
            if !dirty { filler.cancel() }
        }
        .onDisappear { filler.cancel() }
    }

    private var jobLinkRow: some View {
        let link = editor.record.jobLink
        let url: URL? = if case .link(let url) = JobPostingInput.classify(link) { url } else { nil }
        return HStack(spacing: Space.s) {
            TextField("Job Link", text: editor.binding(\.jobLink), prompt: Text("https://…"))
            if let url {
                Button("Open in Browser", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(url) }
                    .labelStyle(.iconOnly)
                    .civaButton(.textLink)
                    .help("Open in browser")
                if !editor.isNew {
                    if filler.isWorking {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { filler.cancel() }.civaButton(.secondary)
                    } else {
                        Button("Fill Empty Fields") { filler.fill(link: url, into: editor, hasBox: false) }
                            .civaButton(.secondary)
                    }
                }
            }
        }
    }

    private func open(_ resume: Resume) {
        changes.perform {
            navigation.recordToOpen = resume.id
            navigation.section = .resumes
        }
    }

    /// Turning the date on starts at today; turning it off clears it.
    private var hasDate: Binding<Bool> {
        Binding(
            get: { editor.record.applicationDate != nil },
            set: { editor.binding(\.applicationDate).wrappedValue = $0 ? Calendar.current.startOfDay(for: .now) : nil }
        )
    }
}

#Preview("Applications") {
    ApplicationsView()
    .frame(width: 1000, height: 640)
    .previewEnvironment()
}

#Preview("Form") {
    ApplicationForm(editor: .preview())
        .frame(width: 600, height: 600)
        .previewEnvironment()
}
