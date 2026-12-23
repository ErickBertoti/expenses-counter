import FinanceCore
import Foundation
import Supabase

/// Um erro com a mensagem que aparece para a pessoa.
public struct ServiceError: Error, Hashable, Sendable {
    public let message: String

    public static let sessionExpired = ServiceError(message: "Sua sessão expirou. Entre novamente.")
    static let stale = ServiceError(
        message: "Este registro mudou desde que você abriu a tela. Atualize e tente de novo.")
    static let failed = ServiceError(message: "Não foi possível salvar. Atualize e tente novamente.")
}

/// Fala direto com o Supabase, como o site. O RLS garante que cada pessoa só veja o que é seu.
public final class FinanceService: Sendable {
    let client: SupabaseClient

    /// A sessão fica no Keychain do aparelho. No Mac, o Keychain é o mesmo para todos os apps,
    /// então ela precisa de um nome próprio.
    public convenience init(url: URL, key: String, keychain: String? = nil) {
        self.init(
            url: url, key: key,
            storage: keychain.map { KeychainLocalStorage(service: $0) } ?? KeychainLocalStorage())
    }

    init(url: URL, key: String, storage: any AuthLocalStorage) {
        // Sem cache em disco: uma foto aberta não fica guardada no aparelho.
        client = SupabaseClient(
            supabaseURL: url, supabaseKey: key,
            options: .init(
                auth: .init(storage: storage, emitLocalSessionAsInitialSession: true),
                global: .init(session: URLSession(configuration: .ephemeral))))
    }

    // MARK: Sessão

    public var isSignedIn: Bool { client.auth.currentSession != nil }
    public var email: String? { client.auth.currentUser?.email }

    public func signIn(email: String, password: String) async throws {
        do {
            _ = try await client.auth.signIn(email: email, password: password)
        } catch is AuthError {
            throw ServiceError(message: "Email ou senha inválidos.")
        }
    }

    /// Sai só deste aparelho. O login do site continua.
    public func signOut() async {
        try? await client.auth.signOut(scope: .local)
    }

    /// O link do email abre no site, onde a senha é trocada.
    public func requestPasswordReset(email: String, site: URL) async throws {
        try await client.auth.resetPasswordForEmail(
            email, redirectTo: site.appending(path: "auth/confirm")
                .appending(queryItems: [.init(name: "next", value: "/auth/update-password")]))
    }

    private func userID() async throws -> String {
        do {
            return try await client.auth.session.user.id.uuidString.lowercased()
        } catch is AuthError {
            throw ServiceError.sessionExpired
        }
    }

    // MARK: Leitura

    public func load() async throws -> Finances {
        let user = try await userID()
        async let cards: [Card] = pages("cards", user, by: [("is_default", false), ("name", true)])
        async let purchases: [Purchase] = pages(
            "purchases", user, by: [("purchase_date", false), ("created_at", false)])
        async let monthly: [MonthlyExpense] = pages(
            "monthly_expenses", user, by: [("start_month", true), ("created_at", false)])
        async let entries: [Entry] = pages("account_entries", user, by: [("occurred_at", true)])
        async let receivables: [Receivable] = pages("receivables", user, by: [])
        async let photos: [Photo] = pages("photos", user, by: [("created_at", true)])
        async let limits: [SpendingLimit] = client.from("spending_limits")
            .select("month,amount_cents").eq("user_id", value: user).order("month").execute().value
        // Busca de novo, porque o salário pode ter mudado no site.
        async let account = client.auth.user()
        return try await Finances(
            cards: cards, purchases: purchases, monthlyExpenses: monthly, entries: entries,
            receivables: receivables, limits: limits,
            salary: Salary(metadata: account.userMetadata), photos: photos)
    }

    /// Lê além do limite de linhas por consulta. A ordem termina no id para nenhuma se perder.
    private func pages<Row: Decodable & Sendable>(
        _ table: String, _ user: String, by order: [(column: String, ascending: Bool)]
    ) async throws -> [Row] {
        let size = 500
        var rows: [Row] = []
        while true {
            var query: PostgrestTransformBuilder = client.from(table).select().eq("user_id", value: user)
            for (column, ascending) in order { query = query.order(column, ascending: ascending) }
            let page: [Row] = try await query.order("id")
                .range(from: rows.count, to: rows.count + size - 1).execute().value
            rows += page
            if page.count < size { return rows }
        }
    }

    // MARK: Meus gastos e A receber

    /// As fotos só valem para uma entrada ou saída.
    public func apply(_ change: AccountChange, photos: PhotoDraft = .init()) async throws {
        try await upload(photos.added)
        do {
            guard try await write(change, photos) else { throw ServiceError.failed }
        } catch let error as PostgrestError {
            switch (error.code, change) {
            case ("23505", _):
                throw ServiceError(message: "Já existe um saldo nesse horário.")
            case ("P0002", _), ("23503", .receipt):
                throw ServiceError.stale
            case ("23503", let change) where !change.isPayment:
                throw ServiceError(
                    message: "Já existe um recebimento registrado aqui. Exclua o recebimento antes.")
            default:
                throw ServiceError.failed
            }
        }
        await deleteFiles(photos.removed)
    }

    /// Falso quando nenhuma linha mudou.
    private func write(_ change: AccountChange, _ photos: PhotoDraft) async throws -> Bool {
        let user = try await userID()
        switch change {
        case .balance(let id?, let time, let cents):
            return try await updateBalance(id, user: user, time: time, cents: cents)

        case .balance(nil, let time, let cents):
            return try await insert(
                "account_entries", user,
                ["kind": "balance", "occurred_at": .string(time), "amount_cents": .integer(cents)])

        case .entry(let id, let kind, let moment, let cents, let description, let category, let parts):
            // Uma transação só, para um gasto nunca ficar salvo sem a divisão ou as fotos.
            try await client.rpc(
                "save_entry",
                params: [
                    "p_id": .optional(id), "p_kind": .string(kind.rawValue),
                    "p_occurred_at": .string(moment.time), "p_included": .bool(moment.included),
                    "p_amount_cents": .integer(cents), "p_description": .string(description),
                    "p_category": .string(category.rawValue), "p_parts": .parts(parts),
                    "p_added_photos": .ids(photos.added.map(\.id)),
                    "p_removed_photos": .ids(photos.removed),
                ] as JSONObject
            ).execute()
            return true

        case .receipt(let id, let receivableID, let moment, let cents, let description):
            var values = moment.values
            values["amount_cents"] = .integer(cents)
            if let id {
                return try await changed(
                    client.from("account_entries").update(values)
                        .eq("id", value: id).eq("user_id", value: user)
                        .eq("receivable_id", value: receivableID))
            }
            values["receivable_id"] = .string(receivableID)
            values["description"] = .string(description)
            values["kind"] = "income"
            values["category"] = "Outros"
            return try await insert("account_entries", user, values)

        case .payment(let id, let moment, let cents, let cardID, let month, let settles):
            var values = moment.values
            values["kind"] = "payment"
            values["amount_cents"] = .integer(cents)
            values["card_id"] = .string(cardID)
            values["invoice_month"] = .string(month.firstDay)
            values["settles"] = .bool(settles)
            guard let id else { return try await insert("account_entries", user, values) }
            return try await changed(
                client.from("account_entries").update(values)
                    .eq("id", value: id).eq("user_id", value: user).eq("kind", value: "payment"))

        case .deleteEntry(let id):
            let photos: [ID] = try await client.from("photos").select("id")
                .eq("user_id", value: user).eq("entry_id", value: id).execute().value
            let deleted = try await changed(
                client.from("account_entries").delete().eq("user_id", value: user).eq("id", value: id))
            if deleted { await deleteFiles(photos.map(\.id)) }
            return deleted

        case .limit(let month, let cents):
            return try await changed(
                client.from("spending_limits").upsert(
                    [
                        "user_id": .string(user), "month": .string(month.firstDay),
                        "amount_cents": .integer(cents),
                    ] as JSONObject))

        case .removeLimit(let month):
            return try await changed(
                client.from("spending_limits").delete()
                    .eq("user_id", value: user).eq("month", value: month.firstDay))

        case .salary(let salary):
            return try await saveSalary(
                ["amount_cents": .integer(salary.amountCents), "day": .integer(salary.day)])

        case .removeSalary:
            return try await saveSalary(.null)

        case .debt(let id, let person, let cents, let description, let since):
            let values: JSONObject = [
                "person": .string(person), "amount_cents": .integer(cents),
                "description": .string(description), "since": .string(since),
            ]
            guard let id else { return try await insert("receivables", user, values) }
            return try await changed(
                client.from("receivables").update(values)
                    .eq("id", value: id).eq("user_id", value: user))

        case .deleteDebt(let id):
            return try await changed(
                client.from("receivables").delete().eq("user_id", value: user).eq("id", value: id))
        }
    }

    /// O salário fica nos dados da própria conta, então não precisa de tabela.
    private func saveSalary(_ salary: AnyJSON) async throws -> Bool {
        do {
            _ = try await client.auth.update(user: UserAttributes(data: ["salary": salary]))
            return true
        } catch is AuthError {
            return false
        }
    }

    /// Lançamentos "já estava no saldo" ficam no horário exato do saldo, então andam com ele.
    /// As duas gravações não são atômicas. A ordem mantém esses lançamentos no saldo ou antes
    /// dele se a segunda falhar, para nada ser descontado duas vezes.
    private func updateBalance(_ id: String, user: String, time: String, cents: Int) async throws
        -> Bool
    {
        struct Row: Decodable {
            let occurredAt: String
            enum CodingKeys: String, CodingKey { case occurredAt = "occurred_at" }
        }
        func entries() -> PostgrestQueryBuilder { client.from("account_entries") }
        func save() async throws -> Bool {
            try await changed(
                entries().update(
                    ["occurred_at": .string(time), "amount_cents": .integer(cents)] as JSONObject
                ).eq("id", value: id).eq("user_id", value: user).eq("kind", value: "balance"))
        }
        let current: [Row] = try await entries().select("occurred_at")
            .eq("id", value: id).eq("user_id", value: user).eq("kind", value: "balance")
            .execute().value
        guard let from = current.first.map({ Clock.normalize($0.occurredAt) }) else { return false }
        if from == time { return try await save() }

        func moveIncluded() async throws -> [ID] {
            let query = try entries().update(["occurred_at": .string(time)] as JSONObject)
                .eq("user_id", value: user).eq("included", value: true).eq("occurred_at", value: from)
            let moved: PostgrestResponse<[ID]> = try await query.select("id").execute()
            return moved.value
        }
        if time > from {
            guard try await save() else { return false }
            _ = try? await moveIncluded()
            return true
        }

        let moved = try await moveIncluded()
        func undo() async {
            guard !moved.isEmpty else { return }
            // Pelo id: outro saldo pode já ter lançamentos próprios neste horário.
            _ = try? await entries().update(["occurred_at": .string(from)] as JSONObject)
                .eq("user_id", value: user).in("id", values: moved.map(\.id)).execute()
        }
        do {
            let saved = try await save()
            if !saved { await undo() }
            return saved
        } catch {
            await undo()
            throw error
        }
    }

    // MARK: Compras e mensalidades

    public func save(_ purchase: PurchaseChange, photos: PhotoDraft = .init()) async throws {
        _ = try await userID()
        try await upload(photos.added)
        do {
            try await client.rpc(
                "save_purchase",
                params: [
                    "p_id": .optional(purchase.id), "p_card_id": .string(purchase.cardID),
                    "p_description": .string(purchase.description),
                    "p_purchase_date": .string(purchase.purchaseDate),
                    "p_first_installment_month": .string(purchase.firstMonth.firstDay),
                    "p_installment_count": .integer(purchase.installmentCount),
                    "p_total_amount_cents": .integer(purchase.totalCents),
                    "p_notes": .optional(purchase.notes), "p_parts": .parts(purchase.parts),
                    "p_added_photos": .ids(photos.added.map(\.id)),
                    "p_removed_photos": .ids(photos.removed),
                ] as JSONObject
            ).execute()
        } catch let error as PostgrestError where error.code == "23503" {
            throw ServiceError(
                message: "Já existe um recebimento registrado para uma pessoa que você tirou. "
                    + "Exclua o recebimento antes, na aba A receber.")
        } catch let error as PostgrestError where error.code == "P0002" {
            throw ServiceError.stale
        } catch is PostgrestError {
            throw ServiceError.failed
        }
        await deleteFiles(photos.removed)
    }

    public func save(_ expense: MonthlyExpenseChange) async throws {
        let values: JSONObject = [
            "card_id": .string(expense.cardID), "description": .string(expense.description),
            "amount_cents": .integer(expense.amountCents),
            "start_month": .string(expense.startMonth.firstDay),
            "end_month": .optional(expense.endMonth?.firstDay), "notes": .optional(expense.notes),
        ]
        try await saveCardRecord("monthly_expenses", id: expense.id, values)
    }

    public func setPurchase(_ id: String, disabled: Bool) async throws {
        try await saveCardRecord("purchases", id: id, ["is_disabled": .bool(disabled)])
    }

    public func setMonthlyExpense(_ id: String, disabled: Bool) async throws {
        try await saveCardRecord("monthly_expenses", id: id, ["is_disabled": .bool(disabled)])
    }

    private func saveCardRecord(_ table: String, id: String?, _ values: JSONObject) async throws {
        let user = try await userID()
        do {
            let saved =
                if let id {
                    try await changed(
                        client.from(table).update(values).eq("id", value: id).eq("user_id", value: user))
                } else {
                    try await insert(table, user, values)
                }
            guard saved else { throw ServiceError.failed }
        } catch is PostgrestError {
            throw ServiceError.failed
        }
    }

    // MARK: Fotos

    private var files: StorageFileApi { client.storage.from("photos") }

    private func file(_ id: String) async throws -> String { "\(try await userID())/\(id).jpg" }

    /// A imagem, direto do Supabase.
    public func photo(_ id: String) async throws -> Data {
        try await files.download(path: file(id))
    }

    /// Os arquivos vão antes do registro, para um gasto nunca apontar para uma foto que não chegou.
    private func upload(_ photos: [PhotoDraft.New]) async throws {
        for photo in photos {
            do {
                _ = try await files.upload(
                    file(photo.id), data: photo.jpeg, options: .init(contentType: "image/jpeg"))
            } catch let error as StorageError where error.error == "Duplicate" {
                // Já tinha chegado em uma tentativa anterior de salvar.
            } catch is StorageError {
                throw ServiceError(message: "Não foi possível enviar a foto. Tente de novo ou salve sem ela.")
            }
        }
    }

    /// Se falhar, `deleteUnusedFiles` apaga depois. O registro já foi salvo.
    private func deleteFiles(_ ids: [String]) async {
        guard !ids.isEmpty, let user = try? await userID() else { return }
        _ = try? await files.remove(paths: ids.map { "\(user)/\($0).jpg" })
    }

    /// Apaga os arquivos sem registro: um gasto excluído no site leva o registro da foto, mas não
    /// o arquivo. Os da última hora ficam, porque podem ser de um formulário sendo salvo agora.
    public func deleteUnusedFiles(olderThan age: TimeInterval = 3600) async throws {
        let user = try await userID()
        var old: [String] = []
        let size = 1000
        var offset = 0
        while true {
            let page = try await files.list(path: user, options: .init(limit: size, offset: offset))
            old += page.filter { $0.createdAt.map { -$0.timeIntervalSinceNow > age } ?? false }.map(\.name)
            offset += page.count
            if page.count < size { break }
        }
        guard !old.isEmpty else { return }
        // Os registros são lidos depois dos arquivos, então toda foto em uso aparece aqui.
        let photos: [Photo] = try await pages("photos", user, by: [])
        let used = Set(photos.map { "\($0.id).jpg" })
        let unused = old.filter { !used.contains($0) }
        if !unused.isEmpty { _ = try await files.remove(paths: unused.map { "\(user)/\($0)" }) }
    }

    // MARK: Gestão de cartões

    /// Devolve o cartão como ficou no banco.
    @discardableResult
    public func save(_ card: CardChange) async throws -> Card {
        let user = try await userID()
        var values: JSONObject = [
            "name": .string(card.name), "closing_day": card.closingDay.map(AnyJSON.integer) ?? .null,
            "due_day": card.dueDay.map(AnyJSON.integer) ?? .null,
        ]
        if card.id == nil { values["user_id"] = .string(user) }
        var saved: [Card] = []
        try await changeCard {
            let query =
                if let id = card.id {
                    try client.from("cards").update(values).eq("id", value: id).eq("user_id", value: user)
                } else {
                    try client.from("cards").insert(values)
                }
            saved = try await query.select().execute().value
            return !saved.isEmpty
        }
        return saved[0]
    }

    public func setDefaultCard(_ id: String) async throws {
        let user = try await userID()
        func cards() -> PostgrestQueryBuilder { client.from("cards") }
        func setDefault(_ id: String) async throws -> Bool {
            try await changed(
                cards().update(["is_default": true] as JSONObject)
                    .eq("id", value: id).eq("user_id", value: user).eq("is_archived", value: false))
        }
        // O banco aceita um padrão só, então o atual sai antes. Se o novo falhar, ele volta.
        let previous: [ID] = try await cards().update(["is_default": false] as JSONObject)
            .eq("user_id", value: user).eq("is_default", value: true).select("id").execute().value
        do {
            guard try await setDefault(id) else { throw ServiceError.failed }
        } catch {
            if let previous = previous.first { _ = try? await setDefault(previous.id) }
            throw error is URLError
                ? error
                : ServiceError(message: "Não foi possível trocar o cartão padrão. Atualize e tente de novo.")
        }
    }

    public func setCard(_ id: String, archived: Bool) async throws {
        let user = try await userID()
        try await changeCard(refusal: "O cartão padrão não pode ser arquivado. Escolha outro antes.") {
            try await changed(
                client.from("cards").update(["is_archived": .bool(archived)] as JSONObject)
                    .eq("id", value: id).eq("user_id", value: user).eq("is_default", value: false))
        }
    }

    /// O banco recusa excluir um cartão com compras, mensalidades ou pagamentos.
    public func deleteCard(_ id: String) async throws {
        let user = try await userID()
        try await changeCard(refusal: "O cartão padrão não pode ser excluído. Escolha outro antes.") {
            try await changed(
                client.from("cards").delete()
                    .eq("id", value: id).eq("user_id", value: user).eq("is_default", value: false))
        }
    }

    private func changeCard(
        refusal: String = ServiceError.failed.message, _ write: () async throws -> Bool
    ) async throws {
        do {
            guard try await write() else { throw ServiceError(message: refusal) }
        } catch let error as PostgrestError {
            switch error.code {
            case "23505": throw ServiceError(message: "Já existe um cartão com esse nome.")
            case "23503":
                throw ServiceError(
                    message: "Esse cartão tem lançamentos. Arquive o cartão em vez de excluir.")
            default: throw ServiceError.failed
            }
        }
    }

    // MARK: Apoio

    private struct ID: Decodable { let id: String }
    private struct Owner: Decodable {
        let userID: String
        enum CodingKeys: String, CodingKey { case userID = "user_id" }
    }

    private func insert(_ table: String, _ user: String, _ values: JSONObject) async throws -> Bool {
        var values = values
        values["user_id"] = .string(user)
        return try await changed(client.from(table).insert(values))
    }

    private func changed(_ query: PostgrestFilterBuilder) async throws -> Bool {
        let rows: [Owner] = try await query.select("user_id").execute().value
        return !rows.isEmpty
    }
}

extension Salary {
    /// Um valor que não faz sentido conta como salário não informado.
    fileprivate init?(metadata: JSONObject) {
        guard let salary = metadata["salary"]?.objectValue,
            let cents = salary["amount_cents"]?.intValue, (1...Money.maxCents).contains(cents),
            let day = salary["day"]?.intValue, (1...31).contains(day)
        else { return nil }
        self.init(amountCents: cents, day: day)
    }
}

extension AccountChange {
    fileprivate var isPayment: Bool { if case .payment = self { true } else { false } }
}

extension AccountChange.Moment {
    fileprivate var values: JSONObject {
        ["occurred_at": .string(time), "included": .bool(included)]
    }
}

extension AnyJSON {
    /// As funções do banco exigem todos os parâmetros, então o vazio vai como `null`.
    fileprivate static func optional(_ text: String?) -> AnyJSON { text.map(AnyJSON.string) ?? .null }

    fileprivate static func ids(_ ids: [String]) -> AnyJSON { .array(ids.map(AnyJSON.string)) }

    fileprivate static func parts(_ parts: [SplitPart]) -> AnyJSON {
        .array(
            parts.map { part in
                var row: JSONObject = [
                    "person": .string(part.person), "amount_cents": .integer(part.amountCents),
                ]
                if let id = part.id { row["id"] = .string(id) }
                return .object(row)
            })
    }
}
