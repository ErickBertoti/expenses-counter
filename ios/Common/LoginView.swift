import FinanceData
import SwiftUI

struct LoginView: View {
    private enum Field { case email, password }

    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var notice: String?
    @FocusState private var focus: Field?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Contador de Despesas")
                        .font(.largeTitle.bold())
                    Text("Entre com a mesma conta do site.")
                        .foregroundStyle(.mutedInk)
                }
                VStack(spacing: 12) {
                    TextField("Email", text: $email)
                        .textContentType(.username)
                        .emailKeyboard()
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .modifier(LoginField())
                    SecureField("Senha", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(signIn)
                        .modifier(LoginField())
                }
                if let error { Text(error).foregroundStyle(.danger) }
                if let notice { Text(notice).foregroundStyle(.positive) }
                VStack(spacing: 16) {
                    Button(action: signIn) {
                        Text(busy ? "Aguarde…" : "Entrar")
                            .font(.headline)
                            .foregroundStyle(.onBrand)
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || email.isEmpty || password.isEmpty)
                    Button("Criar ou redefinir senha", action: requestReset)
                        .linkStyle()
                        .disabled(busy)
                }
            }
            .padding(24)
            .padding(.top, 60)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.page)
    }

    private func signIn() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        run {
            try await model.signIn(
                email: email.trimmingCharacters(in: .whitespaces), password: password)
        }
    }

    private func requestReset() {
        let address = email.trimmingCharacters(in: .whitespaces)
        guard address.contains("@"), let site = model.site else {
            error = "Digite seu email para receber o link."
            focus = .email
            return
        }
        run {
            // Um email não cadastrado não pode ser descoberto por aqui.
            do {
                try await model.service.requestPasswordReset(email: address, site: site)
            } catch let error as URLError { throw error } catch {}
            notice =
                "Se o email estiver cadastrado, você receberá um link. Ele abre no site, "
                + "onde você cria a senha para entrar aqui."
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        error = nil
        notice = nil
        Task {
            do {
                try await action()
            } catch let problem as ServiceError {
                error = problem.message
            } catch {
                self.error = "Sem conexão. Tente novamente."
            }
            busy = false
        }
    }
}

private struct LoginField: ViewModifier {
    #if os(iOS)
    private static let height: CGFloat = 50
    #else
    private static let height: CGFloat = 38
    #endif

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 14)
            .frame(minHeight: Self.height)
            .background(.panel, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.line) }
    }
}
