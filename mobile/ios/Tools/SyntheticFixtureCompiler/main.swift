import Foundation

guard CommandLine.arguments.count == 3 else {
    throw NSError(domain: "SyntheticFixtureCompiler", code: 1,
                  userInfo: [NSLocalizedDescriptionKey: "입력 fixture와 출력 Swift 경로가 필요합니다."])
}
let input = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let data = try Data(contentsOf: input)
// Validate JSON before creating a source; no duplicate fixture is checked in.
_ = try JSONSerialization.jsonObject(with: data)
let encoded = data.map(String.init).joined(separator: ",")
let source = "import Foundation\nenum SyntheticFixtureData { static let bytes = Data([\(encoded)]) }\n"
try source.write(to: output, atomically: true, encoding: .utf8)
