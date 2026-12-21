// swift-tools-version:5.9
import PackageDescription

// sTTS for iOS and macOS, release 0.1.0. Written by sTTS's release workflow; do not edit by hand.
// STTS: Superroute's text-to-speech over AVSpeechSynthesizer (STts, STtsEngine, STtsSpeaker, STtsVoices).
// Documentation: https://open.superroute.ca/developer/stts
let package = Package(
    name: "STTS",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "STTS", targets: ["STTS"]),
    ],
    targets: [
        .target(name: "STTS", path: "Sources/STTS"),
    ]
)
