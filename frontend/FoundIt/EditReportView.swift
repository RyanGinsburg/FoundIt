import SwiftUI
import PhotosUI

/// Edit one of your own active reports. Private details can't be edited,
/// and custody can't change after someone has claimed the item (the server
/// refuses and its message is shown).
struct EditReportView: View {
    let item: Item
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var description: String
    @State private var location: String
    @State private var category: String
    @State private var date: Date
    @State private var custody: String
    @State private var desk: String
    @State private var photos: [Photo]
    @State private var newPhotos: [PhotosPickerItem] = []
    @State private var options: Options?
    @State private var error: String?
    @State private var busy = false

    private let maxPhotos = 5

    init(item: Item, onSaved: @escaping () -> Void) {
        self.item = item
        self.onSaved = onSaved
        _title = State(initialValue: item.title)
        _description = State(initialValue: item.description ?? "")
        _location = State(initialValue: item.location ?? "")
        _category = State(initialValue: item.category)
        _date = State(initialValue: APIDate.date(from: item.itemDate) ?? Date())
        _custody = State(initialValue: item.custodyType ?? "keeping")
        _desk = State(initialValue: item.deskLocation ?? "")
        _photos = State(initialValue: item.photos ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("Title", text: $title)
                    Picker("Category", selection: $category) {
                        ForEach(options?.categories ?? [item.category], id: \.self) {
                            Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0)
                        }
                    }
                    TextField("Description", text: $description, axis: .vertical)
                    TextField("Location", text: $location)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }

                if let details = item.privateDetails {
                    Section {
                        Text(details).foregroundStyle(.secondary)
                    } header: {
                        Label("Private details", systemImage: "lock.fill")
                    } footer: {
                        Text("Private details can't be changed after the report is submitted.")
                    }
                }

                if !item.isLost {
                    Section {
                        Picker("Custody", selection: $custody) {
                            ForEach(options?.custodyTypes ?? [custody], id: \.self) { Text(custodyLabel($0)).tag($0) }
                        }
                        if custody == "desk" {
                            Picker("Desk", selection: $desk) {
                                Text("Choose a desk").tag("")
                                ForEach(options?.deskLocations ?? [], id: \.self) { Text($0).tag($0) }
                            }
                        }
                    } header: {
                        Text("Where it is now")
                    } footer: {
                        Text("Can't be changed once someone has claimed the item.")
                    }

                    Section("Photos") {
                        ForEach(photos) { photo in
                            HStack {
                                AuthImage(path: photo.url)
                                    .frame(width: 60, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Spacer()
                                Button("Remove", role: .destructive) { Task { await removePhoto(photo) } }
                                    .disabled(busy)
                            }
                        }
                        if photos.count < maxPhotos {
                            PhotosPicker(selection: $newPhotos, maxSelectionCount: maxPhotos - photos.count, matching: .images) {
                                Label(newPhotos.isEmpty ? "Add photos" : "Add photos (\(newPhotos.count) selected)",
                                      systemImage: "photo.badge.plus")
                            }
                        }
                    }
                }

                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Edit Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(busy || !isValid)
                }
            }
            .task {
                do { options = try await APIClient.shared.options() }
                catch { self.error = error.localizedDescription }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private var isValid: Bool {
        !trimmed(title).isEmpty && !trimmed(description).isEmpty && !trimmed(location).isEmpty
            && (item.isLost || custody != "desk" || !desk.isEmpty)
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func custodyLabel(_ type: String) -> String {
        switch type {
        case "keeping": return "I'm keeping it"
        case "desk": return "Dropped at a desk"
        case "left": return "Left where I found it"
        default: return type
        }
    }

    /// Only the fields that changed, so nothing else is touched on the server.
    private var changes: ItemUpdate {
        var update = ItemUpdate()
        if trimmed(title) != item.title { update.title = trimmed(title) }
        if trimmed(description) != (item.description ?? "") { update.description = trimmed(description) }
        if trimmed(location) != (item.location ?? "") { update.location = trimmed(location) }
        if category != item.category { update.category = category }
        let newDate = APIDate.string(from: date)
        if newDate != item.itemDate { update.itemDate = newDate }
        if !item.isLost {
            let newDesk = custody == "desk" ? desk : nil
            if custody != item.custodyType || newDesk != item.deskLocation {
                update.custodyType = custody
                update.deskLocation = newDesk
            }
        }
        return update
    }

    private var hasChanges: Bool {
        let c = changes
        return c.title != nil || c.description != nil || c.location != nil || c.category != nil
            || c.itemDate != nil || c.custodyType != nil
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            if hasChanges {
                _ = try await APIClient.shared.updateItem(id: item.id, changes)
            }
            for photo in newPhotos {
                guard let data = try await photo.loadTransferable(type: Data.self) else {
                    throw APIError(message: "Unable to read photo")
                }
                photos.append(try await APIClient.shared.uploadPhoto(itemID: item.id, imageData: data))
                newPhotos.removeFirst()
            }
            onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            onSaved()   // some changes may have saved; refresh the report behind the sheet
        }
    }

    private func removePhoto(_ photo: Photo) async {
        busy = true
        defer { busy = false }
        do {
            try await APIClient.shared.deletePhoto(itemID: item.id, photoID: photo.id)
            photos.removeAll { $0.id == photo.id }
            onSaved()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
