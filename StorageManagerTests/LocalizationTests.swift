import Testing
import Foundation
@testable import StorageManager

/// Reads the compiled string catalog straight from each language's folder in the app,
/// so these run the same whatever language the simulator is in.
@MainActor
struct LocalizationTests {
    private func bundle(_ code: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: code, ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    private func english(_ value: String.LocalizationValue) throws -> String {
        String(localized: value, bundle: try bundle("en"), locale: Locale(identifier: "en_US"))
    }

    private func arabic(_ value: String.LocalizationValue) throws -> String {
        // Latin digits keep the expectations readable; the plural rules are Arabic's either way.
        // Foundation wraps each argument in direction isolates (U+2066–U+2069) in a right-to-left
        // language, so "OneDrive" or "1 GB" can't flip the sentence around them. Drop them to compare.
        String(localized: value, bundle: try bundle("ar"), locale: Locale(identifier: "ar@numbers=latn"))
            .filter { !("\u{2066}"..."\u{2069}").contains($0) }
    }

    @Test func arabicArgumentsAreIsolated() throws {
        let raw = String(localized: "Moved \(4) originals to \("OneDrive"), kept smaller copies",
                         bundle: try bundle("ar"), locale: Locale(identifier: "ar"))
        #expect(raw.contains("\u{2068}OneDrive\u{2069}"))
    }

    @Test func englishPlurals() throws {
        #expect(try english("\(1) videos") == "1 video")
        #expect(try english("\(3) videos") == "3 videos")
        #expect(try english("Delete \(1) Copies") == "Delete Copy")
        #expect(try english("Delete \(1) Originals + \(2) Copies (Free \("1 GB"))") == "Delete 1 Original + 2 Copies (Free 1 GB)")
        #expect(try english("\(1) videos have a shrunk copy in Photos. Delete the originals to free \("2 GB").")
                == "1 video has a shrunk copy in Photos. Delete the original to free 2 GB.")
    }

    @Test func arabicPluralsUseAllSixForms() throws {
        #expect(try arabic("\(1) videos") == "مقطع واحد")
        #expect(try arabic("\(2) videos") == "مقطعان")
        #expect(try arabic("\(3) videos") == "3 مقاطع")
        #expect(try arabic("\(11) videos") == "11 مقطعًا")
        #expect(try arabic("\(100) videos") == "100 مقطع")
        #expect(try arabic("Delete \(1) Originals + \(2) Copies (Free \("1 GB"))") == "حذف المقطع الأصلي + نسختين (تحرير 1 GB)")
        #expect(try arabic("Delete \(2) Videos (Free \("1 GB"))") == "حذف مقطعين (تحرير 1 GB)")
        #expect(try arabic("\(2) copies") == "نسختان")
    }

    @Test func duplicatesPlurals() throws {
        #expect(try english("Delete \(1) Videos (Free \("1 GB"))") == "Delete 1 Video (Free 1 GB)")
        #expect(try english("\(1) extra copies of your videos. Delete the extras to free \("2 GB").")
                == "1 extra copy of your videos. Delete the extras to free 2 GB.")
    }

    @Test func arabicKeepsArgumentOrder() throws {
        #expect(try arabic("\("1 GB") free of \("5 GB")") == "1 GB متاحة من 5 GB")
        #expect(try arabic("Moved \(4) originals to \("OneDrive"), kept smaller copies, saved \("3 GB")")
                == "تم نقل 4 مقاطع أصلية إلى OneDrive، وبقيت النسخ الأصغر، ووفّرت 3 GB")
    }

    @Test func percentAndDurationFollowTheLocale() {
        #expect(Percent.string(0.5).contains("50"))
        #expect(Percent.string(2) == Percent.string(1))
        #expect(DurationFormatting.string(65).contains("05"))
    }
}
