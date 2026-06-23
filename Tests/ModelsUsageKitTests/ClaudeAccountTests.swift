import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("ClaudeAccount")
struct ClaudeAccountTests {

    private func json(orgType: String, seatTier: String,
                      org: String? = nil, extraUsage: Bool = false) -> Data {
        var oauth = #"{"organizationType":"\#(orgType)","seatTier":"\#(seatTier)""#
        if let org { oauth += #","organizationName":"\#(org)""# }
        oauth += #","hasExtraUsageEnabled":\#(extraUsage)}"#
        return Data(#"{"oauthAccount":\#(oauth)}"#.utf8)
    }

    @Test
    func detectsEnterpriseUsageBased() {
        let a = ClaudeAccount.parse(json(
            orgType: "claude_enterprise", seatTier: "enterprise_usage_based",
            org: "University of Bergen", extraUsage: true))
        #expect(a.plan == .enterprise)
        #expect(a.usageBased)
        #expect(a.hasExtraUsage)
        #expect(a.organizationName == "University of Bergen")
        #expect(a.plan.usesFixedSessionQuota == false)
        #expect(a.badgeText == "Enterprise · University of Bergen")
    }

    @Test
    func detectsProAndMax() {
        let pro = ClaudeAccount.parse(json(orgType: "claude_pro", seatTier: "pro"))
        #expect(pro.plan == .pro)
        #expect(pro.usageBased == false)
        #expect(pro.plan.usesFixedSessionQuota)
        #expect(pro.badgeText == "Pro")

        let max = ClaudeAccount.parse(json(orgType: "claude_max", seatTier: "max_20x"))
        #expect(max.plan == .max)
        #expect(max.plan.usesFixedSessionQuota)
    }

    @Test
    func detectsFree() {
        let free = ClaudeAccount.parse(json(orgType: "claude_free", seatTier: "free"))
        #expect(free.plan == .free)
        #expect(free.usageBased == false)
    }

    @Test
    func missingOrGarbageYieldsUnknown() {
        #expect(ClaudeAccount.parse(Data("not json".utf8)).plan == .unknown)
        #expect(ClaudeAccount.parse(Data("{}".utf8)).plan == .unknown)
        #expect(ClaudeAccount.parse(Data(#"{"oauthAccount":{}}"#.utf8)).plan == .unknown)
        #expect(ClaudeAccount.unknown.badgeText == nil)
    }

    @Test
    func loadMissingFileIsUnknown() {
        let url = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).json")
        #expect(ClaudeAccount.load(url: url) == .unknown)
    }
}
