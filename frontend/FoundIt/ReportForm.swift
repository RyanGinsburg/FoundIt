import SwiftUI
import PhotosUI

struct ReportForm: View {
    let lost: Bool
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var location = ""
    @State private var details = ""
    @State private var date = Date()
    @State private var category = "other"
    @State private var custody = "keeping"
    @State private var desk = ""
    @State private var options: Options?
    @State private var photos: [PhotosPickerItem] = []
    @State private var error: String?
    @State private var busy = false
    @State private var confirm = false
    @State private var saved: Item?
    @State private var uploaded = 0
    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("Title", text: $title)
                    Picker("Category", selection: $category) {
                        ForEach(options?.categories ?? ["other"], id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Description", text: $description, axis: .vertical)
                    TextField("Location", text: $location)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }.disabled(saved != nil)
                if lost {
                    Section("Ownership verification") {
                        TextField("Private details only you know", text: $details, axis: .vertical)
                        Text("These details cannot be edited after submission.").font(.caption)
                    }.disabled(saved != nil)
                } else {
                    Section("Pickup") {
                        Picker("Custody", selection: $custody) {
                            ForEach(options?.custodyTypes ?? ["keeping"], id: \.self) { Text($0).tag($0) }
                        }
                        if custody == "desk" {
                            Picker("Desk", selection: $desk) {
                                Text("Choose a desk").tag("")
                                ForEach(options?.deskLocations ?? [], id: \.self) { Text($0).tag($0) }
                            }
                        }
                    }.disabled(saved != nil)
                    Section("Photos") {
                        PhotosPicker(selection: $photos, maxSelectionCount: 5, matching: .images) {
                            Label("Select photos (\(photos.count))", systemImage: "photo")
                        }.disabled(saved != nil)
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                Button(busy ? "Saving…" : saved == nil ? "Submit report" : "Retry remaining photos") {
                    if lost && saved == nil { confirm = true } else { Task { await submit() } }
                }.disabled(busy || options == nil || title.isEmpty || location.isEmpty || description.isEmpty || (lost && details.isEmpty) || (!lost && custody == "desk" && desk.isEmpty))
            }
            .navigationTitle(lost ? "Report Lost" : "Report Found")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { if saved != nil { onSaved() }; dismiss() }.disabled(busy) } }
            .task { do { options = try await APIClient.shared.options() } catch { self.error = error.localizedDescription } }
            .confirmationDialog("Private details cannot be changed. Submit?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Confirm report") { Task { await submit() } }
            }
        }
    }
    private func submit() async {
        busy = true
        defer { busy = false }
        do {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            if saved == nil {
                saved = try await APIClient.shared.createItem(NewItem(title: title, description: description, category: category, location: location, itemDate: formatter.string(from: date), type: lost ? "lost" : "found", privateDetails: lost ? details : nil, custodyType: lost ? nil : custody, deskLocation: !lost && custody == "desk" ? desk : nil))
            }
            if let saved {
                for photo in photos.dropFirst(uploaded) {
                    guard let data = try await photo.loadTransferable(type: Data.self), let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.75) else { throw APIError(message: "Unable to read photo") }
                    _ = try await APIClient.shared.uploadPhoto(itemID: saved.id, jpegData: jpeg)
                    uploaded += 1
                }
            }
            onSaved()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
