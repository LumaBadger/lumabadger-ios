import Foundation
import Observation
import StoreKit

public enum TipProduct: String, CaseIterable, Identifiable, Sendable {
    case coffee = "lumabadger.tip.coffee"
    case annual = "lumabadger.tip.annual"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .coffee: return "Buy a Coffee"
        case .annual: return "Year of Coffee"
        }
    }

    public var subtitle: String {
        switch self {
        case .coffee: return "A one-time thank-you for LumaBadger"
        case .annual: return "A larger one-time thank-you. Does not renew."
        }
    }

    public var systemImage: String {
        switch self {
        case .coffee: return "cup.and.saucer.fill"
        case .annual: return "calendar.badge.clock"
        }
    }
}

/// Loads and purchases voluntary StoreKit 2 tips. Tips are consumables and
/// never unlock functionality.
@MainActor
@Observable
public final class TipStore {
    public enum LoadState: Equatable, Sendable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    public private(set) var products: [Product] = []
    public private(set) var state: LoadState = .idle
    public private(set) var purchasingID: String?
    public var thankYou: TipProduct?
    public var errorMessage: String?

    public init() {}

    public func loadProducts() async {
        guard state != .loading else { return }
        state = .loading
        do {
            let fetched = try await Product.products(for: TipProduct.allCases.map(\.rawValue))
            products = fetched.filter { $0.type == .consumable }.sorted { lhs, rhs in
                let lhsIndex = TipProduct(rawValue: lhs.id).flatMap(TipProduct.allCases.firstIndex) ?? .max
                let rhsIndex = TipProduct(rawValue: rhs.id).flatMap(TipProduct.allCases.firstIndex) ?? .max
                return lhsIndex < rhsIndex
            }
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    public func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    public func purchase(_ product: Product) async {
        guard purchasingID == nil else { return }
        guard product.type == .consumable, TipProduct(rawValue: product.id) != nil else {
            errorMessage = "Only one-time tips are available."
            return
        }
        purchasingID = product.id
        defer { purchasingID = nil }

        do {
            let result = try await product.purchase()
            switch result {
            case let .success(verification):
                let transaction = try verified(verification)
                await transaction.finish()
                thankYou = TipProduct(rawValue: product.id)
            case .userCancelled:
                break
            case .pending:
                errorMessage = "Your tip is pending approval. Thank you for your patience."
            @unknown default:
                errorMessage = "The App Store returned an unknown purchase result."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case let .verified(value):
            return value
        case let .unverified(_, error):
            throw error
        }
    }
}
