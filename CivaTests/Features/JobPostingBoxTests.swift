//
//  JobPostingBoxTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import AppKit
import Testing
@testable import Civa

@MainActor
struct JobPostingBoxTests {
    /// A click anywhere in the box lands in the text: the text view fills it even with one line,
    /// and still grows past it for a long posting.
    @Test func textViewFillsTheBox() throws {
        let scroll = PasteCapturingEditor.scrollView()
        let view = try #require(scroll.documentView as? NSTextView)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 80), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView?.addSubview(scroll)
        view.string = "https://example.com/jobs/1"
        scroll.frame = NSRect(x: 0, y: 0, width: 300, height: 80)
        scroll.tile()
        #expect(view.frame.height >= 80)
        #expect(view.frame.width == scroll.contentSize.width)

        view.string = Array(repeating: "A line of the posting", count: 40).joined(separator: "\n")
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(view.frame.height > 80)
    }
}
