//
//  JobPostingBox.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import AppKit
import SwiftUI

/// Reads a job link or pasted posting into an application's empty fields (spec 5.4).
/// Everything it fills is an ordinary unsaved edit.
@MainActor @Observable
final class JobPostingFiller {
    private(set) var message: String?
    private(set) var isWorking = false
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Saves the link into Job Link, then reads that one page.
    func fill(link url: URL, into editor: RecordEditor<JobApplication>) {
        editor.binding(\.jobLink).wrappedValue = url.absoluteString
        message = nil
        isWorking = true
        task?.cancel()
        task = Task {
            let html = try? await JobPostingFetcher.page(at: url)
            guard !Task.isCancelled else { return }
            isWorking = false
            apply(html.map(JobPostingReader.fields(fromPage:)) ?? JobPostingFields(), to: editor)
        }
    }

    /// Guesses from pasted text; `html` is the clipboard's web flavor of the same paste, when it has one.
    func fill(text: String, html: String?, into editor: RecordEditor<JobApplication>) {
        apply(JobPostingReader.fields(fromPaste: text, html: html), to: editor)
    }

    func cancel() {
        task?.cancel()
        isWorking = false
    }

    private func apply(_ fields: JobPostingFields, to editor: RecordEditor<JobApplication>) {
        var filled: [String] = []
        editor.update { filled = $0.fillEmptyFields(from: fields) }
        message = JobPostingFill.message(filled: filled, fields: fields)
    }
}

/// The box at the top of a new application: paste a link or the posting, press Fill.
struct JobPostingBox: View {
    let editor: RecordEditor<JobApplication>
    let filler: JobPostingFiller
    let close: () -> Void

    @State private var text = ""

    private var input: JobPostingInput { JobPostingInput.classify(text) }

    var body: some View {
        Section {
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 80)
                .scrollContentBackground(.hidden)
                .accessibilityLabel("Job link or posting")
                .onKeyPress(.return) {
                    guard case .link = input else { return .ignored }
                    fill()
                    return .handled
                }
            HStack(spacing: Space.m) {
                if filler.isWorking {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { filler.cancel() }
                        .civaButton(.secondary)
                } else {
                    Button("Fill", action: fill)
                        .civaButton(.primary)
                        .disabled(text.isBlank)
                }
                if let message = filler.message, !filler.isWorking {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: {
            HStack {
                SectionTitle("Paste a job link or the posting")
                Spacer()
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .civaButton(.textLink)
                    .help("Close")
            }
        }
    }

    private func fill() {
        switch input {
        case .link(let url):
            filler.fill(link: url, into: editor)
        case .text(let pasted):
            filler.fill(text: pasted, html: clipboardHTML(matching: pasted), into: editor)
        }
    }

    /// The browser's web flavor of the last copy, when it is what's in the box.
    // ponytail: read when you press Fill, not at the paste itself; a copy made after pasting
    // fails the text match and falls back to plain text. Use onPasteCommand if that ever bites.
    private func clipboardHTML(matching pasted: String) -> String? {
        let board = NSPasteboard.general
        guard let html = board.string(forType: .html), let plain = board.string(forType: .string),
              squeezed(plain) == squeezed(pasted) else { return nil }
        return html
    }

    private func squeezed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

#Preview("Job Box") {
    Form {
        JobPostingBox(editor: .preview(), filler: JobPostingFiller(), close: {})
    }
    .civaForm()
    .frame(width: 600, height: 300)
    .previewEnvironment()
}
