import SwiftUI
import SwiftData

struct ShelfDestinationPicker: View {
    let choose: (UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FolderRecord.sortIndex) private var folders: [FolderRecord]

    var body: some View {
        let tree = FolderTree(folders: folders)
        NavigationStack {
            Ledger {
                Button {
                    select(nil)
                } label: {
                    HStack(spacing: Space.x3) {
                        Image(systemName: "books.vertical")
                            .frame(width: 20)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.x1) {
                            Text("All notebooks").font(.headline).foregroundStyle(Color.ink)
                            Text("Keep it off a shelf").font(.subheadline).foregroundStyle(Color.textSecondary)
                        }
                    }
                }
                .accessibilityIdentifier("shelf.destination.all")

                ForEach(tree.ordered, id: \.self) { id in
                    if let folder = folders.first(where: { $0.id == id }) {
                        Button {
                            select(id)
                        } label: {
                            HStack(spacing: Space.x3) {
                                SpineChip(cloth: folder.cloth)
                                    .frame(width: 20)
                                    .accessibilityHidden(true)
                                Text(tree.path(of: id))
                                    .font(.headline)
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .accessibilityIdentifier("shelf.destination.\(id.uuidString)")
                    }
                }
            }
            .background(Color.desk)
            .navigationTitle("Choose a Shelf")
            .barGround(.desk)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                CancelToolbarItem { dismiss() }
            }
        }
        .presentationCornerRadius(Radius.sheet)
        .appModels()
    }

    private func select(_ id: UUID?) {
        choose(id)
        dismiss()
    }
}
