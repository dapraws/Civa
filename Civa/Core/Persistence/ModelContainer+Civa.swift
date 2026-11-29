//
//  ModelContainer+Civa.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import Foundation
import SwiftData

extension ModelContainer {
    /// Civa's store. Pass `storeURL` to open a specific file (tests) or `inMemory` for previews.
    /// Autosave is off: every write is saved explicitly, and inline editing relies on rollback.
    static func civa(storeURL: URL? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CivaSchema.self)
        let configuration = if let storeURL {
            ModelConfiguration(schema: schema, url: storeURL)
        } else {
            ModelConfiguration("Civa", schema: schema, isStoredInMemoryOnly: inMemory)
        }
        // No migration plan: SwiftData's lightweight migration adds new defaulted columns (see CivaSchema).
        let container = try ModelContainer(for: schema, configurations: configuration)
        container.mainContext.autosaveEnabled = false
        convertTextGrades(in: container.mainContext)
        return container
    }

    /// Grades used to be free text; read the ones that parse into a number and scale.
    /// ponytail: runs on every launch (one fetch of Education); move it into a custom migration stage if Civa ever needs one.
    private static func convertTextGrades(in context: ModelContext) {
        let records = (try? context.fetch(FetchDescriptor<Education>(predicate: #Predicate { $0.gradeValue == nil && $0.grade != "" }))) ?? []
        guard records.map({ $0.convertTextGrade() }).contains(true) else { return }
        try? context.save()
    }
}
