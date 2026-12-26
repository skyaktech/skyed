// Fails unless this text can be read in a picture: swift find-text.swift <picture> <text>
import Foundation
import Vision

let request = VNRecognizeTextRequest()
request.usesLanguageCorrection = false
try VNImageRequestHandler(url: URL(filePath: CommandLine.arguments[1])).perform([request])
let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
print(lines.joined(separator: "\n"))
exit(lines.contains { $0.contains(CommandLine.arguments[2]) } ? 0 : 1)
