import StoreKit
import SwiftUI

@MainActor
@Observable
final class PremiumStore {
    static let trialID = "de.toensing.enetmobilegate.trial7"
    static let unlockID = "de.toensing.enetmobilegate.pro"
    private static let trialDuration: TimeInterval = 7 * 24 * 60 * 60

    private(set) var unlocked = false
    private var trialActive = false
    private(set) var trialEnd: Date?
    private(set) var trial: Product?
    private(set) var pro: Product?
    private(set) var busy = false
    private(set) var loading = false
    private(set) var loaded = false
    var message: String?

    var hasAccess: Bool { unlocked || (trialActive && trialEnd.map { $0 > Date() } == true) }

    func monitor() async {
        async let initial: Void = refresh()
        for await update in StoreKit.Transaction.updates {
            await process(update)
        }
        await initial
    }

    func refresh() async {
        var purchased = false
        var end: Date?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil, transaction.productType == .nonConsumable else { continue }
            switch transaction.productID {
            case Self.unlockID: purchased = true
            case Self.trialID: end = transaction.originalPurchaseDate.addingTimeInterval(Self.trialDuration)
            default: break
            }
        }
        unlocked = purchased
        trialEnd = end
        trialActive = end.map { $0 > Date() } == true
    }

    func expireTrial(at end: Date?) async {
        guard let end, end > Date() else { return }
        do { try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow))) }
        catch { return }
        trialActive = trialEnd.map { $0 > Date() } == true
    }

    func loadProducts() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let products = try await Product.products(for: [Self.trialID, Self.unlockID])
            trial = products.first { $0.id == Self.trialID && $0.type == .nonConsumable && $0.price == 0 }
            pro = products.first { $0.id == Self.unlockID && $0.type == .nonConsumable }
        } catch {
            pro = nil
            trial = nil
        }
        loaded = true
    }

    func purchase(_ product: Product) async {
        guard !busy else { return }
        if product.id == Self.trialID {
            guard !unlocked, trialEnd == nil, pro != nil else { return }
        }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result): await process(result)
            case .pending: message = "Die Bestätigung durch den App Store steht noch aus."
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = "Der Kauf konnte nicht abgeschlossen werden. Bitte versuche es erneut."
        }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !hasAccess {
                message = trialEnd == nil ? "Es wurde kein Kauf gefunden." : "Die Testphase ist abgelaufen."
            }
        } catch {
            message = "Käufe konnten nicht wiederhergestellt werden. Bitte versuche es erneut."
        }
    }

    private func process(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else {
            message = "Der App Store konnte den Kauf nicht bestätigen."
            return
        }
        guard [Self.trialID, Self.unlockID].contains(transaction.productID) else { return }
        await refresh()
        await transaction.finish()
    }
}

struct PremiumView: View {
    let premium: PremiumStore
    var close: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Gruppen erstellen und gemeinsam steuern", systemImage: "square.stack")
                    Label("Einzelne Aktoren in der Ansicht ausblenden", systemImage: "eye.slash")
                } footer: {
                    Text("Einzelne Aktoren kannst du dauerhaft kostenlos steuern. Nach dem Test werden gespeicherte Gruppen gesperrt und ausgeblendete Aktoren erscheinen wieder.")
                }
                Section {
                    if premium.unlocked {
                        Label("Pro ist freigeschaltet", systemImage: "checkmark.circle")
                    } else {
                        if let end = premium.trialEnd {
                            if premium.hasAccess {
                                Text("Testphase endet am \(end.formatted(date: .abbreviated, time: .shortened)).")
                            } else {
                                Text("Deine Testphase ist abgelaufen.")
                            }
                        } else if let trial = premium.trial, premium.pro != nil {
                            Button("7 Tage kostenlos testen") { Task { await premium.purchase(trial) } }
                        }
                        if let pro = premium.pro {
                            Button("Pro freischalten · \(pro.displayPrice)") { Task { await premium.purchase(pro) } }
                        } else if premium.loading || !premium.loaded {
                            ProgressView("App Store wird geladen")
                        } else {
                            Text("Pro ist im App Store gerade nicht verfügbar.")
                            Button("Erneut laden") { Task { await premium.loadProducts() } }
                        }
                    }
                } footer: {
                    if !premium.unlocked {
                        Text("Der Test läuft nach sieben Tagen automatisch ab. Du kannst Pro danach per Einmalkauf dauerhaft freischalten.")
                    }
                }
                Section {
                    Button("Käufe wiederherstellen") { Task { await premium.restore() } }
                    if let message = premium.message { Text(message).foregroundStyle(.secondary) }
                }
            }
            .disabled(premium.busy)
            .navigationTitle("eNet Remote Pro")
            #if os(macOS)
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top) {
                HStack {
                    Button("Zurück", systemImage: "chevron.left", action: finish)
                    Spacer()
                    Text("eNet Remote Pro").font(.headline)
                    Spacer()
                }
                .padding(12)
            }
            #else
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", action: finish)
                }
            }
            #endif
            .task { await premium.loadProducts() }
        }
    }

    private func finish() {
        if let close { close() } else { dismiss() }
    }
}
