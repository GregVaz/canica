import Testing
@testable import CanicaCore

@Suite struct MouseModelTests {
    @Test func mxErgoHasTheIdentifiersReadFromTheRealMouse() {
        let model = MouseModel.mxErgo
        #expect(model.id == "mx-ergo")
        #expect(model.name == "MX Ergo")
        #expect(model.vendorID == 0x046D)
        #expect(model.productIDs == [0xB01D])
    }

    @Test func mxErgoExposesEveryControl() {
        #expect(MouseModel.mxErgo.controls == Control.allCases)
    }

    @Test func matchingFindsTheMxErgoByVendorAndProduct() {
        #expect(MouseModel.matching(vendorID: 0x046D, productID: 0xB01D) == .mxErgo)
    }

    @Test func matchingRejectsAnotherProductOfTheSameVendor() {
        #expect(MouseModel.matching(vendorID: 0x046D, productID: 0x1234) == nil)
    }

    @Test func matchingRejectsAnotherVendorWithTheSameProduct() {
        #expect(MouseModel.matching(vendorID: 0x05AC, productID: 0xB01D) == nil)
    }

    @Test func allListsTheSupportedMice() {
        #expect(MouseModel.all == [.mxErgo])
    }
}
