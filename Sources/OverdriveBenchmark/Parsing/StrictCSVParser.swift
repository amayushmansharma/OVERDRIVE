import Foundation
import OverdriveCore

public struct ParsedCSVTable: Sendable, Equatable {
    public let headers: [String]
    public let normalizedHeaders: [String]
    public let rows: [[String]]
}

/// Strict RFC-4180 CSV parser supporting UTF-8, LF/CRLF, quoted fields, escaped quotes (`""`),
/// duplicate header rejection, and bounded field/row limits. Never splits naively on commas.
public enum StrictCSVParser {
    public static let maxFieldLength = 4_096
    public static let maxRowCount = 1_000_000

    public static func parse(_ text: String) throws -> ParsedCSVTable {
        let stripped = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard !stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw OverdriveError.malformedBenchmark("Empty CSV file")
        }

        var rows: [[String]] = []
        var currentRow: [String] = []
        var field = ""
        var inQuotes = false
        var fieldStartedWithQuote = false
        var atFieldStart = true

        let chars = Array(stripped.unicodeScalars)
        var i = 0

        func finishField() throws {
            if field.count > maxFieldLength {
                throw OverdriveError.malformedBenchmark("CSV field exceeds maximum length (\(maxFieldLength))")
            }
            currentRow.append(field)
            field = ""
            atFieldStart = true
            fieldStartedWithQuote = false
        }

        func finishRow() throws {
            try finishField()
            if rows.count >= maxRowCount {
                throw OverdriveError.malformedBenchmark("CSV row count exceeds limit (\(maxRowCount))")
            }
            rows.append(currentRow)
            currentRow = []
        }

        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                        i += 1
                        // After closing quote, only comma, newline, or EOF is valid
                        if i < chars.count {
                            let next = chars[i]
                            if next != "," && next != "\n" && next != "\r" {
                                throw OverdriveError.malformedBenchmark("Unexpected character after closing quote in CSV row \(rows.count + 1)")
                            }
                        }
                        continue
                    }
                } else {
                    field.append(Character(c))
                    if field.count > maxFieldLength {
                        throw OverdriveError.malformedBenchmark("CSV field exceeds maximum length (\(maxFieldLength))")
                    }
                    i += 1
                    continue
                }
            } else {
                if atFieldStart && c == "\"" {
                    inQuotes = true
                    fieldStartedWithQuote = true
                    atFieldStart = false
                    i += 1
                    continue
                }
                if !atFieldStart && !fieldStartedWithQuote && c == "\"" {
                    throw OverdriveError.malformedBenchmark("Unescaped quote inside unquoted CSV field at row \(rows.count + 1)")
                }
                if c == "," {
                    try finishField()
                    i += 1
                    continue
                }
                if c == "\r" {
                    if i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 2
                    } else {
                        i += 1
                    }
                    try finishRow()
                    continue
                }
                if c == "\n" {
                    i += 1
                    try finishRow()
                    continue
                }
                field.append(Character(c))
                atFieldStart = false
                if field.count > maxFieldLength {
                    throw OverdriveError.malformedBenchmark("CSV field exceeds maximum length (\(maxFieldLength))")
                }
                i += 1
            }
        }

        if inQuotes {
            throw OverdriveError.malformedBenchmark("Unterminated quoted field in CSV")
        }
        if !atFieldStart || !currentRow.isEmpty {
            try finishRow()
        }

        guard let header = rows.first, !header.isEmpty else {
            throw OverdriveError.malformedBenchmark("Missing CSV header")
        }

        if Set(header).count != header.count {
            throw OverdriveError.malformedBenchmark("Duplicate raw CSV header columns")
        }
        let normHeader = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if Set(normHeader).count != normHeader.count {
            throw OverdriveError.malformedBenchmark("Duplicate normalized CSV header columns")
        }

        let dataRows = Array(rows.dropFirst())
        guard !dataRows.isEmpty else {
            throw OverdriveError.malformedBenchmark("CSV contains header only and zero frame rows")
        }

        let expectedCols = header.count
        for (idx, r) in dataRows.enumerated() {
            if r.count < expectedCols {
                throw OverdriveError.malformedBenchmark("Truncated or missing fields at CSV row \(idx + 2) (\(r.count) < \(expectedCols))")
            }
            if r.count > expectedCols {
                throw OverdriveError.malformedBenchmark("Unexpected extra fields at CSV row \(idx + 2) (\(r.count) > \(expectedCols))")
            }
        }

        return ParsedCSVTable(headers: header, normalizedHeaders: normHeader, rows: dataRows)
    }
}
