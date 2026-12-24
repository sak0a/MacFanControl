import Foundation

enum HelperInstallStatus: Equatable {
    case unknown
    case monitoringOnly
    case notInstalled
    case installedButUnreachable
    case running(version: String)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var shortText: String {
        switch self {
        case .unknown:                return "checking…"
        case .monitoringOnly:         return "monitoring only (qualification pending)"
        case .notInstalled:           return "not installed"
        case .installedButUnreachable: return "installed (unreachable)"
        case .running(let v):         return v
        }
    }
}

enum HelperInstallError: LocalizedError {
    case userCancelled
    case qualificationPending

    var errorDescription: String? {
        switch self {
        case .userCancelled:
            return "Administrator authentication was cancelled."
        case .qualificationPending:
            return "Fan-control installation awaits signed service-management qualification. Monitoring remains available."
        }
    }
}

/// Qualification branch: this is intentionally a monitoring-only build.
/// The subsequent ServiceManagement implementation must replace this hold
/// with an explicitly approved and verified daemon lifecycle. No privileged
/// installation or removal is attempted by this build.
final class HelperInstaller: Sendable {
    init(client: HelperClient) {}

    func status() async -> HelperInstallStatus { .monitoringOnly }

    func install() async throws {
        throw HelperInstallError.qualificationPending
    }

    func uninstall() async throws {
        throw HelperInstallError.qualificationPending
    }
}
