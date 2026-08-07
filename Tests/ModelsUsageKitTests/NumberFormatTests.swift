import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("CompactNumberFormatter")
struct NumberFormatTests {

    @Test
    func usStyle() {
        let f = CompactNumberFormatter(.us)
        #expect(f.string(500) == "500")
        #expect(f.string(1000) == "1K")
        #expect(f.string(1500) == "1.5K")
        #expect(f.string(1_234_567) == "1.2M")
        #expect(f.string(2_000_000_000) == "2B")
    }

    @Test
    func norwegianStyle() {
        let f = CompactNumberFormatter(.no)
        #expect(f.string(1500) == "1,5k")
        #expect(f.string(1_200_000) == "1,2 mill.")
        #expect(f.string(2_000_000_000) == "2 mrd.")
    }

    @Test
    func currencyRenderingUS() {
        let us = CompactNumberFormatter(.us)
        #expect(us.currency(0) == "$0")
        // Sub-dollar KIX day costs keep three decimals.
        #expect(us.currency(0.107427) == "$0.107")
        #expect(us.currency(12.3456) == "$12.35")
        #expect(us.currency(-0.5) == "-$0.500")
    }

    @Test
    func currencyRenderingNorwegianConvertsToKroner() {
        let no = CompactNumberFormatter(.no, usdToNok: 10)
        #expect(no.currency(0) == "kr 0")
        // 0.107427 USD × 10 = 1.07 NOK — above one krone, so two decimals.
        #expect(no.currency(0.107427) == "kr 1,07")
        #expect(no.currency(0.05) == "kr 0,500")
        #expect(no.currency(12.3456) == "kr 123,46")
        #expect(no.currency(-0.5) == "-kr 5,00")
    }

    @Test
    func currencyFollowsTheAutoResolvedStyle() {
        let auto = CompactNumberFormatter(
            .auto, locale: Locale(identifier: "nb_NO"), usdToNok: 10)
        #expect(auto.currency(1) == "kr 10,00")
    }

    @Test
    func autoResolvesFromLocale() {
        let no = CompactNumberFormatter(.auto, locale: Locale(identifier: "nb_NO"))
        #expect(no.string(1_200_000) == "1,2 mill.")
        let us = CompactNumberFormatter(.auto, locale: Locale(identifier: "en_US"))
        #expect(us.string(1_200_000) == "1.2M")
    }
}
