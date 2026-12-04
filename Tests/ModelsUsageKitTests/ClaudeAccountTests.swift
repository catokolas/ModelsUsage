import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("ClaudeAccount")
struct ClaudeAccountTests {

    private func json(orgType: String, seatTier: String,
                      org: String? = nil, extraUsage: Bool = false,
                      extraUsageDisabledReason: String? = nil) -> Data {
        var oauth = #"{"organizationType":"\#(orgType)","seatTier":"\#(seatTier)""#
        if let org { oauth += #","organizationName":"\#(org)""# }
        oauth += #","hasExtraUsageEnabled":\#(extraUsage)}"#
        var top = #"{"oauthAccount":\#(oauth)"#
        if let reason = extraUsageDisabledReason {
            top += #","cachedExtraUsageDisabledReason":"\#(reason)""#
        }
        return Data((top + "}").utf8)
    }

    @Test
    func detectsEnterpriseUsageBased() {
        let a = ClaudeAccount.parse(json(
            orgType: "claude_enterprise", seatTier: "enterprise_usage_based",
            org: "University of Bergen", extraUsage: true))
        #expect(a.plan == .enterprise)
        #expect(a.billing == .usageBased)
        #expect(a.usageBased)
        #expect(a.hasSessionLimits == false)
        #expect(a.hasExtraUsage)
        #expect(a.organizationName == "University of Bergen")
        // The card's own label says "Usage-based"; the badge doesn't repeat it.
        #expect(a.badgeText == "Enterprise · University of Bergen")
    }

    @Test
    func detectsEnterpriseEducationSeat() {
        // The shape of UiB's seat-based Enterprise Education licence.
        let a = ClaudeAccount.parse(json(
            orgType: "claude_enterprise", seatTier: "enterprise_higher_ed",
            org: "University of Bergen", extraUsage: false,
            extraUsageDisabledReason: "org_level_disabled"))
        #expect(a.plan == .enterprise)
        #expect(a.billing == .seatBased)
        #expect(a.usageBased == false)
        #expect(a.hasSessionLimits)
        #expect(a.seatDisplayName == "Education")
        #expect(a.hasExtraUsage == false)
        #expect(a.extraUsageDisabledByOrg)
        #expect(a.badgeText == "Enterprise (Education) · University of Bergen")
    }

    @Test
    func namesOtherEnterpriseSeats() {
        let premium = ClaudeAccount.parse(json(
            orgType: "claude_enterprise", seatTier: "enterprise_premium"))
        #expect(premium.billing == .seatBased)
        #expect(premium.badgeText == "Enterprise (Premium)")
        let standard = ClaudeAccount.parse(json(
            orgType: "claude_enterprise", seatTier: "enterprise_standard"))
        #expect(standard.seatDisplayName == "Standard")
    }

    @Test
    func detectsProAndMax() {
        let pro = ClaudeAccount.parse(json(orgType: "claude_pro", seatTier: "pro"))
        #expect(pro.plan == .pro)
        #expect(pro.billing == .seatBased)
        #expect(pro.hasSessionLimits)
        #expect(pro.badgeText == "Pro")

        let max = ClaudeAccount.parse(json(orgType: "claude_max", seatTier: "max_20x"))
        #expect(max.plan == .max)
        #expect(max.hasSessionLimits)
        #expect(max.seatDisplayName == nil)
        #expect(max.badgeText == "Max")
    }

    @Test
    func detectsFree() {
        let free = ClaudeAccount.parse(json(orgType: "claude_free", seatTier: "free"))
        #expect(free.plan == .free)
        #expect(free.usageBased == false)
    }

    @Test
    func extraUsageEnabledIsNotReportedAsDisabled() {
        let a = ClaudeAccount.parse(json(
            orgType: "claude_enterprise", seatTier: "enterprise_higher_ed",
            extraUsage: true, extraUsageDisabledReason: "org_level_disabled"))
        #expect(a.hasExtraUsage)
        #expect(a.extraUsageDisabledByOrg == false)
    }

    @Test
    func missingOrGarbageYieldsUnknown() {
        #expect(ClaudeAccount.parse(Data("not json".utf8)).plan == .unknown)
        #expect(ClaudeAccount.parse(Data("{}".utf8)).plan == .unknown)
        let empty = ClaudeAccount.parse(Data(#"{"oauthAccount":{}}"#.utf8))
        #expect(empty.plan == .unknown)
        // Unknown accounts keep the configured quota gauge.
        #expect(empty.billing == .unknown)
        #expect(empty.hasSessionLimits)
        #expect(ClaudeAccount.unknown.badgeText == nil)
    }

    @Test
    func loadMissingFileIsUnknown() {
        let url = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).json")
        #expect(ClaudeAccount.load(url: url) == .unknown)
    }
}
