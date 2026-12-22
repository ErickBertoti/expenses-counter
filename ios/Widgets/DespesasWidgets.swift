import SwiftUI
import WidgetKit

@main
struct DespesasWidgets: WidgetBundle {
    var body: some Widget {
        BalanceWidget()
        ReceivablesWidget()
        ShoppingLiveActivity()
        DueBillsLiveActivity()
    }
}
