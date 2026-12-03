//
//  ChooseLogoPopover.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 03/12/26.
//

import SwiftUI

/// Picks the logo for a name that doesn't match a brand by itself, like a branch's legal name
/// using the parent company's logo. Only the picked website is kept (see `Brandfetch`).
struct ChooseLogoPopover: View {
    let name: String
    let onPick: (String) -> Void
    let onRemove: () -> Void

    @State private var query: String
    @State private var website = ""
    /// Live results only; Brandfetch's terms don't allow keeping them.
    @State private var brands: [Brandfetch.Brand] = []
    @State private var isSearching = true

    init(name: String, onPick: @escaping (String) -> Void, onRemove: @escaping () -> Void) {
        self.name = name
        self.onPick = onPick
        self.onRemove = onRemove
        _query = State(initialValue: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Choose Logo").font(.headline)
            TextField("Search Brands", text: $query, prompt: Text("Search brands"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
            results
            Divider()
            HStack(spacing: Space.s) {
                TextField("Or Website", text: $website, prompt: Text("Or website, like gojek.com"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .onSubmit(useWebsite)
                Button("Use", action: useWebsite)
                    .disabled(Organization.domain(fromWebsite: website) == nil)
            }
            Button("Remove Logo", action: onRemove)
                .buttonStyle(.link)
        }
        .padding(Space.l)
        .frame(width: 320)
        .task(id: query) { await search() }
    }

    @ViewBuilder private var results: some View {
        if brands.isEmpty {
            Text(isSearching ? "Searching…" : "No brands found.")
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        } else {
            VStack(spacing: 2) {
                ForEach(brands) { brand in
                    Button { onPick(brand.domain) } label: {
                        HStack(spacing: Space.s) {
                            AsyncImage(url: brand.icon) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                                .frame(width: 20, height: 20)
                                .clipShape(.rect(cornerRadius: 4))
                            Text(brand.title).lineLimit(1)
                            Spacer(minLength: Space.s)
                            Text(brand.domain).foregroundStyle(Color.textSecondary).lineLimit(1)
                        }
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(brand.title), \(brand.domain)")
                }
            }
        }
    }

    private func useWebsite() {
        if let domain = Organization.domain(fromWebsite: website) { onPick(domain) }
    }

    private func search() async {
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else {
            brands = []
            isSearching = false
            return
        }
        isSearching = true
        // Debounce: typing again cancels this task before the request goes out.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await Brandfetch.search(query)) ?? []
        guard !Task.isCancelled else { return }
        brands = found
        isSearching = false
    }
}

#Preview {
    ChooseLogoPopover(name: "PT Gojek Indonesia", onPick: { _ in }, onRemove: {})
        .previewEnvironment()
}
