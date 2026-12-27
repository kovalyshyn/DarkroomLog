import Foundation
import Testing
@testable import DarkroomLog

@MainActor
struct LocalizationTests {
    private func ukrainian() throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: "uk", ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    private func uk(_ key: String.LocalizationValue) throws -> String {
        String(localized: key, bundle: try ukrainian(), locale: Locale(identifier: "uk"))
    }

    @Test func ukrainianPlurals() throws {
        let expected = [1: "1 відбиток", 2: "2 відбитки", 5: "5 відбитків", 11: "11 відбитків", 21: "21 відбиток", 22: "22 відбитки"]
        for (n, text) in expected { #expect(try uk("\(n) prints") == text) }
    }

    @Test func pluralWithSecondArgument() throws {
        let date = "1 січ."
        #expect(try uk("Expires in \(3) days — \(date)") == "Ще 3 дні — до 1 січ.")
    }

    @Test func filmDeveloperAndAppDeveloperDiffer() throws {
        #expect(try uk("Developer") == "Проявник")
        #expect(try uk("about.developer") == "Розробник")
    }

    @Test func copySuffixKeepsTheName() throws {
        let name = "MGIV"
        #expect(try uk("\(name) copy") == "MGIV копія")
        #expect(try uk("\(name) copy \(2)") == "MGIV копія 2")
    }

    @Test func permissionTextsAreTranslated() throws {
        let bundle = try ukrainian()
        for key in ["NSCameraUsageDescription", "NSPhotoLibraryAddUsageDescription"] {
            let text = bundle.localizedString(forKey: key, value: "", table: "InfoPlist")
            #expect(text.hasPrefix("Щоб"))
        }
    }

    /// Stored values stay language-independent codes.
    @Test func storedCodesAreNotTranslated() {
        #expect(FilmRollStatus.allCases.map(\.rawValue) == ["loaded", "exposed", "developing", "developed", "done"])
        #expect(EquipmentType.lens.rawValue == "lens")
    }
}
