public struct MouseModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let vendorID: Int
    public let productIDs: [Int]
    public let controls: [Control]

    public static let mxErgo = MouseModel(
        id: "mx-ergo",
        name: "MX Ergo",
        vendorID: 0x046D,
        productIDs: [0xB01D],
        controls: Control.allCases
    )

    public static let all: [MouseModel] = [.mxErgo]

    public static func matching(vendorID: Int, productID: Int) -> MouseModel? {
        all.first { $0.vendorID == vendorID && $0.productIDs.contains(productID) }
    }
}
