import Foundation

/// Scriptable `LocationPermissionService` mock for previews / tests.
///
/// The two-step dance (`currentStatus` then `requestWhenInUse`) is
/// preserved — the mock reports whatever `currentStatus` was seeded with,
/// and a request transitions the state to `grantedOnRequest` or
/// `deniedOnRequest` depending on the scenario.
public actor LocationPermissionServiceMock: LocationPermissionService {

    public enum Scenario: Sendable, Equatable {
        /// The system dialog will return `.granted`.
        case grantsOnRequest
        /// The system dialog will return `.denied`.
        case deniesOnRequest
        /// Already decided before the user reaches the wizard.
        case preResolved(PermissionStatus)
    }

    private var status: PermissionStatus
    private var scenario: Scenario

    public init(initial: PermissionStatus = .notDetermined, scenario: Scenario = .grantsOnRequest) {
        self.status = initial
        self.scenario = scenario
    }

    public func currentStatus() async -> PermissionStatus { status }

    public func requestWhenInUse() async -> PermissionStatus {
        switch scenario {
        case .grantsOnRequest:
            if status == .notDetermined { status = .granted }
        case .deniesOnRequest:
            if status == .notDetermined { status = .denied }
        case .preResolved(let resolved):
            status = resolved
        }
        return status
    }

    public func setScenario(_ newValue: Scenario) { scenario = newValue }
    public func setStatus(_ newValue: PermissionStatus) { status = newValue }
}

/// Scriptable `NotificationPermissionService` mock. Mirrors the semantics
/// of the location mock so both steps behave symmetrically.
public actor NotificationPermissionServiceMock: NotificationPermissionService {

    public enum Scenario: Sendable, Equatable {
        case grantsOnRequest
        case deniesOnRequest
        case preResolved(PermissionStatus)
    }

    private var status: PermissionStatus
    private var scenario: Scenario

    public init(initial: PermissionStatus = .notDetermined, scenario: Scenario = .grantsOnRequest) {
        self.status = initial
        self.scenario = scenario
    }

    public func currentStatus() async -> PermissionStatus { status }

    public func requestAlertsBadgeSound() async -> PermissionStatus {
        switch scenario {
        case .grantsOnRequest:
            if status == .notDetermined { status = .granted }
        case .deniesOnRequest:
            if status == .notDetermined { status = .denied }
        case .preResolved(let resolved):
            status = resolved
        }
        return status
    }

    public func setScenario(_ newValue: Scenario) { scenario = newValue }
    public func setStatus(_ newValue: PermissionStatus) { status = newValue }
}
