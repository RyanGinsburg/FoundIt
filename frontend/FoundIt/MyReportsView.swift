import SwiftUI

/// Every lost and found report the user has made.
struct MyReportsView: View {
    enum Filter: String, CaseIterable { case all = "All", lost = "Lost", found = "Found" }

    @State private var items: [Item] = []
    @State private var filter = Filter.all
    @State private var search = ""
    @State private var loaded = false
    @State private var error: String?

    private var shown: [Item] {
        items.filter { item in
            switch filter {
            case .all: break
            case .lost: if !item.isLost { return false }
            case .found: if item.isLost { return false }
            }
            return search.isEmpty
                || item.title.localizedCaseInsensitiveContains(search)
                || (item.location ?? "").localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if let error { Text(error).foregroundStyle(.red) }
                if loaded && shown.isEmpty && error == nil {
                    Text(!search.isEmpty ? "No reports match \"\(search)\"."
                         : filter == .all ? "No reports yet. Use Lost Something or Found Something on Home."
                         : "No \(filter.rawValue.lowercased()) reports.")
                        .foregroundStyle(.secondary)
                }

                ForEach(shown) { item in
                    NavigationLink {
                        ReportDetail(item: item)
                    } label: {
                        ReportRow(item: item)
                    }
                }
            }
            .navigationTitle("My Reports")
            .searchable(text: $search, prompt: "Search my reports")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        do {
            items = try await APIClient.shared.myItems()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}

/// One report in a list: title, Lost/Found badge, where, when, and status.
struct ReportRow: View {
    let item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title).font(.headline)
                Spacer()
                Badge(text: item.typeText, color: item.typeColor)
            }
            Text("\(item.location ?? "") • \(item.dateText)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(item.statusText)
                .font(.caption)
                .foregroundStyle(item.isActive ? Color.secondary : Color.green)
        }
        .padding(.vertical, 2)
    }
}
