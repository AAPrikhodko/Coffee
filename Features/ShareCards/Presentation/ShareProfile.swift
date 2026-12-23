import SwiftUI

/// "How others see you" as a picture: the same facts as the public
/// profile, in the first person.
struct ShareProfileCardView: View {

    let profile: PublicProfilePresentation
    var hidden: Set<PublicProfilePresentation.Line.Kind> = []
    var photo: Image?
    var theme: ShareCardTheme = .dark

    /// "Saved by others: 0" is nothing to show.
    static func lines(of profile: PublicProfilePresentation) -> [PublicProfilePresentation.Line] {
        profile.lines.filter { $0.kind != .saved || profile.cheers > 0 }
    }

    static func title(for kind: PublicProfilePresentation.Line.Kind) -> LocalizedStringKey {
        switch kind {
        case .topDrink: "home.insights.favouriteDrink.title"
        case .topCity: "home.insights.favouriteCity.title"
        case .rating: "profile.public.rating"
        case .time: "share.profile.time"
        case .saved: "profile.public.saved"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                portrait
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: profile.displayName)
                        .font(ShareCardStyle.font(25, .bold))
                        .foregroundStyle(theme.text)
                    if let country = profile.countryLine {
                        Text(verbatim: country)
                            .font(ShareCardStyle.font(14, .medium))
                            .foregroundStyle(theme.muted)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            HStack(alignment: .top, spacing: 0) {
                ShareCardNumber(value: profile.cups, phrase: String(localized: "share.map.cups \(profile.cups)"), theme: theme)
                ShareCardNumber(value: profile.countries, phrase: String(localized: "share.map.countries \(profile.countries)"), theme: theme)
                ShareCardNumber(value: profile.cities, phrase: String(localized: "share.map.cities \(profile.cities)"), theme: theme, isLast: true)
            }
            .padding(.top, 28)
            VStack(spacing: 0) {
                ForEach(Self.lines(of: profile).filter { !hidden.contains($0.kind) }, content: line)
            }
            .padding(.top, 24)
            Spacer(minLength: 0)
            ShareCardFooter(theme: theme)
        }
        .padding(.horizontal, ShareCardStyle.margin)
        .padding(.top, 52)
        .padding(.bottom, 36)
        .shareCardFrame(theme)
    }

    private var portrait: some View {
        Group {
            if let photo {
                photo.resizable().scaledToFill()
            } else {
                theme.tile.overlay {
                    Text(verbatim: profile.initials)
                        .font(ShareCardStyle.font(26, .bold))
                        .foregroundStyle(theme.gold)
                }
            }
        }
        .frame(width: 74, height: 74)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(theme.gold, lineWidth: 2.5))
    }

    private func line(_ line: PublicProfilePresentation.Line) -> some View {
        HStack(spacing: 12) {
            Text(Self.title(for: line.kind))
                .font(ShareCardStyle.font(14, .medium))
                .foregroundStyle(theme.muted)
            Spacer(minLength: 0)
            Text(verbatim: line.value)
                .font(ShareCardStyle.font(15.5, .bold))
                .foregroundStyle(theme.text)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: 52)
        .overlay(alignment: .top) { theme.tile.frame(height: 1) }
    }
}

struct ShareProfileSheet: View {

    let profile: PublicProfilePresentation

    @State private var hidden: Set<PublicProfilePresentation.Line.Kind> = []
    @State private var theme = ShareCardTheme.dark
    @State private var photo: UIImage?

    init(profile: PublicProfilePresentation) {
        self.profile = profile
        // The profile page has just shown it.
        _photo = State(initialValue: profile.avatarURL.flatMap(AvatarImageCache.shared.cachedImage))
    }

    var body: some View {
        ShareCardSheet(kind: .profile) {
            ShareProfileCardView(profile: profile, hidden: hidden, photo: photo.map(Image.init(uiImage:)), theme: theme)
        } overlay: {
            EmptyView()
        } controls: {
            VStack(spacing: AppSpacing.md) {
                ShareCardThemePicker(theme: $theme)
                let lines = ShareProfileCardView.lines(of: profile)
                if !lines.isEmpty {
                    ShareCardSwitches(rows: lines.map { line in
                        .init(id: line.kind.rawValue, title: ShareProfileCardView.title(for: line.kind), isOn: Binding(
                            get: { !hidden.contains(line.kind) },
                            set: { if $0 { hidden.remove(line.kind) } else { hidden.insert(line.kind) } }
                        ))
                    })
                }
            }
        }
        .task {
            guard photo == nil, let url = profile.avatarURL else { return }
            photo = try? await AvatarImageCache.shared.image(for: url)
        }
        .analyticsScreen(.shareProfile)
    }
}
