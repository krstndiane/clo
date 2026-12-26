import SwiftUI

/// A colour CLO can name, and how it sits beside others.
nonisolated struct Tone: Hashable, Sendable, Identifiable {
    let name: String
    /// The colour of cloth, not interface styling, so it isn't a design token.
    let hex: UInt32
    /// Degrees on the colour wheel. Nil for neutrals, which go with everything.
    let hue: Double?
    var id: String { name }
    var color: Color { Color(hex: hex) }
    /// Menus only draw images, not shapes.
    var swatch: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { c in
            UIColor(color).setFill()
            UIColor.gray.withAlphaComponent(0.5).setStroke()
            let dot = UIBezierPath(ovalIn: CGRect(x: 1, y: 1, width: 18, height: 18))
            dot.fill()
            dot.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    static let all: [Tone] = [
        Tone(name: "Black", hex: 0x1F1D1C, hue: nil), Tone(name: "Charcoal", hex: 0x474747, hue: nil),
        Tone(name: "Grey", hex: 0x9A9A9A, hue: nil), Tone(name: "White", hex: 0xFCFCFA, hue: nil),
        Tone(name: "Cream", hex: 0xF1E7D3, hue: nil), Tone(name: "Beige", hex: 0xD3BC97, hue: nil),
        Tone(name: "Brown", hex: 0x6B4530, hue: nil), Tone(name: "Navy", hex: 0x1F2A44, hue: nil),
        Tone(name: "Indigo", hex: 0x34435E, hue: nil),
        Tone(name: "Blue", hex: 0x5B8BC4, hue: 212), Tone(name: "Teal", hex: 0x2E7F80, hue: 180),
        Tone(name: "Green", hex: 0x4F8E54, hue: 125), Tone(name: "Dark green", hex: 0x2B4A33, hue: 135),
        Tone(name: "Sage", hex: 0x9CA88A, hue: 84), Tone(name: "Olive", hex: 0x6D6B3A, hue: 58),
        Tone(name: "Yellow", hex: 0xE3B93C, hue: 45), Tone(name: "Orange", hex: 0xD97A35, hue: 25),
        Tone(name: "Red", hex: 0xB3262B, hue: 358), Tone(name: "Burgundy", hex: 0x682331, hue: 348),
        Tone(name: "Pink", hex: 0xE39DB0, hue: 344), Tone(name: "Purple", hex: 0x77559B, hue: 269),
    ]

    private static let named: [String: Tone] = {
        var out = Dictionary(uniqueKeysWithValues: all.map { ($0.name.lowercased(), $0) })
        // Words people type.
        for (word, name) in ["denim": "indigo", "gray": "grey", "khaki": "beige", "tan": "beige", "ivory": "cream", "off-white": "cream", "off white": "cream",
                             "maroon": "burgundy", "wine": "burgundy", "mustard": "yellow", "gold": "yellow", "lilac": "purple", "violet": "purple",
                             "lavender": "purple", "mint": "sage", "sky blue": "blue", "light blue": "blue", "dark blue": "navy", "peach": "orange",
                             "rust": "orange", "coral": "red", "chocolate": "brown", "silver": "grey"] { out[word] = out[name] }
        return out
    }()

    /// "Cream, black" is two tones. Words CLO doesn't know are left out.
    static func parse(_ text: String) -> [Tone] {
        text.lowercased().split { ",/&+".contains($0) }.compactMap { named[$0.trimmingCharacters(in: .whitespaces)] }
    }

    /// Main colours only: a black stripe on a cream knit doesn't count against it.
    /// 0.4 sits well, 0 is unknown or neither, -0.7 pulls apart. Small next to weather, which moves a piece by 2 to 4.
    static func match(_ a: [Tone], _ b: [Tone]) -> Double {
        guard let a = a.first, let b = b.first else { return 0 }
        guard let x = a.hue, let y = b.hue else { return a.hue == nil && b.hue == nil ? 0.25 : 0.4 }
        let apart = min(abs(x - y), 360 - abs(x - y))
        switch apart {
        case ..<35: return 0.3
        case ..<70: return 0
        case ..<150: return -0.7
        default: return -0.4
        }
    }
}
