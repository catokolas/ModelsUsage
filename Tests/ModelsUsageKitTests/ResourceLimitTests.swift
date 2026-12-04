import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("ResourceLimit")
struct ResourceLimitTests {

    private func limit(
        owner: String? = nil,
        period: String = "1 month",
        cost: (Double, Double)? = nil,
        requests: (Int, Int)? = nil,
        exceeded: Bool = false
    ) -> ResourceLimit {
        ResourceLimit(
            ownerUsername: owner,
            period: period,
            windowStart: Date(timeIntervalSince1970: 0),
            windowEnd: Date(timeIntervalSince1970: 86_400),
            costUsedUSD: cost?.0, costLimitUSD: cost?.1,
            requestsUsed: requests?.0, requestsLimit: requests?.1,
            exceeded: exceeded)
    }

    @Test
    func fractionUsesTheTighterDimension() {
        let l = limit(cost: (25, 100), requests: (60, 100))
        #expect(l.costFraction == 0.25)
        #expect(l.requestsFraction == 0.6)
        #expect(l.fractionUsed == 0.6)
    }

    @Test
    func missingDimensionIsIgnored() {
        let l = limit(requests: (3, 10))
        #expect(l.costFraction == nil)
        #expect(abs(l.fractionUsed - 0.3) < 1e-9)
    }

    @Test
    func fractionIsClampedAndExceededReadsFull() {
        #expect(limit(cost: (150, 100)).fractionUsed == 1)
        // A zero limit can't produce a ratio; the server's flag decides.
        #expect(limit(requests: (0, 0), exceeded: true).fractionUsed == 1)
        #expect(limit(requests: (0, 0)).fractionUsed == 0)
    }

    @Test
    func tightestPicksTheFullestLimit() {
        let day = limit(period: "1 day", requests: (9, 10))
        let month = limit(period: "1 month", cost: (10, 100))
        #expect(ResourceLimit.tightest([month, day])?.period == "1 day")
        #expect(ResourceLimit.tightest([]) == nil)
    }

    @Test
    func ownershipAndIdentity() {
        let own = limit()
        let other = limit(owner: "ola.normann@uib.no")
        #expect(own.isOwn)
        #expect(!other.isOwn)
        #expect(own.id != other.id)
    }
}
