import Foundation
@main struct Tests {
    static func main() throws {
        precondition(FaceStyle.allCases.count == 4)
        precondition(FacePalette.allCases.count == 5)
        var value = FacePreferences()
        value.style = .kinetic; value.palette = .ice; value.revision = 100
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(FacePreferences.self, from: data)
        precondition(value == decoded)
        precondition(value.newer(than: FacePreferences()))
        precondition(!value.newer(than: value))
        print("MORPH preferences tests passed")
    }
}
