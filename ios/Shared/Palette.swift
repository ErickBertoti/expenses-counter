import SwiftUI

/// As cores do site, convertidas de `src/app/globals.css`.
extension ShapeStyle where Self == Color {
    static var page: Color { Color("Background") }
    static var ink: Color { Color("Foreground") }
    static var panel: Color { Color("Panel") }
    static var brand: Color { Color("Brand") }
    static var onBrand: Color { Color("OnBrand") }
    static var muted: Color { Color("Muted") }
    static var mutedInk: Color { Color("MutedText") }
    static var danger: Color { Color("Danger") }
    static var line: Color { Color("Line") }
    static var positive: Color { Color("Success") }
    static var chart: Color { Color("Bar") }
    static var noticeFill: Color { Color("NoticeFill") }
    static var noticeLine: Color { Color("NoticeLine") }
}
