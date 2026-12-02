//
//  SectionStyleResolver.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation

/// One element's look with nothing left open.
nonisolated struct ResolvedLook: Equatable {
    var weight: SectionStyle.Weight
    var italic: Bool
    var color: SectionStyle.TextColor

    static let bold = ResolvedLook(weight: .bold, italic: false, color: .black)
    static let italic = ResolvedLook(weight: .regular, italic: true, color: .black)
    static let regular = ResolvedLook(weight: .regular, italic: false, color: .black)

    /// This look with the fields `override` sets on top.
    func merged(_ override: SectionStyle.ElementLook?) -> ResolvedLook {
        ResolvedLook(
            weight: override?.weight ?? weight, italic: override?.italic ?? italic, color: override?.color ?? color)
    }
}

/// A section's look with nothing left open: the template's defaults with the section's own
/// choices on top.
nonisolated struct ResolvedSectionStyle: Equatable {
    var order: SectionStyle.Order
    var title: ResolvedLook
    var organization: ResolvedLook
    var dates: ResolvedLook
    var location: ResolvedLook
    var locationPlacement: SectionStyle.LocationPlacement
    var layout: SectionStyle.Layout
    /// Between title parts and organization parts ("iOS Engineer, Gojek").
    var joinSeparator: String = ", "
    /// Between organization and location.
    var locationSeparator: String = " · "
    /// Between location and dates in the right column; a dash stays a middot there because date ranges already use one.
    var rightSeparator: String = " · "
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
        resolved.title = resolved.title.merged(style.title)
        resolved.organization = resolved.organization.merged(style.organization)
        resolved.dates = resolved.dates.merged(style.dates)
        resolved.location = resolved.location.merged(style.location)
        if let separator = style.separator {
            resolved.joinSeparator = separator.text
            resolved.locationSeparator = separator.text
            if separator != .dash { resolved.rightSeparator = separator.text }
        }
        resolved.locationPlacement = style.locationPlacement ?? resolved.locationPlacement
        resolved.layout = style.layout ?? resolved.layout
        return resolved
    }
}
