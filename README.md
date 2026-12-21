# sTTS releases

The public packages of **sTTS**, Superroute's own text-to-speech SDK. The source is private; every release is written
here by sTTS's release workflow (do not edit by hand). Documentation: https://open.superroute.ca/developer/stts

## iOS and macOS — Swift package `STTS`

```swift
// Package.swift
.package(url: "https://github.com/Goodneo-Solutions/stts-releases", from: "0.1.0")
// target dependency
.product(name: "STTS", package: "stts-releases")
```

iOS 15+, macOS 12+. Each release is a tag (`0.1.0`, …) on `main`: `Package.swift` and `Sources/STTS`.

## Android — Maven `ca.superroute:stts`

```kotlin
// settings.gradle.kts
dependencyResolutionManagement { repositories { maven("https://goodneo-solutions.github.io/stts-releases/maven") } }
// build.gradle.kts
implementation("ca.superroute:stts:0.1.0")
```

The Maven repository is `maven/`, served by GitHub Pages.

## Other platforms

- Flutter: pub.dev `stts_flutter`
- Web / React / React Native: npm `@superrouteca/stts`, `@superrouteca/stts-react`, `@superrouteca/stts-react-native`
- Windows (.NET): NuGet `Superroute.STTS`

## License

Superroute SDK License.
