//
//  SectionStyleResolver.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation

/// A section's look with nothing left open: the template's defaults with the section's own
/// choices on top.
nonisolated struct ResolvedSectionStyle: Equatable {
    var order: SectionStyle.Order
    var title: SectionStyle.Emphasis
    var organization: SectionStyle.Emphasis
    var dates: SectionStyle.Emphasis
    var location: SectionStyle.Emphasis
    var locationPlacement: SectionStyle.LocationPlacement
    var layout: SectionStyle.Layout
    /// Dates sit with the title, except in Tech's organization-first sections where they sit with
    /// the organization; this stays put when the order flips. Location belongs to the organization, except Tech's organization-first sections.
    var datesBelongToTitle: Bool
    /// True only for Tech's organization-first sections, where today's output prints location on
    /// the title line. Like dates, it stays with its element when the order flips.
    var locationBelongsToTitle: Bool
}

nonisolated enum SectionStyleResolver {
    /// Reproduces what `ResumeRenderer` printed before styles existed when `style` is nil.
    static func resolve(
        kind: ResumeSection.Kind, template: ResumeFormat.Template, hasOrganization: Bool, style: SectionStyle?
    ) -> ResolvedSectionStyle {
        let defaultOrder: SectionStyle.Order = [.experience, .organizational, .education].contains(kind)
            && template != .classic && hasOrganization ? .organizationFirst : .titleFirst
        let order = style?.order ?? defaultOrder
        let techOrganizationFirst = template == .tech && defaultOrder == .organizationFirst
        // Where today's templates put location: right column with organization-first, else inline.
        var resolved = ResolvedSectionStyle(
            order: order, title: .bold, organization: .italic, dates: .bold, location: .italic,
            locationPlacement: defaultOrder == .organizationFirst ? .right : .withOrganization,
            layout: .twoLines, datesBelongToTitle: !techOrganizationFirst,
            locationBelongsToTitle: techOrganizationFirst
        )
        if order == .organizationFirst {
            resolved.organization = .bold
            switch template {
            case .harvard:
                resolved.title = kind == .education ? .regular : .bold
                resolved.dates = .regular
                resolved.location = .regular
            // MIT: location rides the bold organization line, dates the italic title line.
            case .mit, .classic:
                resolved.title = .italic
                resolved.dates = .italic
                resolved.location = .bold
            // Tech prints dates on the organization line and location on the title line.
            case .tech:
                resolved.title = .italic
                resolved.dates = .bold
                resolved.location = .italic
            }
        }
        guard let style else { return resolved }
        resolved.title = style.title ?? resolved.title
        resolved.organization = style.organization ?? resolved.organization
        resolved.dates = style.dates ?? resolved.dates
        resolved.location = style.location ?? resolved.location
        resolved.locationPlacement = style.locationPlacement ?? resolved.locationPlacement
        resolved.layout = style.layout ?? resolved.layout
        return resolved
    }
}
