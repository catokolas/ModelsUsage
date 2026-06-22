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
    func autoResolvesFromLocale() {
        let no = CompactNumberFormatter(.auto, locale: Locale(identifier: "nb_NO"))
        #expect(no.string(1_200_000) == "1,2 mill.")
        let us = CompactNumberFormatter(.auto, locale: Locale(identifier: "en_US"))
        #expect(us.string(1_200_000) == "1.2M")
    }
}
