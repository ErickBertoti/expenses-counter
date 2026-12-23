import FinanceCore
import Foundation

/// O que só existe no Mac: os avisos de vencimento.
extension AppModel {
    /// Não espera os avisos: na primeira vez, eles dependem de você responder ao pedido do sistema.
    func publish(_ data: Finances, inBackground: Bool) async {
        Task { await DueReminders.sync(data) }
    }
    func unpublish() async { DueReminders.removeAll() }
    func resume() async {}
}
