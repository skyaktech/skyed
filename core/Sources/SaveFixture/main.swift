import Foundation
import SkyedCore

// Usage: SaveFixture FILE SIZE. Fills the file with a's, then b's, and so on.
let file = URL(filePath: CommandLine.arguments[1])
let texts = ["a", "b"].map { String(repeating: $0, count: Int(CommandLine.arguments[2])!) }
var version = try FileVersion(of: file)
print("ready")
fflush(stdout)
while true {
  for text in texts {
    version = try TextFile.save(text, as: .utf8, to: file, replacing: version)
  }
}
