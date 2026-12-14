import Foundation

/// A complaint about a post or a profile, `/reports/{id}` (C137).
public enum CommunityReportReason: String, CaseIterable, Sendable {
    // Raw values are part of the contract with `firestore.rules`.
    case spam
    case offensive
    case sexual
    case violence
    case notCoffee
    case other
}

public enum CommunityReportTarget: Equatable, Sendable {
    case post(id: String, authorID: String)
    case profile(userID: String)

    public var typeName: String {
        switch self {
        case .post: "post"
        case .profile: "profile"
        }
    }

    public var targetID: String {
        switch self {
        case .post(let id, _): id
        case .profile(let userID): userID
        }
    }

    public var authorID: String {
        switch self {
        case .post(_, let authorID): authorID
        case .profile(let userID): userID
        }
    }

    /// One report per person per target: the rules require exactly
    /// this id, so a repeated tap cannot count twice.
    public func reportDocumentID(reporterID: String) -> String {
        "\(typeName)_\(targetID)_\(reporterID)"
    }
}
