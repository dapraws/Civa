//
//  ElementLookChip.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 02/12/26.
//

import SwiftUI

/// The words a section's own entries use for the two lines the style controls.
nonisolated enum SectionStyleLabels {
    static func labels(for kind: ResumeSection.Kind) -> (title: String, organization: String) {
        switch kind {
        case .experience, .organizational: (String(localized: "Role"), String(localized: "Company"))
        case .education: (String(localized: "Degree"), String(localized: "School"))
        case .certifications: (String(localized: "Name"), String(localized: "Issuer"))
        case .achievements: (String(localized: "Title"), String(localized: "Issuer"))
        case .projects: (String(localized: "Name"), String(localized: "Role"))
        case .skills: (String(localized: "Name"), String(localized: "Details"))
        }
    }
}

/// One element's look as a chip printed in that look ("Semibold · Gray"); clicking it opens a
/// small popover for weight, style and color (spec §5.3). Shows the resolved look; each choice
/// writes only its own field, and an all-nil look is stored as nil.
struct ElementLookChip: View {
    let title: String
    @Binding var look: SectionStyle.ElementLook?
    let resolved: ResolvedLook
    @State private var isOpen = false
    @FocusState private var focusedRow: Int?

    var body: some View {
        Button { isOpen = true } label: {
            Text(Self.chipText(resolved))
                .fontWeight(resolved.weight.fontWeight)
                .italic(resolved.italic)
                .foregroundStyle(resolved.color == .gray ? Color.textSecondary : Color.textPrimary)
                .padding(.horizontal, Space.s)
                .padding(.vertical, 2)
                .background(Color.surface, in: .rect(cornerRadius: Radius.control))
                .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Color.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityValue(Self.chipText(resolved))
        .accessibilityHint("Opens weight, style, and color")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { popover }
    }

    private var popover: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title).font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.m, verticalSpacing: Space.s) {
                row("Weight", id: 0, selection: edit(\.weight, resolved.weight),
                    options: SectionStyle.Weight.allCases.map { ($0, $0.title, nil) })
                row("Style", id: 1, selection: edit(\.italic, resolved.italic),
                    options: [(false, String(localized: "Upright"), nil), (true, String(localized: "Italic"), nil)])
                row("Color", id: 2, selection: edit(\.color, resolved.color),
                    options: SectionStyle.TextColor.allCases.map { ($0, $0.title, $0 == .gray ? Color(white: 0.38) : Color.black) })
            }
            Button("Use Template Look") { look = nil }
                .buttonStyle(.link)
                .disabled(look == nil)
        }
        .padding(Space.l)
        .frame(width: 320)
    }

    private func row<Value: Hashable>(
        _ label: LocalizedStringKey, id: Int, selection: Binding<Value>, options: [(Value, String, Color?)]
    ) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(Color.textSecondary)
                .gridColumnAlignment(.trailing)
            HStack(spacing: 2) {
                ForEach(options.indices, id: \.self) { index in
                    let (value, name, dot) = options[index]
                    let isSelected = selection.wrappedValue == value
                    Button { selection.wrappedValue = value } label: {
                        HStack(spacing: Space.xs) {
                            if let dot { Circle().fill(dot).frame(width: 8, height: 8).overlay(Circle().strokeBorder(Color.hairline)) }
                            Text(name).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .foregroundStyle(isSelected ? Color.onAccent : Color.textPrimary)
                        .background(isSelected ? Color.accent : .clear, in: .rect(cornerRadius: Radius.control - 1))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(Color.surface, in: .rect(cornerRadius: Radius.control))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Color.hairline))
            .frame(width: 200)
            // One focus stop per row; left/right arrows move the selection (as SegmentedTabs does).
            .focusable()
            .focused($focusedRow, equals: id)
            .focusEffectDisabled()
            .civaFocusRing(RoundedRectangle(cornerRadius: Radius.control), isFocused: focusedRow == id)
            .onKeyPress(.leftArrow) { move(-1, in: options, selection: selection) }
            .onKeyPress(.rightArrow) { move(1, in: options, selection: selection) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(options.first { $0.0 == selection.wrappedValue }.map { "\($0.1), selected" } ?? "")
        }
    }

    private func move<Value: Hashable>(_ step: Int, in options: [(Value, String, Color?)], selection: Binding<Value>) -> KeyPress.Result {
        guard let index = options.firstIndex(where: { $0.0 == selection.wrappedValue }) else { return .ignored }
        let next = index + step
        if options.indices.contains(next) { selection.wrappedValue = options[next].0 }
        return .handled
    }

    /// Reads the resolved value; writes only this field, and drops the look when nothing is set.
    private func edit<Value>(_ key: WritableKeyPath<SectionStyle.ElementLook, Value?>, _ current: Value) -> Binding<Value> {
        Binding(
            get: { current },
            set: {
                var next = look ?? SectionStyle.ElementLook()
                next[keyPath: key] = $0
                look = next.isEmpty ? nil : next
            }
        )
    }

    /// "Bold", "Italic", "Regular", "Semibold Italic · Gray": weight and slant, then color when gray.
    nonisolated static func chipText(_ resolved: ResolvedLook) -> String {
        var words: [String] = []
        if resolved.weight != .regular { words.append(resolved.weight.title) }
        if resolved.italic { words.append(String(localized: "Italic")) }
        let shape = words.isEmpty ? SectionStyle.Weight.regular.title : words.joined(separator: " ")
        return resolved.color == .gray ? "\(shape) · \(resolved.color.title)" : shape
    }
}

nonisolated extension SectionStyle.Weight {
    var title: String {
        switch self {
        case .regular: String(localized: "Regular")
        case .semibold: String(localized: "Semibold")
        case .bold: String(localized: "Bold")
        }
    }

    var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .semibold: .semibold
        case .bold: .bold
        }
    }
}

nonisolated extension SectionStyle.TextColor {
    var title: String {
        switch self {
        case .black: String(localized: "Black")
        case .gray: String(localized: "Gray")
        }
    }
}

#Preview("Light") {
    @Previewable @State var look: SectionStyle.ElementLook? = .init(weight: .semibold, color: .gray)
    ElementLookChip(title: "Dates", look: $look, resolved: ResolvedLook.regular.merged(look))
        .padding(Space.xl)
}

#Preview("Dark") {
    @Previewable @State var look: SectionStyle.ElementLook? = nil
    ElementLookChip(title: "Dates", look: $look, resolved: ResolvedLook.regular.merged(look))
        .padding(Space.xl)
        .preferredColorScheme(.dark)
}
