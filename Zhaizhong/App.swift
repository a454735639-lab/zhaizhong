import SwiftUI

@main
struct ZhaizhongApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
        }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var query = ""
    @Published var regionFilter: String? = nil
    @Published var statusFilter: String? = nil
    @Published var onlyAnomaly = false

    let dataset: Dataset

    init() {
        dataset = Dataset.load()
    }

    var regions: [String] {
        let set = Set(dataset.records.map(\.region).filter { !$0.isEmpty })
        return set.sorted()
    }

    var statuses: [String] {
        let set = Set(dataset.records.map(\.stockStatus).filter { !$0.isEmpty })
        return set.sorted()
    }

    var results: [Record] {
        dataset.records.filter { r in
            if let g = regionFilter, r.region != g { return false }
            if let s = statusFilter, r.stockStatus != s { return false }
            if onlyAnomaly, !r.docs.contains(where: DocCatalog.isAnomaly) { return false }
            return r.matches(query)
        }
    }

    var isFiltering: Bool {
        regionFilter != nil || statusFilter != nil || onlyAnomaly || !query.isEmpty
    }

    func clearFilters() {
        query = ""
        regionFilter = nil
        statusFilter = nil
        onlyAnomaly = false
    }
}
