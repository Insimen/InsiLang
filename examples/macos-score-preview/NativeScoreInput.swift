import Foundation

enum NativeScoreInput {
    static func parse(_ input: String) -> Int32? {
        guard input.utf8.prefix(65).count <= 64 else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.first == "−" {
            return Int32("-" + trimmed.dropFirst())
        }
        return Int32(trimmed)
    }
}
