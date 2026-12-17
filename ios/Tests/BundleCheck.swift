// Exercise Foundation's layout detection on the actual device bundle.
// Parsing Info.plist directly doesn't prove that the installer can locate it.
import Foundation

guard CommandLine.arguments.count == 2 else {
    fatalError("Expected path to the unsigned app")
}
let url = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let expected = "com.kinah.livetranslate"
guard let bundle = Bundle(url: url), bundle.bundleIdentifier == expected,
      let build = bundle.infoDictionary?["CFBundleVersion"] as? String, !build.isEmpty,
      bundle.infoDictionary?["CFBundleExecutable"] as? String == "KinahLiveTranslate" else {
    fatalError("Foundation could not resolve Kinah bundle identity")
}
for name in ["models.tsv", "marian.bin", "silero.onnx", "opencc/STCharacters.txt"] {
    let asset = bundle.bundleURL.appendingPathComponent("KinahData").appendingPathComponent(name)
    guard FileManager.default.isReadableFile(atPath: asset.path) else {
        fatalError("Missing KinahData asset: \(name)")
    }
}
print("Foundation bundle OK · \(expected) · build \(build)")
