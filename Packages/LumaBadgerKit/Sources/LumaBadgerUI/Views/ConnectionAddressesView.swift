#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore

/// Lets the user choose, add, edit or remove saved addresses for one server
/// without pairing again. The saved pairing token is reused.
public struct ConnectionAddressesView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var editor: AddressEditorDraft?

    private let bookmarkID: UUID

    public init(bookmarkID: UUID) {
        self.bookmarkID = bookmarkID
    }

    public var body: some View {
        Group {
            if let bookmark {
                Form {
                    Section {
                        ForEach(bookmark.endpoints) { endpoint in
                            Button {
                                Task {
                                    await app.selectConnectionAddress(
                                        endpoint.id,
                                        for: bookmarkID
                                    )
                                }
                            } label: {
                                endpointRow(
                                    endpoint,
                                    isActive: endpoint.id == bookmark.activeEndpointID
                                )
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task {
                                        await app.removeConnectionAddress(
                                            endpoint.id,
                                            from: bookmarkID
                                        )
                                    }
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                                .disabled(bookmark.endpoints.count <= 1)

                                Button {
                                    editor = AddressEditorDraft(endpoint: endpoint)
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                        }
                    } header: {
                        Text("Addresses")
                    } footer: {
                        Text("The server is checked before the saved pairing is used at a new address. Add an external HTTPS address to connect over a VPN or away from home.")
                    }
                }
            } else {
                ContentUnavailableView(
                    "Server Not Found",
                    systemImage: "server.rack",
                    description: Text("This saved server is no longer available.")
                )
            }
        }
        .navigationTitle("Connection Addresses")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editor = AddressEditorDraft()
                } label: {
                    Label("Add Address", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editor) { draft in
            AddressEditorSheet(bookmarkID: bookmarkID, draft: draft)
        }
    }

    private var bookmark: ServerBookmark? {
        app.savedBookmarks.first { $0.id == bookmarkID }
    }

    private func endpointRow(_ endpoint: ServerEndpoint, isActive: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(endpoint.displayName)
                    .foregroundStyle(.primary)
                Text(endpoint.url.absoluteString)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(endpoint.kind.title)
                    if endpoint.addedByUser {
                        Text("Added by you")
                    }
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Active address")
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct AddressEditorDraft: Identifiable {
    let id = UUID()
    var endpointID: UUID?
    var label = ""
    var url = ""

    init() {}

    init(endpoint: ServerEndpoint) {
        endpointID = endpoint.id
        label = endpoint.label ?? ""
        url = endpoint.url.absoluteString
    }
}

private struct AddressEditorSheet: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    let bookmarkID: UUID
    let draft: AddressEditorDraft

    @State private var label: String
    @State private var url: String
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(bookmarkID: UUID, draft: AddressEditorDraft) {
        self.bookmarkID = bookmarkID
        self.draft = draft
        _label = State(initialValue: draft.label)
        _url = State(initialValue: draft.url)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://media.example.com", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("Address")
                } footer: {
                    Text("Use an http or https address. External addresses should use https.")
                }

                Section("Label") {
                    TextField("Home VPN", text: $label)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(draft.endpointID == nil ? "Add Address" : "Edit Address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving || normalizedURL == nil)
                }
            }
        }
    }

    private var normalizedURL: URL? {
        let text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let candidate = URL(string: text),
              let scheme = candidate.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = candidate.host,
              !host.isEmpty else {
            return nil
        }
        return candidate
    }

    private func save() async {
        guard let normalizedURL else {
            errorMessage = "Enter a complete http or https address."
            return
        }

        isSaving = true
        errorMessage = nil
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved: Bool
        if let endpointID = draft.endpointID {
            saved = await app.updateConnectionAddress(
                endpointID,
                in: bookmarkID,
                url: normalizedURL,
                label: trimmedLabel
            )
        } else {
            saved = await app.addConnectionAddress(
                to: bookmarkID,
                url: normalizedURL,
                label: trimmedLabel
            )
        }
        isSaving = false

        if saved {
            dismiss()
        } else {
            errorMessage = "That address is already saved, or could not be saved."
        }
    }
}
#endif
