import Foundation
@main enum LocalCheck {
    static func main() async throws {
        Checks.geometry()
        Checks.quantities()
        Checks.subscription()
        let url=URL(fileURLWithPath:".build/test-rooms.json")
        try Checks.persistence(url)
        await Task.detached { Checks.performance() }.value
        print("PASS · geometry, units, quantities, subscription expiry and revocation, storage, rating, performance")
    }
}
