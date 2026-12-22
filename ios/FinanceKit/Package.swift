// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FinanceKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "FinanceCore", targets: ["FinanceCore"]),
        .library(name: "FinanceData", targets: ["FinanceData"]),
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift", exact: "2.55.9")
    ],
    targets: [
        // Cálculos e regras, sem rede. Os widgets usam só este.
        .target(name: "FinanceCore"),
        .target(
            name: "FinanceData",
            dependencies: ["FinanceCore", .product(name: "Supabase", package: "supabase-swift")]
        ),
        .testTarget(
            name: "FinanceCoreTests",
            dependencies: ["FinanceCore"],
            resources: [.copy("Fixtures")]
        ),
        // Grava no Supabase local. Só roda com LOCAL_SUPABASE_KEY definida.
        .testTarget(name: "FinanceDataTests", dependencies: ["FinanceCore", "FinanceData"]),
    ]
)
