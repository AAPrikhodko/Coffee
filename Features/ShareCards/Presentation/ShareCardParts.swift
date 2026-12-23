import SwiftUI

/// Size and pieces shared by the cards. A card is laid out at
/// 360 × 640 points and exported three times larger: 1080 × 1920, the
/// size of a story.
enum ShareCardStyle {
    static let size = CGSize(width: 360, height: 640)
    static let exportScale: CGFloat = 3
    /// On the share screen the card leaves room for the switches.
    static let previewScale: CGFloat = 0.62
    static let margin: CGFloat = 27

    static func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Colours of a card. Chosen by the person, not by the phone: the
/// picture is for other people.
enum ShareCardTheme: String, CaseIterable, Sendable {
    case dark, light

    private func pick(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(hex: self == .dark ? dark : light)
    }

    var background: Color { pick(0x201914, 0xF6EFE3) }
    var text: Color { pick(0xF5EDE0, 0x2B1F17) }
    var muted: Color { pick(0xC4B5A3, 0x7A6857) }
    /// Darker on cream, where the usual gold is hard to read.
    var gold: Color { pick(0xD4B669, 0xA87420) }
    var onGold: Color { pick(0x2B1F17, 0xFFF8EC) }
    var faint: Color { pick(0x5A493C, 0xD6C7B0) }
    var land: Color { pick(0x4A3A2E, 0xDCCDB5) }
    /// Tiles of facts and thin lines between rows.
    var tile: Color { pick(0x3A2E25, 0xE8DCC8) }
    var sea: Color { pick(0x2A201A, 0xEFE5D5) }
    /// Names and rings of the dots on the map.
    var mapInk: Color { pick(0xFFF6E4, 0x2B1F17) }
}

/// Name and address of the app at the bottom of every card, and on the
/// right the person's own signature when they want one.
struct ShareCardFooter: View {

    struct Signature {
        var name: String
        var photo: Image?
    }

    let theme: ShareCardTheme
    var signature: Signature?

    var body: some View {
        HStack(spacing: 9) {
            Image("ShareLogo")
                .resizable()
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "GeoLoCoffee")
                    .font(ShareCardStyle.font(14, .bold))
                    .foregroundStyle(theme.text)
                Text(verbatim: "geolocoffee.com")
                    .font(ShareCardStyle.font(10, .regular))
                    .foregroundStyle(theme.muted)
            }
            Spacer(minLength: 12)
            if let signature {
                HStack(spacing: 8) {
                    Text(verbatim: signature.name)
                        .font(ShareCardStyle.font(14, .bold))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let photo = signature.photo {
                        photo.resizable()
                            .scaledToFill()
                            .frame(width: 30, height: 30)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(theme.gold, lineWidth: 1.5))
                    }
                }
            }
        }
    }
}

/// Two lines at the top of a card, the second in gold.
struct ShareCardTitle: View {
    let first: LocalizedStringKey
    let second: LocalizedStringKey
    let theme: ShareCardTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(first).foregroundStyle(theme.text)
            Text(second).foregroundStyle(theme.gold)
        }
        .font(ShareCardStyle.font(31, .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// A big number with its word under it. Numbers follow one another with
/// a small gap. Words may stand closer than digits, so short numbers
/// with long words are not torn apart and long numbers do not run
/// together.
struct ShareCardNumber: View {
    let value: Int
    /// "12 countries". The string catalog only lets a word follow the
    /// number's grammar when the number is part of the text, so the two
    /// are taken apart here.
    let phrase: String
    let theme: ShareCardTheme
    var isLast = false

    var body: some View {
        let label = phrase.filter { !$0.isNumber && $0 != "," && $0 != "." }
            .trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: -2) {
            Text(value, format: .number)
                .font(ShareCardStyle.font(37, .bold))
                .foregroundStyle(theme.text)
                .padding(.trailing, isLast ? 0 : 24)
            Text(verbatim: label)
                .font(ShareCardStyle.font(12.5, .medium))
                .foregroundStyle(theme.muted)
                .padding(.trailing, isLast ? 0 : 14)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

extension View {
    /// The fixed frame of a card. Text size and appearance settings of
    /// the phone do not reach a picture made for other people.
    func shareCardFrame(_ theme: ShareCardTheme) -> some View {
        frame(width: ShareCardStyle.size.width, height: ShareCardStyle.size.height)
            .background(theme.background)
            .clipped()
            .environment(\.colorScheme, theme == .dark ? .dark : .light)
            .dynamicTypeSize(.large)
    }
}
