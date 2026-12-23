import SwiftUI

extension ShareCupCard.Highlight {
    /// The badge, and the name of its switch.
    var title: LocalizedStringKey {
        switch self {
        case .newCountry(let name): "share.cup.newCountry \(name)"
        case .newCity(let name): "share.cup.newCity \(name)"
        case .newDrink(let name): "share.cup.newDrink \(name)"
        }
    }
}

/// The picture of one cup: photo or drawing, drink, city, and whatever
/// else the person switched on. The photo keeps a frame instead of
/// filling the card: diary photos are at most 1080 pixels long and would
/// blur at full height.
struct ShareCupCardView: View {

    let card: ShareCupCard
    /// `nil` draws the cup.
    var photo: Image?
    /// The photo is on its way: an even tone instead of the drawing,
    /// which would flash by.
    var isPhotoPending = false
    var signature: ShareCardFooter.Signature?
    var theme: ShareCardTheme = .dark

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
                .padding(.bottom, 20)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: card.drinkName)
                    .font(ShareCardStyle.font(33, .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                if let price = card.priceText {
                    Text(verbatim: price)
                        .font(ShareCardStyle.font(21, .bold))
                        .foregroundStyle(theme.gold)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            details
                .padding(.top, 3)
            if let rating = card.rating {
                stars(rating)
                    .padding(.top, 11)
            }
            if let note = card.note {
                Text(verbatim: "“\(note)”")
                    .font(ShareCardStyle.font(14, .medium))
                    .italic()
                    .foregroundStyle(theme.text)
                    .lineLimit(4)
                    .padding(.top, 11)
            }
            if let number = card.cupNumber {
                Text("share.cup.number \(number)")
                    .font(ShareCardStyle.font(13, .medium))
                    .foregroundStyle(theme.muted)
                    .padding(.top, 11)
            }
            ShareCardFooter(theme: theme, signature: signature)
                .padding(.top, 24)
        }
        .padding(.horizontal, ShareCardStyle.margin)
        .padding(.top, 44)
        .padding(.bottom, 36)
        .shareCardFrame(theme)
    }

    /// Takes the height the text leaves free.
    private var hero: some View {
        Color.clear
            .overlay {
                if let photo {
                    photo.resizable().scaledToFill()
                } else if isPhotoPending {
                    theme.land
                } else {
                    DrinkArtworkView(artwork: card.artwork)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                if let highlight = card.highlight {
                    Text(highlight.title)
                        .font(ShareCardStyle.font(12.5, .bold))
                        .foregroundStyle(theme.onGold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(theme.gold, in: Capsule())
                        .padding(12)
                }
            }
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let name = card.placeName {
                Text(verbatim: name)
                    .font(ShareCardStyle.font(15))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
            }
            if let city = card.cityLine {
                Text(verbatim: city)
                    .font(ShareCardStyle.font(15, .medium))
                    .foregroundStyle(theme.muted)
                    .lineLimit(2)
            }
            if let date = card.dateText {
                Text(verbatim: date)
                    .font(ShareCardStyle.font(13, .medium))
                    .foregroundStyle(theme.muted)
            }
        }
    }

    private func stars(_ rating: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: "star.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(index <= rating ? theme.gold : theme.faint)
            }
        }
    }
}
