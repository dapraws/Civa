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
    @Binding var look: SectionStyle.ElementLook?
    let resolved: ResolvedLook
    @State private var isOpen = false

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
        VStack(alignment: .leading, spacing: Space.s) {
            choice("Weight", selection: edit(\.weight, resolved.weight)) {
                ForEach(SectionStyle.Weight.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            choice("Style", selection: edit(\.italic, resolved.italic)) {
                Text("Upright").tag(false)
                Text("Italic").tag(true)
            }
            choice("Color", selection: edit(\.color, resolved.color)) {
                ForEach(SectionStyle.TextColor.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        .padding(Space.m)
        .frame(width: 240)
    }

    private func choice<Value: Hashable, Items: View>(
        _ title: LocalizedStringKey, selection: Binding<Value>, @ViewBuilder items: () -> Items
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
            Picker(title, selection: selection) { items() }
                .pickerStyle(.segmented)
                .labelsHidden()
        }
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

#Preview {
    @Previewable @State var look: SectionStyle.ElementLook? = .init(weight: .semibold, color: .gray)
    ElementLookChip(look: $look, resolved: ResolvedLook.regular.merged(look))
        .padding(Space.xl)
}
