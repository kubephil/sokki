// Which keys there are, as on the Android keyboard: plain QWERTZ when German
// is among the phone's languages (no umlaut keys: wider keys, fewer slips;
// ä ö ü ß come first when a, o, u or s is held), else QWERTY.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum Key: Hashable {
    case text(String)
    case shift, delete, space, enter, globe
    case page(Page)
    case empty

    enum Page: Hashable { case letters, numbers, symbols }
}

struct Layout {
    /// Rows of keys with their widths; a row is centred.
    let rows: [[(key: Key, width: Double)]]

    static let german = Locale.preferredLanguages.contains { $0.hasPrefix("de") }
    static let letters = german
        ? ["qwertzuiop", "asdfghjkl", "yxcvbnm"]
        : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]

    private static func keys(_ s: String) -> [(key: Key, width: Double)] {
        s.map { (.text(String($0)), 1) }
    }

    /// `extra`: keys next to the space bar (@ for addresses, / for links).
    static func full(_ page: Key.Page, globe: Bool, extra: [String]) -> Layout {
        let middle: [String]
        var third: [(key: Key, width: Double)]
        switch page {
        case .letters:
            middle = [letters[0], letters[1]]
            third = [(.shift, 1.4)] + [(.empty, 0.1)] + keys(letters[2]) + [(.empty, 0.1)] + [(.delete, 1.4)]
        case .numbers:
            middle = ["1234567890", german ? "-/:;()€&@\"" : "-/:;()$&@\""]
            third = [(.page(.symbols), 1.4), (.empty, 0.35)]
            third += ".,?!'".map { (.text(String($0)), 1.3) }
            third += [(.empty, 0.35), (.delete, 1.4)]
        case .symbols:
            middle = ["[]{}#%^*+=", german ? "_\\|~<>$£¥•" : "_\\|~<>€£¥•"]
            third = [(.page(.numbers), 1.4), (.empty, 0.35)]
            third += ".,?!'".map { (.text(String($0)), 1.3) }
            third += [(.empty, 0.35), (.delete, 1.4)]
        }
        var bottom: [(key: Key, width: Double)] = [(.page(page == .letters ? .numbers : .letters), 1.4)]
        if globe { bottom.append((.globe, 1.1)) }
        bottom += extra.map { (.text($0), 1) }
        let used = bottom.reduce(0) { $0 + $1.width } + 1 + 2
        bottom += [(.space, 10 - used), (.text("."), 1), (.enter, 2)]
        return Layout(rows: middle.map(keys) + [third, bottom])
    }

    /// A field for digits only.
    static func digits(globe: Bool, corner: String?) -> Layout {
        func row(_ s: String) -> [(key: Key, width: Double)] { s.map { (.text(String($0)), 10.0 / 3) } }
        let left: (key: Key, width: Double) = corner.map { (.text($0), 10.0 / 3) }
            ?? (globe ? (.globe, 10.0 / 3) : (.empty, 10.0 / 3))
        return Layout(rows: [row("123"), row("456"), row("789"), [left, (.text("0"), 10.0 / 3), (.delete, 10.0 / 3)]])
    }

    /// What a held key offers, best first.
    static func more(_ key: String) -> [String] {
        let list: [String: String] = [
            "a": german ? "äàáâæãåā" : "àáâäæãåā", "o": german ? "öôòóõœøō" : "ôöòóœøōõ",
            "u": german ? "üûùúū" : "ûüùúū", "s": german ? "ßśš" : "ßśš",
            "e": "éèêëęėē", "i": "îïíīįì", "c": "çćč", "n": "ñń", "y": "ÿý", "z": "žźż", "l": "ł", "d": "ð",
            "-": "–—•", "/": "\\", "$": "€£¥₩¢", "€": "$£¥₩¢", "&": "§", "\"": "„“”»«", "'": "’‘‚`",
            ".": "…", "?": "¿", "!": "¡", "%": "‰", "=": "≠≈", "0": "°",
        ]
        return (list[key] ?? "").map(String.init)
    }
}
