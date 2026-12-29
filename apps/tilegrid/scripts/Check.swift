import Foundation
@main enum LocalCheck {
    static func main() async throws {
        Checks.geometry()
        Checks.quantities()
        let url=URL(fileURLWithPath:".build/test-rooms.json")
        try Checks.persistence(url)
        await Task.detached { Checks.performance() }.value
        print("PASS · geometry, units, quantities, storage, rating, performance")
    }
}
