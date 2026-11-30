//
//  SchemaV1.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import SwiftData

// ponytail: one live schema with lightweight migration (proven by MigrationTests on a 1.2.0 store). A change lightweight migration can't do needs the previous shapes frozen in a VersionedSchema and a migration plan with a custom stage.
/// The models Civa's store holds. 1.0.0 was written by Civa 1.0–1.2; 2.0.0 (Civa 1.3) adds an
/// application's job link and location, and custom resume templates.
nonisolated enum CivaSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            PersonalInfo.self,
            Experience.self,
            Education.self,
            Project.self,
            Achievement.self,
            Certification.self,
            Skill.self,
            JobApplication.self,
            Resume.self,
            Organization.self,
            ResumeSnapshot.self,
            SupportingDocument.self,
            ClaudeActivity.self,
            ClaudeRequest.self,
            ClaudeProposal.self,
            ResumeTemplate.self,
        ]
    }
}
