import Testing
@testable import ModelsUsageKit

@Suite("QuotaCalibration")
struct QuotaCalibrationTests {

    @Test
    func scalesUsageToTheReportedPercentage() {
        #expect(QuotaCalibration.quota(tokensUsed: 2_500_000, percentUsed: 25) == 10_000_000)
        #expect(QuotaCalibration.quota(tokensUsed: 1_000, percentUsed: 100) == 1_000)
        #expect(QuotaCalibration.quota(tokensUsed: 1, percentUsed: 3) == 33)
    }

    @Test
    func rejectsUnusableInput() {
        // No usage in the window: nothing to scale from.
        #expect(QuotaCalibration.quota(tokensUsed: 0, percentUsed: 20) == nil)
        #expect(QuotaCalibration.quota(tokensUsed: 1_000, percentUsed: 0) == nil)
        #expect(QuotaCalibration.quota(tokensUsed: 1_000, percentUsed: 0.5) == nil)
        #expect(QuotaCalibration.quota(tokensUsed: 1_000, percentUsed: 101) == nil)
        #expect(QuotaCalibration.quota(tokensUsed: 1_000, percentUsed: .nan) == nil)
    }
}
