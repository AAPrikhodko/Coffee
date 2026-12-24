//
//  AppIcon.swift
//  Coffee — Design System
//
//  Semantic icon tokens backed by SF Symbols. Product UI must not embed
//  raw SF Symbol strings — use `Image(app: .chevronLeft)` so that a future
//  rename or redesign is a one-line change.
//

import SwiftUI

/// Semantic icon catalog. Raw value is the SF Symbol name.
///
/// Naming is domain-led (`tabGeoMap` rather than `globe`) so that when the
/// symbol changes the intent stays stable.
public enum AppIcon: String {

    // MARK: Navigation

    case chevronLeft  = "chevron.left"
    case chevronRight = "chevron.right"
    case chevronUp    = "chevron.up"
    case chevronDown  = "chevron.down"
    case close        = "xmark"
    case checkmark    = "checkmark"
    case back         = "chevron.backward"

    // MARK: Actions

    case add      = "plus"
    case remove   = "minus"
    case edit     = "pencil"
    case delete   = "trash"
    case share    = "square.and.arrow.up"
    /// Saving data as a file (CSV, PDF), as opposed to sharing.
    case export   = "arrow.down.doc"
    case search   = "magnifyingglass"
    case filter   = "line.3.horizontal.decrease.circle"
    case sort     = "arrow.up.arrow.down"
    case copy     = "doc.on.doc"
    case refresh  = "arrow.clockwise"
    case list     = "list.bullet"

    // MARK: Tabs (main navigation)

    case tabHome     = "cup.and.saucer.fill"
    case tabCalendar = "calendar"
    case tabCharts   = "chart.pie.fill"
    case tabGeoMap   = "map.fill"
    case tabSettings = "gearshape.fill"

    // MARK: Account

    case person          = "person"
    case personFilled    = "person.fill"
    case personCircle    = "person.crop.circle"
    case personCircleFill = "person.crop.circle.fill"
    /// C138: the community — "Share in the feed".
    case people          = "person.2.fill"
    case signOut         = "rectangle.portrait.and.arrow.right"
    /// Guest state: records exist but live nowhere but this device.
    /// Reads as "not backed up" without the alarm of a warning triangle.
    case deviceOnly      = "icloud.slash"

    // MARK: Status

    case success = "checkmark.circle.fill"
    case warning = "exclamationmark.triangle.fill"
    case error   = "xmark.octagon.fill"
    case info    = "info.circle.fill"
    case loading = "arrow.triangle.2.circlepath"
    /// `people` crossed out: my cups do not go to the feed.
    case peopleOff = "person.2.slash"
    /// A newer version of the app can be installed.
    case update  = "arrow.down.app"

    // MARK: Content / data

    case coffee     = "cup.and.saucer"
    case map        = "map"
    case pin        = "mappin.circle.fill"
    /// Bare teardrop marker whose tip is the anchor point. Used for
    /// the fixed centre pin on pick-a-place maps, where the glyph
    /// must point at an exact coordinate — `pin`'s filled circle
    /// has no tip and reads as offset from what it marks.
    case pinDrop    = "mappin"
    case camera     = "camera.fill"
    case photo      = "photo"
    case clock      = "clock"
    case globe      = "globe"
    case currency   = "dollarsign.circle"
    case flag       = "flag.fill"
    case shield     = "checkmark.shield.fill"

    // MARK: Auth

    case apple     = "applelogo"
    case email     = "envelope"
    case password  = "lock"
    case reveal    = "eye"
    case conceal   = "eye.slash"
    case anonymous = "person.fill.questionmark"

    // MARK: Premium / gamification

    case crown       = "crown.fill"
    case star        = "star.fill"
    case starOutline = "star"
    case trophy      = "trophy.fill"
    case flame   = "flame.fill"
    case sparkle = "sparkles"

    // MARK: Notifications / permissions

    case bell        = "bell.fill"
    case bellSlash   = "bell.slash.fill"
    case locationOn  = "location.fill"
    case locationOff = "location.slash.fill"
    case chartBar    = "chart.bar.fill"
}

public extension Image {
    /// Construct an `Image` from a semantic icon token.
    ///
    /// ```swift
    /// Image(app: .chevronLeft)
    ///     .foregroundStyle(Color.app.textSecondary)
    /// ```
    init(app icon: AppIcon) {
        self = Image(systemName: icon.rawValue)
    }
}

public extension Label where Title == Text, Icon == Image {
    /// Construct a `Label` with a localised key and a semantic icon token.
    init(_ titleKey: LocalizedStringKey, app icon: AppIcon) {
        self.init(title: { Text(titleKey) },
                  icon:  { Image(app: icon) })
    }
}
