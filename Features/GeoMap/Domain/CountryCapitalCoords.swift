import Foundation

/// Curated map ISO-3166-1 alpha-2 → capital city, used by the
/// "Add coffee in {Country}" CTA (C100a.1) to anchor the embedded
/// place-picker map at a sensible point on land.
///
/// Why this exists
/// ---------------
///
/// `CountryCentroid.boundingBoxCenter(of:)` (the previous default)
/// works for compact, blob-shaped countries but fails on:
///
/// - **Elongated shapes** — Sweden, Norway, Chile, Italy: bbox-
///   centre lands in the Baltic / North Sea / Pacific Ocean,
///   producing the screenshot-2 bug ("empty water, no address").
/// - **Antimeridian-spanning shapes** — Russia, USA + Aleutians,
///   Fiji, NZ Chathams: bbox-centre lands in the Atlantic
///   (`CountryCentroid` doc lists this explicitly as known limit).
/// - **Doughnut shapes** — South Africa wraps Lesotho, Italy
///   wraps San Marino + Vatican: bbox-centre is fine but visually
///   it sits on a neighbouring country's land.
///
/// Capital coordinates dodge all three by being **fixed,
/// human-meaningful land points** every user recognises ("Sweden →
/// Stockholm", not "Sweden → ⛴ Bothnian Bay").
///
/// What's "the capital" here
/// -------------------------
///
/// Where de jure and de facto capitals diverge we ship the **practical**
/// one — the city users would name if asked "the capital of …":
///
/// - Bolivia → La Paz (de jure: Sucre)
/// - Netherlands → Amsterdam (de jure capital, gov sits in The Hague,
///   but Amsterdam is what readers expect)
/// - South Africa → Pretoria (executive seat; de jure capitals are
///   plural — Cape Town legislative, Bloemfontein judicial)
/// - Israel → Jerusalem (locale `localizedString(forRegionCode:)`
///   stays neutral; we follow CLDR + most map apps)
/// - Palestine → Ramallah (de facto)
/// - Western Sahara → not in table (disputed; auto-fallback)
///
/// Coordinates are accurate to ~5 decimals (≈ 1m), drawn from
/// CLDR / GeoNames / Wikipedia. The user pans afterwards anyway,
/// sub-block accuracy is plenty.
///
/// Coverage and fallback
/// ---------------------
///
/// The table includes every UN member + a few common dependencies
/// (HK, MO, PR, GU, …) — about 200 entries. For an ISO not in the
/// table, the caller should fall back to
/// `CountryCentroid.boundingBoxCenter(of:)` so the
/// "tap a country → open AddRecord" flow keeps working for any
/// future Natural Earth additions.
public enum CountryCapitalCoords {

    /// One row of the table.
    public struct Capital: Equatable, Sendable {
        public let name: String
        public let coordinates: Location.Coordinates

        public init(name: String, coordinates: Location.Coordinates) {
            self.name = name
            self.coordinates = coordinates
        }
    }

    /// Returns the curated capital for `iso` (alpha-2, case-
    /// insensitive). `nil` ⇒ fall back to bbox-centroid at the
    /// call site.
    public static func capital(for iso: String) -> Capital? {
        let upper = iso.uppercased()
        return Self.table[upper]
    }

    // MARK: - Curated table

    /// Compact constructor used by every row below — keeps each
    /// entry to one readable line under 110 chars.
    private static func cap(_ name: String, _ lat: Double, _ lon: Double) -> Capital {
        Capital(name: name, coordinates: Location.Coordinates(latitude: lat, longitude: lon))
    }

    /// ISO-3166-1 alpha-2 → capital. Sorted alphabetically by ISO
    /// for diff-friendly maintenance. ~200 entries, ~6 KB compiled.
    public static let table: [String: Capital] = [
        "AD": cap("Andorra la Vella", 42.50630, 1.52180),
        "AE": cap("Abu Dhabi",        24.45390, 54.37730),
        "AF": cap("Kabul",            34.55530, 69.20750),
        "AG": cap("St. John's",       17.11710, -61.84560),
        "AL": cap("Tirana",           41.32750, 19.81890),
        "AM": cap("Yerevan",          40.17920, 44.49910),
        "AO": cap("Luanda",           -8.83830, 13.23440),
        "AR": cap("Buenos Aires",    -34.60370, -58.38160),
        "AT": cap("Vienna",           48.20820, 16.37380),
        "AU": cap("Canberra",        -35.28090, 149.13000),
        "AZ": cap("Baku",             40.40930, 49.86710),
        "BA": cap("Sarajevo",         43.85630, 18.41310),
        "BB": cap("Bridgetown",       13.10390, -59.61320),
        "BD": cap("Dhaka",            23.81030, 90.41250),
        "BE": cap("Brussels",         50.85030, 4.35170),
        "BF": cap("Ouagadougou",      12.36560, -1.53390),
        "BG": cap("Sofia",            42.69770, 23.32190),
        "BH": cap("Manama",           26.22850, 50.58600),
        "BI": cap("Gitega",           -3.42710, 29.92460),
        "BJ": cap("Porto-Novo",        6.49690, 2.60360),
        "BN": cap("Bandar Seri Begawan", 4.90310, 114.93980),
        "BO": cap("La Paz",          -16.49000, -68.11930),
        "BR": cap("Brasília",        -15.79750, -47.89190),
        "BS": cap("Nassau",           25.04780, -77.35540),
        "BT": cap("Thimphu",          27.47120, 89.63390),
        "BW": cap("Gaborone",        -24.62820, 25.92310),
        "BY": cap("Minsk",            53.90060, 27.55900),
        "BZ": cap("Belmopan",         17.25140, -88.76700),
        "CA": cap("Ottawa",           45.42150, -75.69720),
        "CD": cap("Kinshasa",         -4.44190, 15.26630),
        "CF": cap("Bangui",            4.39470, 18.55820),
        "CG": cap("Brazzaville",      -4.26340, 15.24290),
        "CH": cap("Bern",             46.94800, 7.44740),
        "CI": cap("Yamoussoukro",      6.82760, -5.28930),
        "CL": cap("Santiago",        -33.44890, -70.66930),
        "CM": cap("Yaoundé",           3.84800, 11.50210),
        "CN": cap("Beijing",          39.90420, 116.40740),
        "CO": cap("Bogotá",            4.71100, -74.07210),
        "CR": cap("San José",          9.92810, -84.09070),
        "CU": cap("Havana",           23.11360, -82.36660),
        "CV": cap("Praia",            14.93300, -23.51330),
        "CY": cap("Nicosia",          35.18560, 33.38230),
        "CZ": cap("Prague",           50.07550, 14.43780),
        "DE": cap("Berlin",           52.52000, 13.40500),
        "DJ": cap("Djibouti",         11.82510, 42.59030),
        "DK": cap("Copenhagen",       55.67610, 12.56830),
        "DM": cap("Roseau",           15.30100, -61.38800),
        "DO": cap("Santo Domingo",    18.48610, -69.93120),
        "DZ": cap("Algiers",          36.75380, 3.05880),
        "EC": cap("Quito",            -0.18070, -78.46780),
        "EE": cap("Tallinn",          59.43700, 24.75360),
        "EG": cap("Cairo",            30.04440, 31.23570),
        "ER": cap("Asmara",           15.32290, 38.92510),
        "ES": cap("Madrid",           40.41680, -3.70380),
        "ET": cap("Addis Ababa",       9.14500, 38.74510),
        "FI": cap("Helsinki",         60.16990, 24.93840),
        "FJ": cap("Suva",            -18.12480, 178.45010),
        "FM": cap("Palikir",           6.92480, 158.16110),
        "FR": cap("Paris",            48.85660, 2.35220),
        "GA": cap("Libreville",        0.41620, 9.46730),
        "GB": cap("London",           51.50740, -0.12780),
        "GD": cap("St. George's",     12.05640, -61.74860),
        "GE": cap("Tbilisi",          41.71510, 44.82710),
        "GH": cap("Accra",             5.60370, -0.18700),
        "GM": cap("Banjul",           13.45490, -16.57900),
        "GN": cap("Conakry",           9.64120, -13.57840),
        "GQ": cap("Malabo",            3.75230, 8.78420),
        "GR": cap("Athens",           37.98380, 23.72750),
        "GT": cap("Guatemala City",   14.63490, -90.50690),
        "GU": cap("Hagåtña",          13.47570, 144.74810),
        "GW": cap("Bissau",           11.86360, -15.59770),
        "GY": cap("Georgetown",        6.80130, -58.15510),
        "HK": cap("Hong Kong",        22.31930, 114.16940),
        "HN": cap("Tegucigalpa",      14.07230, -87.19210),
        "HR": cap("Zagreb",           45.81500, 15.96660),
        "HT": cap("Port-au-Prince",   18.59440, -72.30740),
        "HU": cap("Budapest",         47.49790, 19.04020),
        "ID": cap("Jakarta",          -6.20880, 106.84560),
        "IE": cap("Dublin",           53.34980, -6.26030),
        "IL": cap("Jerusalem",        31.76830, 35.21370),
        "IN": cap("New Delhi",        28.61390, 77.20900),
        "IQ": cap("Baghdad",          33.31520, 44.36610),
        "IR": cap("Tehran",           35.68920, 51.38900),
        "IS": cap("Reykjavík",        64.14660, -21.94260),
        "IT": cap("Rome",             41.90280, 12.49640),
        "JM": cap("Kingston",         17.97140, -76.79360),
        "JO": cap("Amman",            31.94540, 35.92840),
        "JP": cap("Tokyo",            35.67620, 139.65030),
        "KE": cap("Nairobi",          -1.29210, 36.82190),
        "KG": cap("Bishkek",          42.87460, 74.59980),
        "KH": cap("Phnom Penh",       11.55640, 104.92820),
        "KI": cap("Tarawa",            1.35070, 173.03600),
        "KM": cap("Moroni",          -11.71720, 43.24730),
        "KN": cap("Basseterre",       17.30260, -62.71770),
        "KP": cap("Pyongyang",        39.03920, 125.76250),
        "KR": cap("Seoul",            37.56650, 126.97800),
        "KW": cap("Kuwait City",      29.37590, 47.97740),
        "KZ": cap("Astana",           51.16050, 71.47040),
        "LA": cap("Vientiane",        17.97570, 102.63310),
        "LB": cap("Beirut",           33.88860, 35.49550),
        "LC": cap("Castries",         14.01010, -60.98750),
        "LI": cap("Vaduz",            47.14100, 9.52090),
        "LK": cap("Colombo",           6.92710, 79.86120),
        "LR": cap("Monrovia",          6.30040, -10.79670),
        "LS": cap("Maseru",          -29.31510, 27.48690),
        "LT": cap("Vilnius",          54.68720, 25.27970),
        "LU": cap("Luxembourg",       49.61160, 6.13190),
        "LV": cap("Riga",             56.94960, 24.10520),
        "LY": cap("Tripoli",          32.88720, 13.19130),
        "MA": cap("Rabat",            34.02090, -6.84160),
        "MC": cap("Monaco",           43.73840, 7.42460),
        "MD": cap("Chișinău",         47.01050, 28.86380),
        "ME": cap("Podgorica",        42.44110, 19.26360),
        "MG": cap("Antananarivo",   -18.87920, 47.50790),
        "MH": cap("Majuro",            7.11640, 171.18450),
        "MK": cap("Skopje",           41.99810, 21.42540),
        "ML": cap("Bamako",           12.63920, -8.00290),
        "MM": cap("Naypyidaw",        19.74510, 96.11500),
        "MN": cap("Ulaanbaatar",      47.88640, 106.90570),
        "MO": cap("Macau",            22.19870, 113.54390),
        "MR": cap("Nouakchott",       18.07350, -15.95820),
        "MT": cap("Valletta",         35.89890, 14.51460),
        "MU": cap("Port Louis",      -20.16080, 57.50120),
        "MV": cap("Malé",              4.17550, 73.50930),
        "MW": cap("Lilongwe",        -13.96260, 33.78740),
        "MX": cap("Mexico City",      19.43260, -99.13320),
        "MY": cap("Kuala Lumpur",      3.13900, 101.68690),
        "MZ": cap("Maputo",          -25.96920, 32.57320),
        "NA": cap("Windhoek",        -22.55940, 17.08320),
        "NE": cap("Niamey",           13.51160, 2.11540),
        "NG": cap("Abuja",             9.07650, 7.39860),
        "NI": cap("Managua",          12.11500, -86.23620),
        "NL": cap("Amsterdam",        52.36760, 4.90410),
        "NO": cap("Oslo",             59.91390, 10.75220),
        "NP": cap("Kathmandu",        27.71720, 85.32400),
        "NR": cap("Yaren",            -0.54770, 166.92090),
        "NZ": cap("Wellington",      -41.28650, 174.77620),
        "OM": cap("Muscat",           23.58800, 58.38290),
        "PA": cap("Panama City",       8.98330, -79.51970),
        "PE": cap("Lima",            -12.04640, -77.04280),
        "PG": cap("Port Moresby",     -9.44380, 147.18030),
        "PH": cap("Manila",           14.59950, 120.98420),
        "PK": cap("Islamabad",        33.68440, 73.04790),
        "PL": cap("Warsaw",           52.22970, 21.01220),
        "PR": cap("San Juan",         18.46550, -66.10570),
        "PS": cap("Ramallah",         31.90220, 35.20630),
        "PT": cap("Lisbon",           38.72230, -9.13930),
        "PW": cap("Ngerulmud",         7.50060, 134.62420),
        "PY": cap("Asunción",        -25.26370, -57.57590),
        "QA": cap("Doha",             25.27600, 51.52000),
        "RO": cap("Bucharest",        44.42680, 26.10250),
        "RS": cap("Belgrade",         44.78660, 20.44890),
        "RU": cap("Moscow",           55.75580, 37.61730),
        "RW": cap("Kigali",           -1.94410, 30.06190),
        "SA": cap("Riyadh",           24.71360, 46.67530),
        "SB": cap("Honiara",          -9.43800, 159.94980),
        "SC": cap("Victoria",         -4.61910, 55.45130),
        "SD": cap("Khartoum",         15.50070, 32.55990),
        "SE": cap("Stockholm",        59.32930, 18.06860),
        "SG": cap("Singapore",         1.35210, 103.81980),
        "SI": cap("Ljubljana",        46.05690, 14.50580),
        "SK": cap("Bratislava",       48.14860, 17.10770),
        "SL": cap("Freetown",          8.46570, -13.23170),
        "SM": cap("San Marino",       43.94240, 12.45780),
        "SN": cap("Dakar",            14.71670, -17.46770),
        "SO": cap("Mogadishu",         2.04690, 45.31820),
        "SR": cap("Paramaribo",        5.85200, -55.20380),
        "SS": cap("Juba",              4.85940, 31.57130),
        "ST": cap("São Tomé",          0.33020, 6.73330),
        "SV": cap("San Salvador",     13.69290, -89.21820),
        "SY": cap("Damascus",         33.51380, 36.27650),
        "SZ": cap("Mbabane",         -26.30540, 31.13670),
        "TD": cap("N'Djamena",        12.13480, 15.05570),
        "TG": cap("Lomé",              6.13190, 1.22540),
        "TH": cap("Bangkok",          13.75630, 100.50180),
        "TJ": cap("Dushanbe",         38.55980, 68.78700),
        "TL": cap("Dili",             -8.55690, 125.56030),
        "TM": cap("Ashgabat",         37.96000, 58.32600),
        "TN": cap("Tunis",            36.80650, 10.18150),
        "TO": cap("Nukuʻalofa",      -21.13930, -175.20180),
        "TR": cap("Ankara",           39.92080, 32.85410),
        "TT": cap("Port of Spain",    10.65490, -61.50190),
        "TV": cap("Funafuti",         -8.52110, 179.19620),
        "TW": cap("Taipei",           25.03300, 121.56540),
        "TZ": cap("Dodoma",           -6.16300, 35.74150),
        "UA": cap("Kyiv",             50.45010, 30.52340),
        "UG": cap("Kampala",           0.34760, 32.58250),
        "US": cap("Washington",       38.90720, -77.03690),
        "UY": cap("Montevideo",      -34.90110, -56.16450),
        "UZ": cap("Tashkent",         41.29950, 69.24010),
        "VA": cap("Vatican City",     41.90290, 12.45340),
        "VC": cap("Kingstown",        13.16070, -61.22480),
        "VE": cap("Caracas",          10.48060, -66.90360),
        "VN": cap("Hanoi",            21.02850, 105.85420),
        "VU": cap("Port Vila",       -17.73340, 168.32730),
        "WS": cap("Apia",            -13.83930, -171.77870),
        "XK": cap("Pristina",         42.66290, 21.16550),
        "YE": cap("Sanaa",            15.36940, 44.19100),
        "ZA": cap("Pretoria",        -25.74790, 28.22930),
        "ZM": cap("Lusaka",          -15.38750, 28.32280),
        "ZW": cap("Harare",          -17.82520, 31.03350)
    ]
}
