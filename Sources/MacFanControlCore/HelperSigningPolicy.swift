import Foundation
import Security

/// Independent runtime hold for the qualification draft. Keep this false
/// until the OS-managed lifecycle and restoration checks are qualified.
public enum HelperQualification {
    public static let controlAvailable = false
}

/// Code-signing roles for the distribution app and its helper.
/// The service name and signing identifier are deliberately separate.
public enum HelperSigningRole: String, Sendable {
    case application = "com.laurinfrank.MacFanControl"
    case helper = "com.laurinfrank.MacFanControl.helper.signed-v1"

    var peer: Self {
        switch self {
        case .application: return .helper
        case .helper: return .application
        }
    }
}

/// Defines the mutually authenticated XPC identity boundary. This does not
/// grant permission to register a daemon or take fan control.
public enum HelperSigningPolicy {
    /// Only a fixed signing role and a well-formed Apple Team ID can enter
    /// the Developer ID requirement. Do not accept arbitrary requirements
    /// supplied by a peer or local settings.
    static func requirement(for role: HelperSigningRole, teamID: String?) -> String? {
        guard let teamID,
              teamID.utf8.count == 10,
              teamID.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) })
        else { return nil }

        // Developer ID Application identity (Apple TN3127).
        return "anchor apple generic and identifier \"\(role.rawValue)\" and " +
            "certificate 1[field.1.2.840.113635.100.6.2.6] exists and " +
            "certificate leaf[field.1.2.840.113635.100.6.1.13] exists and " +
            "certificate leaf[subject.OU] = \"\(teamID)\""
    }

    /// The process must first establish its own distribution identity using
    /// Security.framework. Its verified team and the fixed opposite role
    /// identify the expected peer. Missing or invalid evidence denies all.
    /// The release pipeline separately checks both binaries against the
    /// maintainer-configured Apple Team ID.
    public static func verifiedPeerRequirement(for role: HelperSigningRole) -> String? {
        var running: SecCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess,
              let running,
              SecCodeCheckValidity(running, [], nil) == errSecSuccess
        else { return nil }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(running, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return nil }

        var signingInfo: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &signingInfo) == errSecSuccess,
              let signingInfo = signingInfo as? [String: Any],
              let own = requirement(for: role, teamID: signingInfo[kSecCodeInfoTeamIdentifier as String] as? String),
              let peer = requirement(for: role.peer, teamID: signingInfo[kSecCodeInfoTeamIdentifier as String] as? String)
        else { return nil }

        var ownRequirement: SecRequirement?
        var peerRequirement: SecRequirement?
        guard SecRequirementCreateWithString(own as CFString, [], &ownRequirement) == errSecSuccess,
              let ownRequirement,
              SecCodeCheckValidity(running, [], ownRequirement) == errSecSuccess,
              SecRequirementCreateWithString(peer as CFString, [], &peerRequirement) == errSecSuccess,
              peerRequirement != nil
        else { return nil }

        return peer
    }
}
