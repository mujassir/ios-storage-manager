import Foundation

// Numbers follow the person's locale: Arabic shows Arabic-Indic digits when the region uses them, and
// sizes use the locale's units ("1.2 GB", "١٫٢ غ.ب").

nonisolated enum ByteFormatting {
    /// Always a number: the default "Zero KB" comes out as a Latin "0" in Arabic, next to Arabic-Indic digits.
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: bytes)
    }
}

nonisolated enum DurationFormatting {
    /// "1:05" or "1:02:03", in the locale's digits.
    static func string(_ seconds: Double) -> String {
        let duration = Duration.seconds(Int(seconds.rounded()))
        return duration.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

nonisolated enum Percent {
    /// 0.42 → "42%" (or "٤٢٪"), whole percents.
    static func string(_ fraction: Double) -> String {
        min(max(fraction, 0), 1).formatted(.percent.precision(.fractionLength(0)))
    }
}
