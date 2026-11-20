#if canImport(UIKit)
import SwiftUI

public struct PairingSheet: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    private let target: PairingTarget
    @State private var pin = ""
    @State private var isPairing = false
    @State private var errorMessage: String?

    public init(target: PairingTarget) {
        self.target = target
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(target.name)
                            .font(.headline)
                        Text(target.baseURL.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    TextField("6-digit PIN", text: $pin)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.system(.title2, design: .monospaced))
                        .onChange(of: pin) { _, newValue in
                            let filtered = String(newValue.filter(\.isNumber).prefix(6))
                            if filtered != newValue {
                                pin = filtered
                            }
                        }
                } header: {
                    Text("Server PIN")
                } footer: {
                    Text("A PIN is shown on your OpenVideo server's web dashboard.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(target.existingBookmark == nil ? "Pair Server" : "Re-pair Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isPairing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isPairing {
                        ProgressView()
                    } else {
                        Button("Pair") { pair() }
                            .disabled(pin.count != 6)
                    }
                }
            }
        }
    }

    @MainActor
    private func pair() {
        guard pin.count == 6 else { return }
        isPairing = true
        errorMessage = nil
        Task {
            do {
                if let bookmark = target.existingBookmark {
                    try await app.pairExisting(bookmark, pin: pin)
                } else {
                    try await app.pairAndSave(name: target.name, baseURL: target.baseURL, pin: pin)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isPairing = false
        }
    }
}
#endif
