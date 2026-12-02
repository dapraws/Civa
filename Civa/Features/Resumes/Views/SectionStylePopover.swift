//
//  SectionStylePopover.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import SwiftData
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

/// How one section's entries look (spec §5.3). Pickers show what the section prints now, the
/// template's default until a field is chosen; choosing writes only that field.
struct SectionStylePopover: View {
    @Binding var style: SectionStyle?
    let kind: ResumeSection.Kind
    /// The resume's format: its built-in template, and the custom template it started from.
    let format: ResumeFormat
    @Query private var templates: [ResumeTemplate]

    private var labels: (title: String, organization: String) { SectionStyleLabels.labels(for: kind) }

    private var resolved: ResolvedSectionStyle {
        SectionStyleResolver.resolve(kind: kind, template: format.layout, hasOrganization: true, style: style)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Section Style")
                .font(.bodyEmphasis)
                .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.s) {
                row("Order", selection: edit(\.order, resolved.order), value: resolved.order.title(labels)) {
                    ForEach(SectionStyle.Order.allCases, id: \.self) { Text($0.title(labels)).tag($0) }
                }
                row(labels.title, selection: emphasis(\.title, resolved.title), value: Emphasis(resolved.title).title) { emphasisItems }
                row(labels.organization, selection: emphasis(\.organization, resolved.organization), value: Emphasis(resolved.organization).title) { emphasisItems }
                row("Dates", selection: emphasis(\.dates, resolved.dates), value: Emphasis(resolved.dates).title) { emphasisItems }
                row("Location Style", selection: emphasis(\.location, resolved.location), value: Emphasis(resolved.location).title) { emphasisItems }
                row("Location", selection: edit(\.locationPlacement, resolved.locationPlacement), value: resolved.locationPlacement.title(labels)) {
                    ForEach(SectionStyle.LocationPlacement.allCases, id: \.self) { Text($0.title(labels)).tag($0) }
                }
                row("Layout", selection: edit(\.layout, resolved.layout), value: resolved.layout.title) {
                    ForEach(SectionStyle.Layout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Button("Reset to Template", action: resetStyle)
                .civaButton(.secondary, size: .small)
                .disabled(style == resetTarget)
        }
        .padding(Space.l)
        .frame(width: 300)
    }

    /// The linked custom template's style for this kind; the built-in base when there's none.
    private var resetTarget: SectionStyle? {
        ResumeTemplates.resetStyle(for: kind, linkedTo: ResumeTemplates.linked(format, among: templates))
    }

    private func resetStyle() {
        style = resetTarget
    }

    @ViewBuilder private var emphasisItems: some View {
        ForEach(Emphasis.allCases, id: \.self) { Text($0.title).tag($0) }
    }

    private func row<Value: Hashable, Items: View>(
        _ title: String, selection: Binding<Value>, value: String, @ViewBuilder items: () -> Items
    ) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(Color.textSecondary)
            CivaMenuPicker(LocalizedStringKey(title), selection: selection, value: Text(value)) { items() } label: { Text(value) }
        }
    }

    private func emphasis(_ key: WritableKeyPath<SectionStyle, SectionStyle.ElementLook?>, _ current: ResolvedLook) -> Binding<Emphasis> {
        Binding(
            get: { Emphasis(current) },
            set: {
                var next = style ?? SectionStyle()
                next[keyPath: key] = $0.look
                style = next.isEmpty ? nil : next
            }
        )
    }

    /// Reads the resolved value; writes only this field, and drops the style when nothing is set.
    private func edit<Value>(_ key: WritableKeyPath<SectionStyle, Value?>, _ current: Value) -> Binding<Value> {
        Binding(
            get: { current },
            set: {
                var next = style ?? SectionStyle()
                next[keyPath: key] = $0
                style = next.isEmpty ? nil : next
            }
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

/// The popover's three-way choice; C3's form replaces it with weight, italic and color.
private enum Emphasis: CaseIterable {
    case bold, italic, regular

    init(_ look: ResolvedLook) {
        self = look.weight != .regular ? .bold : look.italic ? .italic : .regular
    }

    var look: SectionStyle.ElementLook {
        switch self {
        case .bold: .init(weight: .bold, italic: false)
        case .italic: .init(weight: .regular, italic: true)
        case .regular: .init(weight: .regular, italic: false)
        }
    }

    var title: String {
        switch self {
        case .bold: String(localized: "Bold")
        case .italic: String(localized: "Italic")
        case .regular: String(localized: "Regular")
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

private struct SectionStylePreview: View {
    let kind: ResumeSection.Kind
    @State private var style: SectionStyle?

    var body: some View {
        SectionStylePopover(style: $style, kind: kind, format: { var format = ResumeFormat(); format.apply(.mit); return format }())
            .modelContainer(.preview)
    }
}

#Preview("Experience") { SectionStylePreview(kind: .experience) }
#Preview("Certifications") { SectionStylePreview(kind: .certifications) }
