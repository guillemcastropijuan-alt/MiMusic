import Foundation

/// Separa "Bruno Mars, Anderson .Paak" o "Ye feat. André" en artistas individuales,
/// sin romper nombres como "Tyler, The Creator" o "AC/DC".
enum ArtistSplitter {
    /// Nombres que nunca se separan (se pueden ampliar en Ajustes)
    static let defaultExceptions = [
        "Tyler, The Creator",
        "Earth, Wind & Fire",
        "Crosby, Stills, Nash & Young",
        "Crosby, Stills & Nash",
        "Simon & Garfunkel",
        "Hall & Oates",
        "Daryl Hall & John Oates",
        "Mumford & Sons",
        "Florence + The Machine",
        "Belle & Sebastian",
        "Iron & Wine",
        "Chase & Status",
        "Black Country, New Road",
        "Sly & The Family Stone",
        "Tom Petty & The Heartbreakers",
        "Bob Marley & The Wailers",
        "Prince & The Revolution",
        "Kool & The Gang",
        "Marina & The Diamonds",
        "Ike & Tina Turner",
        "Peter, Paul & Mary",
        "Blood, Sweat & Tears"
    ]

    /// Separadores: ; , & + " / " feat. ft. featuring x
    /// La barra sin espacios (AC/DC) no separa.
    private static let separator: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\s*(?:;|,|\s&\s|\s\+\s|\s/\s|\s(?i:feat\.?|ft\.?|featuring)\s|\sx\s)\s*"#
    )

    static func split(_ raw: String, exceptions: [String]) -> [String] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }

        // 1) Protege las excepciones con marcadores
        var protected: [String] = []
        for name in exceptions.sorted(by: { $0.count > $1.count }) where !name.isEmpty {
            while let range = text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) {
                let token = "\u{E000}\(protected.count)\u{E001}"
                protected.append(String(text[range]))
                text.replaceSubrange(range, with: token)
            }
        }

        // 2) Separa
        var parts: [String] = [text]
        if let regex = separator {
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                parts = []
                var start = 0
                for m in matches {
                    parts.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
                    start = m.range.location + m.range.length
                }
                parts.append(ns.substring(from: start))
            }
        }

        // 3) Restaura excepciones, limpia y quita repetidos
        var result: [String] = []
        var seen = Set<String>()
        for var part in parts {
            for (i, original) in protected.enumerated() {
                part = part.replacingOccurrences(of: "\u{E000}\(i)\u{E001}", with: original)
            }
            part = part.trimmingCharacters(in: .whitespacesAndNewlines)
            // "(feat" o paréntesis sueltos que quedan de "Canción (feat. X)"
            part = part.trimmingCharacters(in: CharacterSet(charactersIn: "()[]"))
                .trimmingCharacters(in: .whitespaces)
            let key = part.lowercased()
            if !part.isEmpty, !seen.contains(key) {
                seen.insert(key)
                result.append(part)
            }
        }
        return result.isEmpty ? [raw] : result
    }

    /// Géneros: "Pop; Rock" o "R&B/Soul"
    static func splitGenres(_ raw: String) -> [String] {
        raw.components(separatedBy: CharacterSet(charactersIn: ";/,"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
