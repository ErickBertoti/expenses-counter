import SwiftUI

// O que muda entre o iPhone e o Mac nos formulários comuns.

extension View {
    /// O teclado de valores do iPhone. O Mac já tem teclado.
    func amountKeyboard(allowsNegative: Bool = false) -> some View {
        #if os(iOS)
        keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
        #else
        self
        #endif
    }

    func countKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }

    func emailKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.emailAddress).textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    func capitalizesNames() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Um botão que parece um link. No iPhone já é assim.
    func linkStyle() -> some View {
        #if os(iOS)
        self
        #else
        buttonStyle(.link)
        #endif
    }

    /// Uma ação dentro de um formulário, só com o texto na cor dela. No iPhone já é assim.
    func formActionStyle() -> some View {
        #if os(iOS)
        self
        #else
        buttonStyle(.borderless)
        #endif
    }

    /// Um menu que é só um ícone. No iPhone já é assim.
    func iconMenuStyle() -> some View {
        #if os(iOS)
        self
        #else
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        #endif
    }

    /// O título de um formulário. No Mac ele fica no alto da folha, sem barra.
    func formTitle(_ title: String) -> some View {
        #if os(iOS)
        navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        #else
        safeAreaInset(edge: .top, spacing: 0) {
            Text(title)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
        }
        #endif
    }

    /// "Cancelar" é um ícone no iPhone e uma palavra no Mac.
    func sheetButtonStyle() -> some View {
        #if os(iOS)
        self
        #else
        labelStyle(.titleOnly)
        #endif
    }

    /// A folha de um formulário. No Mac, ela tem a altura dos campos.
    func formSheet() -> some View {
        #if os(iOS)
        self
        #else
        formStyle(.grouped).frame(width: 460).frame(minHeight: 200, maxHeight: 640).fixedSize()
        #endif
    }

    /// No Mac, a linha sob o ponteiro fica marcada, como nas listas do sistema.
    func highlightsUnderPointer() -> some View {
        #if os(iOS)
        self
        #else
        modifier(PointerHighlight())
        #endif
    }
}

#if os(macOS)
private struct PointerHighlight: ViewModifier {
    @State private var isOver = false

    func body(content: Content) -> some View {
        content
            .background {
                if isOver {
                    RoundedRectangle(cornerRadius: 8).fill(.muted.opacity(0.7)).padding(.horizontal, -8)
                }
            }
            .onHover { isOver = $0 }
    }
}
#endif

enum Pasteboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

extension ImageRenderer {
    var png: Data? {
        #if os(iOS)
        uiImage?.pngData()
        #else
        cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
        #endif
    }
}

extension Text {
    /// O exemplo dentro de um campo. No iPhone ele também diz o nome do campo; no Mac o nome já
    /// aparece ao lado.
    static func example(_ field: String, _ text: String) -> Text {
        #if os(iOS)
        Text("\(field). Ex.: \(text)")
        #else
        Text("Ex.: \(text)")
        #endif
    }
}

// O Mac usa letras menores que o iPhone para os mesmos estilos, e as de apoio ficariam miúdas.
extension Font {
    static var small: Font {
        #if os(iOS)
        .caption
        #else
        .system(size: 11.5)
        #endif
    }
    static var note: Font {
        #if os(iOS)
        .footnote
        #else
        .callout
        #endif
    }
    static var minor: Font {
        #if os(iOS)
        .subheadline
        #else
        .callout
        #endif
    }

    /// A imagem exportada sai igual nos dois, com as letras do iPhone.
    static func document(_ style: Font.TextStyle) -> Font {
        #if os(iOS)
        .system(style)
        #else
        switch style {
        case .largeTitle: .system(size: 34)
        case .title3: .system(size: 20)
        case .headline: .system(size: 17, weight: .semibold)
        case .subheadline: .system(size: 15)
        case .footnote: .system(size: 13)
        default: .system(size: 12)
        }
        #endif
    }
}
