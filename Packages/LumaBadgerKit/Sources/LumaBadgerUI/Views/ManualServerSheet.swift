#if canImport(UIKit)
import SwiftUI

public struct ManualServerSheet: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var host = ""
    @State private var port = "8080"
    @State private var useHTTPS = false
    @State private var pin = ""
    @State private var deviceName = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (optional)", text: $name)
                        .textInputAutocapitalization(.words)
                    TextField("Host, IP address or full URL", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !host.contains("://") {
                        TextField("Port", text: $port)
                            .keyboardType(.numberPad)
                        Toggle("Use HTTPS", isOn: $useHTTPS)
                            .onChange(of: useHTTPS) { _, secure in
                                if port == "8080" || port == "443" {
                                    port = secure ? "443" : "8080"
                                }
                            }
                    }
                } header: {
                    Text("Server Address")
                } footer: {
                    Text("Enter a host and port, or paste a full address such as https://media.example.com/lumabadger.")
                }

                Section {
                    TextField("Device Name", text: $deviceName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                } header: {
                    Text("This Device")
                } footer: {
                    Text("This name is shared with the server so you can recognize this device later.")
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
                    Text("Pairing PIN")
                } footer: {
                    Text("Enter the PIN shown in the server dashboard to create a device token.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                if let preview = addressPreview {
                    Section("Will Connect To") {
                        Text(preview.absoluteString)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Add Server")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if deviceName.isEmpty {
                    deviceName = app.deviceName
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Pair") { submit() }
                            .disabled(!canSubmit)
                    }
                }
            }
        }
    }

    private var addressPreview: URL? {
        ServerAddress.makeURL(host: host, port: Int(port), secure: useHTTPS)
    }

    private var canSubmit: Bool {
        pin.count == 6 && addressPreview != nil
    }

    @MainActor
    private func submit() {
        guard let url = addressPreview else {
            errorMessage = AppEnvironmentError.invalidAddress.localizedDescription
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await app.pairAndSave(
                    name: name,
                    baseURL: url,
                    pin: pin,
                    deviceName: deviceName
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}
#endif
