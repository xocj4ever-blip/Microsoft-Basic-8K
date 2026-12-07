import Foundation

struct ExtractedAmount: Codable, Hashable {
    let raw: String
    let value: Double
    let currency: String?
}

struct ExtractedDate: Codable, Hashable {
    let raw: String
    let iso8601: String
}

struct KeyValue: Codable, Hashable {
    let key: String
    let value: String
}

/// Structured data pulled out of Vision OCR output.
struct ExtractedData: Codable {
    var emails: [String] = []
    var phoneNumbers: [String] = []
    var urls: [String] = []
    var addresses: [String] = []
    var dates: [ExtractedDate] = []
    var amounts: [ExtractedAmount] = []
    var keyValues: [KeyValue] = []
    var barcodes: [DetectedBarcode] = []

    /// Largest amount on a line that mentions "total" (falls back to the largest amount).
    var totalCandidate: ExtractedAmount?
}

/// Turns OCR lines + their geometry into structured fields.
/// Uses Foundation's NSDataDetector (dates, phones, links, addresses) and
/// regular expressions (emails, money), plus layout rules for key/value pairs.
enum DataExtractor {
    private static let detector: NSDataDetector? = try? NSDataDetector(types:
        NSTextCheckingResult.CheckingType.date.rawValue |
        NSTextCheckingResult.CheckingType.phoneNumber.rawValue |
        NSTextCheckingResult.CheckingType.link.rawValue |
        NSTextCheckingResult.CheckingType.address.rawValue)

    private static let emailRegex = try! NSRegularExpression(
        pattern: #"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#, options: [.caseInsensitive])

    // $1,234.56 | 1.234,56 € | USD 12.00 | 12.00 EUR
    private static let moneyRegex = try! NSRegularExpression(
        pattern: #"(?:(?<pre>[$€£¥₹]|USD|EUR|GBP|JPY|CAD|AUD|INR|CHF)\s?(?<a>[0-9]{1,3}(?:[,.\s][0-9]{3})*(?:[.,][0-9]{1,2})?|[0-9]+(?:[.,][0-9]{1,2})?))|(?:(?<b>[0-9]{1,3}(?:[,.\s][0-9]{3})*[.,][0-9]{2}|[0-9]+[.,][0-9]{2})\s?(?<post>[$€£¥₹]|USD|EUR|GBP|JPY|CAD|AUD|INR|CHF)?)"#,
        options: [.caseInsensitive])

    private static let inlineKeyValueRegex = try! NSRegularExpression(
        pattern: #"^\s*([A-Za-z][A-Za-z0-9 #./()\-]{1,40}?)\s*[:：]\s*(.+?)\s*$"#)

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()

    static func extract(from ocr: OCRPageResult) -> ExtractedData {
        var data = ExtractedData()
        data.barcodes = ocr.barcodes

        for line in ocr.lines {
            let text = line.text
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)

            for match in emailRegex.matches(in: text, range: range) {
                data.emails.append(ns.substring(with: match.range))
            }

            detector?.enumerateMatches(in: text, range: range) { result, _, _ in
                guard let result else { return }
                let raw = ns.substring(with: result.range)
                switch result.resultType {
                case .date:
                    if let date = result.date {
                        data.dates.append(ExtractedDate(raw: raw, iso8601: isoFormatter.string(from: date)))
                    }
                case .phoneNumber:
                    data.phoneNumbers.append(result.phoneNumber ?? raw)
                case .link:
                    if let url = result.url, url.scheme != "mailto" { data.urls.append(url.absoluteString) }
                case .address:
                    data.addresses.append(raw)
                default: break
                }
            }

            for match in moneyRegex.matches(in: text, range: range) {
                if let amount = parseAmount(match, in: ns) { data.amounts.append(amount) }
            }
        }

        data.keyValues = keyValues(from: ocr.lines)
        data.totalCandidate = totalCandidate(lines: ocr.lines, amounts: data.amounts)

        data.emails = unique(data.emails)
        data.phoneNumbers = unique(data.phoneNumbers)
        data.urls = unique(data.urls)
        data.addresses = unique(data.addresses)
        data.dates = unique(data.dates)
        data.amounts = unique(data.amounts)
        data.keyValues = unique(data.keyValues)
        return data
    }

    // MARK: - Money

    private static func parseAmount(_ match: NSTextCheckingResult, in ns: NSString) -> ExtractedAmount? {
        func group(_ name: String) -> String? {
            let r = match.range(withName: name)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        guard let digits = group("a") ?? group("b") else { return nil }
        let currency = group("pre") ?? group("post")
        // Bare numbers without a currency need two decimals (regex enforces) to count as money.
        guard let value = normalizeNumber(digits) else { return nil }
        return ExtractedAmount(raw: ns.substring(with: match.range).trimmingCharacters(in: .whitespaces),
                               value: value, currency: currency?.uppercased())
    }

    /// Handles both 1,234.56 and 1.234,56 conventions.
    static func normalizeNumber(_ s: String) -> Double? {
        var t = s.replacingOccurrences(of: " ", with: "")
        let lastComma = t.lastIndex(of: ",")
        let lastDot = t.lastIndex(of: ".")
        if let c = lastComma, let d = lastDot {
            if c > d { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
            else { t = t.replacingOccurrences(of: ",", with: "") }
        } else if let c = lastComma {
            let decimals = t.distance(from: c, to: t.endIndex) - 1
            t = decimals == 2 ? t.replacingOccurrences(of: ",", with: ".") : t.replacingOccurrences(of: ",", with: "")
        }
        return Double(t)
    }

    private static func totalCandidate(lines: [OCRLine], amounts: [ExtractedAmount]) -> ExtractedAmount? {
        let totalLines = lines.filter {
            let l = $0.text.lowercased()
            return l.contains("total") || l.contains("amount due") || l.contains("balance due")
        }
        var best: ExtractedAmount?
        for line in totalLines {
            let ns = line.text as NSString
            for m in moneyRegex.matches(in: line.text, range: NSRange(location: 0, length: ns.length)) {
                if let a = parseAmount(m, in: ns), a.value > (best?.value ?? -1) { best = a }
            }
        }
        return best ?? amounts.max(by: { $0.value < $1.value })
    }

    // MARK: - Key / value pairs

    private static func keyValues(from lines: [OCRLine]) -> [KeyValue] {
        var pairs: [KeyValue] = []
        var consumed = Set<Int>()

        // 1) "Invoice No: 12345" on one line.
        for (i, line) in lines.enumerated() {
            let ns = line.text as NSString
            if let m = inlineKeyValueRegex.firstMatch(in: line.text, range: NSRange(location: 0, length: ns.length)) {
                pairs.append(KeyValue(key: ns.substring(with: m.range(at: 1)), value: ns.substring(with: m.range(at: 2))))
                consumed.insert(i)
            }
        }

        // 2) Label line ending in ":" with the value to its right on the same row, or directly below.
        for (i, label) in lines.enumerated() where !consumed.contains(i) && label.text.hasSuffix(":") {
            let key = String(label.text.dropLast()).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            let sameRow = lines.enumerated()
                .filter { $0.offset != i && !consumed.contains($0.offset) }
                .filter { abs($0.element.box.midY - label.box.midY) < label.box.height * 0.6 && $0.element.box.x > label.box.maxX }
                .min(by: { $0.element.box.x < $1.element.box.x })
            let below = lines.enumerated()
                .filter { $0.offset != i && !consumed.contains($0.offset) }
                .filter { $0.element.box.y > label.box.maxY &&
                          $0.element.box.y - label.box.maxY < label.box.height * 1.5 &&
                          abs($0.element.box.x - label.box.x) < 0.05 }
                .min(by: { $0.element.box.y < $1.element.box.y })
            if let hit = sameRow ?? below {
                pairs.append(KeyValue(key: key, value: hit.element.text))
                consumed.insert(i); consumed.insert(hit.offset)
            }
        }
        return pairs
    }

    private static func unique<T: Hashable>(_ items: [T]) -> [T] {
        var seen = Set<T>()
        return items.filter { seen.insert($0).inserted }
    }
}
