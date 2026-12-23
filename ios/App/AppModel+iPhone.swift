import FinanceCore
import Foundation
import WidgetKit

/// O que só existe no iPhone: widgets, Dynamic Island e Modo compras.
extension AppModel {
    /// Deixa os dados novos prontos para os widgets e a Dynamic Island.
    func publish(_ data: Finances, inBackground: Bool) async {
        AppGroup.glance = Glance(data)
        WidgetCenter.shared.reloadAllTimelines()
        await DueBills.sync(data, canStart: !inBackground)
    }

    /// Sem conta, nada de valores nos widgets nem na Dynamic Island.
    func unpublish() async {
        AppGroup.glance = nil
        AppGroup.shopping = nil
        shopping = nil
        WidgetCenter.shared.reloadAllTimelines()
        await ShoppingActivity.sync()
        await DueBills.endAll()
    }

    /// Ao voltar para o app, a Dynamic Island pode ter mudado as compras.
    func resume() async {
        reloadShopping()
        await ShoppingActivity.startIfNeeded()
    }

    // MARK: Modo compras

    func startShopping() {
        if shopping == nil {
            let free = data?.month(current, current: current).summary.free
            shopping = ShoppingRecord(session: ShoppingSession(), free: free)
            AppGroup.shopping = shopping
            Task { await ShoppingActivity.startIfNeeded() }
        }
        sheet = .shopping
    }

    func changeShopping(_ change: (inout ShoppingSession) -> Void) {
        guard var record = shopping else { return }
        change(&record.session)
        shopping = record
        AppGroup.shopping = record
        Task { await ShoppingActivity.sync() }
    }

    /// A Dynamic Island também muda as compras.
    func reloadShopping() { shopping = AppGroup.shopping }

    func finishShopping() async {
        AppGroup.shopping = nil
        shopping = nil
        await ShoppingActivity.sync()
    }

    /// Abre o formulário preenchido. As compras só terminam quando ele é salvo.
    func registerShopping(onCard: Bool) {
        guard let session = shopping?.session, let data else { return }
        if onCard {
            sheet = .purchase(
                PurchaseDraft(
                    cards: data.cards, month: current, amount: session.total,
                    description: session.summary),
                fromShopping: true)
        } else {
            sheet = .entry(
                EntryDraft(
                    kind: .expense, month: current, amount: session.total,
                    description: session.summary, category: .groceries, balances: balances),
                fromShopping: true)
        }
    }
}
