//
//  FixtureStore.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import CoreData
import Foundation
import Testing
@testable import Civa

/// The Civa 1.2.0 store fixture (`Store-1.2.0.zip`).
enum FixtureStore {
    /// Unzips the fixture into `folder` and returns its store file, checked to be a pre-2.0.0 store.
    static func extract(into folder: URL) throws -> URL {
        let zip = try #require(Bundle(for: FixtureToken.self).url(forResource: "Store-1.2.0", withExtension: "zip"))
        // ditto adds AppleDouble files for extended attributes; they aren't part of the store.
        let files = try ZipReader.files(in: Data(contentsOf: zip)) { path in
            !path.hasPrefix("__MACOSX/") && !path.split(separator: "/").contains { $0.hasPrefix("._") }
        }
        for (path, data) in files {
            let target = folder.appending(path: path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        let store = folder.appending(path: "fixture/Civa.store")
        // Before anything opens it: the fixture must really be a pre-2.0.0 store, or the gate tests no migration.
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store)
        #expect(metadata["NSStoreModelVersionIdentifiers"] as? [String] == ["1.0.0"])
        return store
    }
}
