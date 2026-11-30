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

    /// Saves the link into Job Link, then reads that one page. `hasBox`: false for Fill Empty Fields.
    func fill(link url: URL, into editor: RecordEditor<JobApplication>, hasBox: Bool = true) {
        editor.binding(\.jobLink).wrappedValue = url.absoluteString
        message = nil
        isWorking = true
        task?.cancel()
        task = Task {
            let html = try? await JobPostingFetcher.page(at: url)
            var fields = html.map(JobPostingReader.fields(fromPage:)) ?? JobPostingFields()
            if let html, fields.isEmpty || fields.fromTitleOnly {
                fields = await Self.read(text: JobPostingReader.plainText(fromHTML: html), html: nil, rules: fields)
            }
            guard !Task.isCancelled else { return }
            isWorking = false
            apply(fields, to: editor, hasBox: hasBox)
        }
    }

    /// Guesses from pasted text; `html` is the web flavor of the same paste, when it had one.
    func fill(text: String, html: String?, into editor: RecordEditor<JobApplication>) {
        message = nil
        isWorking = true
        task?.cancel()
        task = Task {
            let fields = await Self.read(text: text, html: html, rules: JobPostingReader.fields(fromPaste: text, html: html))
            guard !Task.isCancelled else { return }
            isWorking = false
            apply(fields, to: editor, hasBox: true)
        }
    }

    private static func read(text: String, html: String?, rules: JobPostingFields) async -> JobPostingFields {
        let enabled = UserDefaults.standard.bool(forKey: JobPostingModelReader.settingKey)
        return await JobPostingModelReader.read(text: text, html: html, rules: rules, enabled: enabled, usable: enabled && JobPostingModelReader.isUsable(for: text))
    }

    func cancel() {
        task?.cancel()
        isWorking = false
    }

    /// The box closed: stop any read and drop its message, which talks about the box.
    func close() {
        cancel()
        message = nil
    }

    private func apply(_ fields: JobPostingFields, to editor: RecordEditor<JobApplication>, hasBox: Bool) {
        var filled: [String] = []
        editor.update { filled = $0.fillEmptyFields(from: fields) }
        message = JobPostingFill.message(filled: filled, fields: fields, hasBox: hasBox)
    }
}

/// The box at the top of a new application: paste a link or the posting, press Fill.
struct JobPostingBox: View {
    let editor: RecordEditor<JobApplication>
    let filler: JobPostingFiller
    let close: () -> Void

    @State private var text = ""
    /// The web flavor of the last paste into the box, with the plain text it came with.
    @State private var lastPaste: (html: String, plain: String)?

    private var input: JobPostingInput { JobPostingInput.classify(text) }

    var body: some View {
        Section {
            PasteCapturingEditor(text: $text) { html, plain in
                lastPaste = html.flatMap { html in plain.map { (html, $0) } }
            } onReturn: {
                guard case .link = input else { return false }
                fill()
                return true
            }
            .frame(minHeight: 80)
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
            filler.fill(text: pasted, html: pastedHTML(matching: pasted), into: editor)
        }
    }

    /// The web flavor captured at the paste, while the box still holds just that paste.
    private func pastedHTML(matching pasted: String) -> String? {
        guard let lastPaste, squeezed(lastPaste.plain) == squeezed(pasted) else { return nil }
        return lastPaste.html
    }

    private func squeezed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// A plain-text editor that hands over the clipboard's web (HTML) flavor when you paste. Read
/// inside your own paste, the clipboard raises no macOS paste prompt; read later, it can.
struct PasteCapturingEditor: NSViewRepresentable {
    @Binding var text: String
    /// The HTML and plain flavors of a paste (either may be missing).
    let onPaste: (_ html: String?, _ plain: String?) -> Void
    /// Return was pressed; true when it was handled, so no new line goes in.
    let onReturn: () -> Bool

    final class TextView: NSTextView {
        var onPaste: ((String?, String?) -> Void)?

        override func paste(_ sender: Any?) {
            let board = NSPasteboard.general
            onPaste?(board.string(forType: .html), board.string(forType: .string))
            super.paste(sender)
        }
    }

    /// Keeps the text view at least as tall as the box, so a click anywhere in the box lands in
    /// the text, not just on its first lines.
    final class ScrollView: NSScrollView {
        override func tile() {
            super.tile()
            guard let view = documentView as? NSTextView else { return }
            let size = contentSize
            view.minSize = NSSize(width: 0, height: size.height)
            view.setFrameSize(NSSize(width: size.width, height: view.frame.height))
            view.sizeToFit()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PasteCapturingEditor

        init(_ parent: PasteCapturingEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            selector == #selector(NSResponder.insertNewline(_:)) && parent.onReturn()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Self.scrollView()
        (scroll.documentView as? TextView)?.delegate = context.coordinator
        return scroll
    }

    /// The scroll view and its text view, without the SwiftUI wiring.
    static func scrollView() -> ScrollView {
        let view = TextView()
        view.isRichText = false
        view.allowsUndo = true
        view.font = .preferredFont(forTextStyle: .body)
        view.textColor = .labelColor
        view.drawsBackground = false
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(String(localized: "Job link or posting"))
        let scroll = ScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? TextView else { return }
        view.onPaste = onPaste
        if view.string != text { view.string = text }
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
