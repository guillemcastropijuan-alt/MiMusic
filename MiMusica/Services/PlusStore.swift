import Observation
import StoreKit
import SwiftUI
import UIKit

/// My Music Plus: quién lo tiene, la compra con Apple y la pantalla para hacerse Plus.
/// Los precios de verdad se ponen en App Store Connect con estos dos identificadores.
@MainActor
@Observable
final class PlusStore {
    static let shared = PlusStore()

    static let monthlyID = "com.guillem.mimusica.plus.monthly"
    static let lifetimeID = "com.guillem.mimusica.plus.lifetime"
    /// Diseños propios que se pueden guardar sin Plus
    static let freeDesigns = 3

    private(set) var monthly: Product?
    private(set) var lifetime: Product?
    private(set) var hasTrial = false
    /// Compra activa. Se recuerda para que Plus funcione al abrir la app y sin conexión
    private(set) var purchasedID: String? = UserDefaults.standard.string(forKey: "plusPurchasedID")
    private(set) var working = false
    var message: String?

    /// Versión del creador (instalada con Sideloadly): Plus desbloqueado. En la App Store
    /// el archivo embedded.mobileprovision no existe, así que allí nunca se activa.
    let isCreator: Bool = {
        let flagged = Bundle.main.object(forInfoDictionaryKey: "MMCreatorBuild") as? Bool ?? false
        return flagged && Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil
    }()
    /// Solo para el creador: ver la app como la ve alguien sin Plus
    var simulateFree: Bool = UserDefaults.standard.bool(forKey: "plusSimulateFree") {
        didSet { UserDefaults.standard.set(simulateFree, forKey: "plusSimulateFree") }
    }

    var isPlus: Bool { (isCreator && !simulateFree) || purchasedID != nil }

    var monthlyPrice: String { monthly?.displayPrice ?? "1,99 €" }
    var lifetimePrice: String { lifetime?.displayPrice ?? "14,99 €" }

    @ObservationIgnored private var updates: Task<Void, Never>?

    private init() {}

    /// Al abrir la app: mira qué hay comprado y escucha renovaciones, códigos y devoluciones
    func start() async {
        if updates == nil {
            updates = Task {
                for await result in StoreKit.Transaction.updates {
                    if case .verified(let t) = result { await t.finish() }
                    await self.refresh()
                }
            }
        }
        await refresh()
        await loadProducts()
    }

    func loadProducts() async {
        guard monthly == nil || lifetime == nil,
              let products = try? await Product.products(for: [Self.monthlyID, Self.lifetimeID]) else { return }
        monthly = products.first { $0.id == Self.monthlyID }
        lifetime = products.first { $0.id == Self.lifetimeID }
        if let sub = monthly?.subscription, sub.introductoryOffer?.paymentMode == .freeTrial {
            hasTrial = await sub.isEligibleForIntroOffer
        }
    }

    func refresh() async {
        var found: String?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            if t.productID == Self.lifetimeID { found = t.productID }
            else if t.productID == Self.monthlyID, found == nil { found = t.productID }
        }
        if purchasedID != found { purchasedID = found }
        UserDefaults.standard.set(found, forKey: "plusPurchasedID")
    }

    func buy(_ product: Product?) async {
        guard let product else {
            message = loc("Las compras funcionarán cuando la app esté en la App Store.")
            return
        }
        working = true
        defer { working = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if case .verified(let t) = result {
                    await t.finish()
                    await refresh()
                }
            case .pending:
                message = loc("La compra está pendiente de aprobación.")
            default:
                break
            }
        } catch {
            message = loc("No se ha podido completar la compra. Inténtalo otra vez.")
        }
    }

    func restore() async {
        working = true
        defer { working = false }
        try? await AppStore.sync()
        await refresh()
        message = purchasedID != nil ? loc("¡Listo! Ya tienes Plus.") : loc("No se ha encontrado ninguna compra con tu cuenta de Apple.")
    }

    /// Códigos de regalo creados en App Store Connect
    func redeemCode() async {
        guard let scene = Self.scene else { return }
        do {
            try await AppStore.presentOfferCodeRedeemSheet(in: scene)
            await refresh()
        } catch {
            message = loc("Los códigos funcionarán cuando la app esté en la App Store.")
        }
    }

    func manageSubscription() async {
        guard let scene = Self.scene else { return }
        try? await AppStore.showManageSubscriptions(in: scene)
        await refresh()
    }

    // MARK: - Candados

    /// true si tiene Plus; si no, abre la pantalla de Plus
    @discardableResult
    func require() -> Bool {
        if isPlus { return true }
        presentPaywall()
        return false
    }

    /// Se abre encima de lo que haya delante (también desde hojas y menús)
    func presentPaywall(attempt: Int = 0) {
        guard var top = Self.scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        if top.presentedViewController != nil, attempt < 15 {
            // Un menú o una hoja se está cerrando: espera a que acabe
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.presentPaywall(attempt: attempt + 1) }
            return
        }
        guard !(top is UIHostingController<PlusView>) else { return }
        top.present(UIHostingController(rootView: PlusView()), animated: true)
    }

    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}
