import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1])
try Checks.samplesCheck { try Data(contentsOf: root.appendingPathComponent("ios/TrackFolio/" + $0)) }
try Checks.formats()
try Checks.subscription()
try Checks.quota()
try Checks.persistence(root.appendingPathComponent(".cache/" + UUID().uuidString))
let kmz = try Data(contentsOf: root.appendingPathComponent(".cache/test.kmz"))
guard try RouteReader.parse(kmz).points.count == 271 else { throw Failure.invalid }
try Checks.benchmark(limit: Double(CommandLine.arguments[2])!)
print("TrackFolio Swift core passed")
