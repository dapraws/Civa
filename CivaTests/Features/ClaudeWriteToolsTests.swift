//
//  ClaudeWriteToolsTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import AppKit
import Foundation
import SwiftData
import Testing
@testable import Civa

@MainActor
struct ClaudeWriteToolsTests {
    private let container: ModelContainer
    private let permissions: ClaudePermissions
    private let gojek = Experience(kind: .professional, organization: "Gojek", role: "iOS Engineer", impacts: ["Rebuilt checkout"])
    private let unconfirmed = Experience(kind: .professional, organization: "Imported", role: "Unconfirmed", status: .needsReview)
    private let resume: Resume

    init() throws {
        container = try ModelContainer.civa(inMemory: true)
        permissions = ClaudePermissions(defaults: try #require(UserDefaults(suiteName: "ClaudeWriteToolsTests-\(UUID())")))
        resume = Resume(title: "Master Resume", document: ResumeBuilder.document(from: .init(experiences: [gojek])))
        resume.isMaster = true
        var document = resume.document
        document.format.font = .georgia
        resume.document = document
        let context = container.mainContext
        [gojek, unconfirmed].forEach { context.insert($0) }
        context.insert(resume)
        try context.save()
    }

    private func call(_ tool: String, _ arguments: [String: String]) -> ClaudeLink.Reply {
        ClaudeTools.answer(.init(tool: tool, arguments: arguments), container: container, permissions: permissions)
    }

    private func fetch<M: PersistentModel>(_ type: M.Type) throws -> [M] {
        try ModelContext(container).fetch(FetchDescriptor<M>())
    }

    private var entryID: UUID { resume.document.sections[0].entries[0].id }

    @Test func refusesWithoutSuggestPermission() throws {
        permissions.read = [.resumes]
        let reply = call("suggest_resume_edit", ["resume_id": resume.id.uuidString, "summary": "New", "note": "x"])
        #expect(!reply.ok)
        #expect(try fetch(ClaudeProposal.self).isEmpty)
        #expect(try fetch(ClaudeActivity.self).map(\.kind) == [.denied])
    }

    @Test func resumeEditIsStoredNotApplied() throws {
        permissions.suggest = [.resumes]
        let request = ClaudeRequest(kind: .writeSummary, targetID: resume.id, targetTitle: "Master Resume")
        container.mainContext.insert(request)
        try container.mainContext.save()

        let entries = #"[{"entry_id":"\#(entryID)","bullets":["Led the SwiftUI rebuild of checkout"]},{"entry_id":"\#(UUID())","bullets":["ghost"]}]"#
        let reply = call("suggest_resume_edit", [
            "resume_id": resume.id.uuidString, "request_id": request.id.uuidString,
            "summary": "iOS engineer.", "entries": entries, "note": "Tightened wording",
        ])
        #expect(reply.ok)
        #expect(reply.text.contains("1 entries were left out"))
        #expect(resume.document.summary.isEmpty)  // nothing changed yet

        let proposal = try #require(try fetch(ClaudeProposal.self).first)
        let edit = try #require(proposal.decode(ClaudeProposal.ResumeEdit.self))
        #expect(edit.entries.count == 1)
        #expect(try fetch(ClaudeRequest.self).first?.status == .answered)

        var document = resume.document
        ClaudeDecisions.apply(edit, to: &document)
        #expect(document.summary == "iOS engineer.")
        #expect(document.sections[0].entries[0].bullets == ["Led the SwiftUI rebuild of checkout"])

        ClaudeDecisions.record(proposal.id, .applied, container: container)
        #expect(try fetch(ClaudeProposal.self).first?.status == .applied)
        #expect(try fetch(ClaudeActivity.self).contains { $0.kind == .approved })
    }

    @Test func profileEditsOnlyTouchAllowedFields() throws {
        permissions.suggest = [.experience]
        #expect(!call("suggest_profile_edit", ["record_id": gojek.id.uuidString, "field": "headline", "text": "x", "note": "x"]).ok)
        #expect(call("suggest_profile_edit", ["record_id": gojek.id.uuidString, "field": "impacts", "lines": #"["Cut drop-off 14%"]"#, "note": "x"]).ok)
        let edit = try #require(try fetch(ClaudeProposal.self).first?.decode(ClaudeProposal.RecordEdit.self))
        gojek.apply(edit)
        #expect(gojek.impacts == ["Cut drop-off 14%"])
    }

    @Test func draftUsesConfirmedSharedRecordsAndTheMastersLayout() throws {
        permissions.suggest = [.resumes]
        permissions.read = [.experience]
        let records = #"[{"record_id":"\#(gojek.id)","bullets":["Shipped GoPay checkout in SwiftUI"]},{"record_id":"\#(unconfirmed.id)"}]"#
        let reply = call("create_resume_draft", ["title": "Grab Draft", "records": records, "summary": "Payments iOS engineer.", "note": "For Grab"])
        #expect(reply.ok)
        #expect(reply.text.contains("1 ids were left out"))
        let draft = try #require(try fetch(Resume.self).first { $0.title == "Grab Draft" })
        #expect(draft.isClaudeDraft)
        #expect(draft.document.summary == "Payments iOS engineer.")
        #expect(draft.document.format.font == .georgia)
        let entries = draft.document.sections.flatMap(\.entries)
        #expect(entries.map(\.title) == ["iOS Engineer"])
        #expect(entries[0].bullets == ["Shipped GoPay checkout in SwiftUI"])
        #expect(try fetch(ClaudeProposal.self).first?.kind == .resumeDraft)
    }

    /// Spec §5.7: the workspace's default template wins over the Master's look; Claude never sees templates.
    @Test func draftStartsWithTheDefaultTemplate() throws {
        permissions.suggest = [.resumes]
        permissions.read = [.experience]
        let context = container.mainContext
        var look = ResumeDocument.blank
        look.format.apply(.tech)
        look.sections[0].style = SectionStyle(layout: .oneLine)
        let template = try ResumeTemplates.save(look, named: "Compact", in: context)
        ResumeTemplates.setDefault(template, in: context)
        try context.save()

        let records = #"[{"record_id":"\#(gojek.id)"}]"#
        #expect(call("create_resume_draft", ["title": "Grab Draft", "records": records, "note": "For Grab"]).ok)
        let draft = try #require(try fetch(Resume.self).first { $0.title == "Grab Draft" })
        #expect(draft.document.format.layout == .tech)
        #expect(draft.document.format.customTemplateID == template.id)
        #expect(draft.document.sections.first?.style == SectionStyle(layout: .oneLine))
    }

    /// No default template: the draft takes the Master's whole look, so its template link stays
    /// honest and "Update from This Resume" doesn't wipe the template's section styles.
    @Test func draftWithoutDefaultTakesTheMastersSectionStyles() throws {
        permissions.suggest = [.resumes]
        permissions.read = [.experience]
        let context = container.mainContext
        let template = try ResumeTemplates.save(resume.document, named: "Compact", in: context)
        var look = resume.document
        look.format.apply(.tech)
        look.format.customTemplateID = template.id
        look.sections[0].style = SectionStyle(layout: .oneLine)
        resume.document = look
        try context.save()

        let records = #"[{"record_id":"\#(gojek.id)"}]"#
        #expect(call("create_resume_draft", ["title": "Grab Draft", "records": records, "note": "For Grab"]).ok)
        let draft = try #require(try fetch(Resume.self).first { $0.title == "Grab Draft" })
        #expect(draft.document.format == look.format)
        #expect(draft.document.format.customTemplateID == template.id)
        #expect(draft.document.sections.first { $0.kind == .experience }?.style == SectionStyle(layout: .oneLine))
    }

    @Test func importRecordsGoToReview() throws {
        permissions.suggest = [.experience]
        let records = #"[{"category":"experience","title":"Software Engineer","subtitle":"Pertamina","start":"2024-03","current":true,"bullets":["Built a portal"]},{"category":"spaceship","title":"x"}]"#
        #expect(call("suggest_profile_records", ["source": "CV.pdf", "records": records, "note": "From your CV"]).ok)
        let payload = try #require(try fetch(ClaudeProposal.self).first?.decode(ClaudeProposal.ProfileImport.self))
        let draft = ClaudeDecisions.draft(from: payload)
        #expect(draft.items.count == 1)
        #expect(draft.items[0].start == YearMonth(year: 2024, month: 3))
        #expect(draft.items[0].isCurrent)

        permissions.suggest = []
        #expect(!call("suggest_profile_records", ["source": "CV.pdf", "records": records, "note": "x"]).ok)
    }

    @Test func pendingRequestsDescribeTheTask() throws {
        let request = ClaudeRequest(kind: .improveBullets, targetID: gojek.id, targetTitle: "iOS Engineer")
        container.mainContext.insert(request)
        try container.mainContext.save()
        let text = call("get_pending_requests", [:]).text
        #expect(text.contains(request.id.uuidString))
        #expect(text.contains("suggest_profile_edit"))
        #expect(call("finish_request", ["request_id": request.id.uuidString, "note": "Experience isn't shared", "failed": "true"]).ok)
        #expect(try fetch(ClaudeRequest.self).first?.status == .failed)
        #expect(call("get_pending_requests", [:]).text.contains("No pending requests"))
    }

    @Test func askNeedsAConnectionAndPermission() {
        let ask = ClaudeAsk.Ask(kind: .writeSummary, category: .resumes, targetID: resume.id, targetTitle: "Master")
        #expect(ClaudeAsk.send(ask, container: container, permissions: permissions, connected: false).id == "notConnected")
        #expect(ClaudeAsk.send(ask, container: container, permissions: permissions, connected: true).id == "notAllowed")
    }

    /// Asking only queues the request and names it for the notice; Claude opens from Requests.
    @Test func askQueuesWithoutOpeningClaude() throws {
        permissions.suggest.insert(.resumes)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("untouched", forType: .string)
        let ask = ClaudeAsk.Ask(kind: .writeSummary, category: .resumes, targetID: resume.id, targetTitle: "Master")
        guard case .queued(let title, nil) = ClaudeAsk.send(ask, container: container, permissions: permissions, connected: true)
        else { Issue.record("not queued"); return }
        #expect(title == "Write a summary for “Master”")
        #expect(try fetch(ClaudeRequest.self).map(\.status) == [.pending])
        #expect(pasteboard.string(forType: .string) == "untouched")
    }

    /// Posting shows the banner; clicking it hides it and asks RootView to open Requests.
    @Test func openingTheBannerGoesToRequests() {
        let notice = ClaudeRequestNotice()
        notice.post("Write a summary for “Master”")
        #expect(notice.banner == "Write a summary for “Master”")
        notice.open()
        #expect(notice.banner == nil)
        #expect(notice.opensRequests)
    }

    private func tailorAsk(for application: JobApplication) -> ClaudeAsk.Ask {
        ClaudeAsk.Ask(
            kind: .tailorResume, category: .resumes, targetID: resume.id, targetTitle: "Master Resume",
            applicationID: application.id, makesCopy: true
        )
    }

    private func stripe() throws -> JobApplication {
        let application = JobApplication(company: "Stripe", position: "iOS Engineer")
        application.jobDescription = "Swift, payments"
        container.mainContext.insert(application)
        try container.mainContext.save()
        return application
    }

    @Test func tailorCopyQueuesOnACopy() throws {
        let application = try stripe()
        permissions.suggest.insert(.resumes)
        let outcome = ClaudeAsk.tailorCopy(tailorAsk(for: application), container: container, permissions: permissions, connected: true)
        let resumes = try fetch(Resume.self)
        #expect(resumes.count == 2)
        let copy = try #require(resumes.first { $0.id != resume.id })
        #expect(copy.title == "Stripe Application")
        #expect(copy.targetPosition == "iOS Engineer")
        #expect(copy.document == resume.document)
        #expect(try fetch(ClaudeRequest.self).first?.targetID == copy.id)
        #expect(try fetch(JobApplication.self).first?.resume?.id == copy.id)
        guard case .queued(_, let opened) = outcome else { Issue.record("not queued"); return }
        #expect(opened?.id == copy.id)
    }

    @Test func tailorCopyKeepsAnExistingLink() throws {
        let application = try stripe()
        application.resume = resume
        try container.mainContext.save()
        permissions.suggest.insert(.resumes)
        _ = ClaudeAsk.tailorCopy(tailorAsk(for: application), container: container, permissions: permissions, connected: true)
        #expect(try fetch(JobApplication.self).first?.resume?.id == resume.id)
    }

    @Test func tailorCopyNeedsConnectionAndPermission() throws {
        let ask = tailorAsk(for: try stripe())
        #expect(ClaudeAsk.tailorCopy(ask, container: container, permissions: permissions, connected: false).id == "notConnected")
        #expect(ClaudeAsk.tailorCopy(ask, container: container, permissions: permissions, connected: true).id == "notAllowed")
        #expect(try fetch(Resume.self).count == 1)
        #expect(try fetch(ClaudeRequest.self).isEmpty)
    }
}
