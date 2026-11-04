import SwiftUI

/// Service menu list — matches services/index.tsx
struct ServicesListView: View {
    var body: some View {
        List {
            // TODO: Fetch menus from page config
            Text("Service menus will appear here")
                .foregroundStyle(Theme.textSecondary)
        }
        .navigationTitle("Services")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: ServicesRoute.importServices) {
                    Image(systemName: "square.and.arrow.down")
                }
            }
        }
    }
}

/// Menu detail/editor — matches services/[menuId].tsx
struct ServiceMenuDetailView: View {
    let menuId: String

    var body: some View {
        Text("Menu Detail: \(menuId)")
            .navigationTitle("Menu")
        // TODO: Menu items CRUD
    }
}

/// Service import — matches services/import.tsx
struct ServiceImportView: View {
    var body: some View {
        Text("Import Services")
            .navigationTitle("Import")
        // TODO: AI import flow
    }
}
