import XCTest
import Security
@testable import MacFanControlCore

final class HelperSigningPolicyTests: XCTestCase {
    func testQualificationRuntimeHoldRemainsClosed() {
        XCTAssertFalse(HelperQualification.controlAvailable)
    }

    func testMissingAndMalformedTeamIdentifiersAreDenied() {
        let invalid: [String?] = [
            nil, "", "123", "ABCDEFGHIJK", "abcdefghij", "ABCDEF GHI",
            "ABCDEF-GHI", "ABCDEFGHIé", "ABCDEFGHI\""
        ]
        for value in invalid {
            XCTAssertNil(HelperSigningPolicy.requirement(for: .application, teamID: value))
            XCTAssertNil(HelperSigningPolicy.requirement(for: .helper, teamID: value))
        }
    }

    func testRequirementsUseFixedRolesAndPublisher() throws {
        let team = "ABCD123456" // fictional non-credential fixture
        let app = try XCTUnwrap(HelperSigningPolicy.requirement(for: .application, teamID: team))
        let helper = try XCTUnwrap(HelperSigningPolicy.requirement(for: .helper, teamID: team))
        XCTAssertNotEqual(app, helper)
        XCTAssertEqual(HelperSigningRole.application.peer, .helper)
        XCTAssertEqual(HelperSigningRole.helper.peer, .application)
        for requirement in [app, helper] {
            XCTAssertTrue(requirement.contains("anchor apple generic"))
            XCTAssertTrue(requirement.contains("certificate leaf[subject.OU] = \"ABCD123456\""))
            var parsed: SecRequirement?
            XCTAssertEqual(SecRequirementCreateWithString(requirement as CFString, [], &parsed), errSecSuccess)
            XCTAssertNotNil(parsed)
        }
        XCTAssertNotEqual(HelperSigningPolicy.requirement(for: .application, teamID: "ABCD123457"), app)
    }

    func testTestProcessCannotClaimDistributionRoles() {
        // No service registration, XPC connection, or SMC access is needed.
        XCTAssertNil(HelperSigningPolicy.verifiedPeerRequirement(for: .application))
        XCTAssertNil(HelperSigningPolicy.verifiedPeerRequirement(for: .helper))
    }
}
