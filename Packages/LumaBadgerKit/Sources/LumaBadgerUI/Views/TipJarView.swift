#if canImport(UIKit)
import SwiftUI
import StoreKit

public struct TipJarView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = TipStore()

    private enum TipAlert: Identifiable {
        case thankYou
        case error(String)

        var id: String {
            switch self {
            case .thankYou: "thankYou"
            case .error(let message): "error-\(message)"
            }
        }

        var title: String {
            switch self {
            case .thankYou: "Thank You"
            case .error: "Tip Unavailable"
            }
        }

        var message: String {
            switch self {
            case .thankYou: "Your support keeps LumaBadger free for everyone."
            case .error(let message): message
            }
        }
    }

    private var currentAlert: TipAlert? {
        if store.thankYou != nil { return .thankYou }
        if let message = store.errorMessage { return .error(message) }
        return nil
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        Image(systemName: "heart.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.pink)
                            .accessibilityHidden(true)

                        Text("Support LumaBadger")
                            .font(.title2.weight(.bold))

                        Text("LumaBadger is free and open source. Every feature stays free. A tip is a way to say thanks.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    if store.state == .loading {
                        ProgressView("Loading tips…")
                            .padding()
                    }

                    if case let .failed(message) = store.state {
                        VStack(spacing: 8) {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.center)
                            Button("Try Again") {
                                Task { await store.loadProducts() }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding()
                    }

                    ForEach(TipProduct.allCases) { tip in
                        tipCard(tip)
                    }

                    Text("Both tips are one-time purchases. Neither renews or unlocks features.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(20)
            }
            .navigationTitle("Tip Jar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                if store.state == .idle {
                    await store.loadProducts()
                }
            }
            .alert(
                currentAlert?.title ?? "",
                isPresented: Binding(
                    get: { currentAlert != nil },
                    set: { if !$0 {
                        store.thankYou = nil
                        store.errorMessage = nil
                    } }
                ),
                presenting: currentAlert
            ) { alert in
                switch alert {
                case .thankYou:
                    Button("You're Welcome") { store.thankYou = nil }
                case .error:
                    Button("OK", role: .cancel) { store.errorMessage = nil }
                }
            } message: { alert in
                Text(alert.message)
            }
        }
    }

    private func tipCard(_ tip: TipProduct) -> some View {
        HStack(spacing: 14) {
            Image(systemName: tip.systemImage)
                .font(.title2)
                .foregroundStyle(.pink)
                .frame(width: 40)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(tip.title)
                    .font(.headline)
                Text(tip.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            purchaseButton(for: tip)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func purchaseButton(for tip: TipProduct) -> some View {
        if let product = store.product(for: tip.id) {
            Button {
                Task { await store.purchase(product) }
            } label: {
                if store.purchasingID == tip.id {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(product.displayPrice)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
            .disabled(store.purchasingID != nil)
            .accessibilityLabel("\(tip.title), \(product.displayPrice)")
        } else {
            Button("Unavailable") {}
                .buttonStyle(.bordered)
                .disabled(true)
        }
    }
}
#endif
