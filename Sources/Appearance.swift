import AppKit
import Foundation

enum Palette {
  static func parse(_ text: String, systemDark: Bool) -> String {
    var desktop = false
    for raw in text.split(whereSeparator: \.isNewline) {
      let line = raw.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces)
      if line.first == "[" {
        desktop = line == "[desktop]"
        continue
      }
      if !desktop { continue }
      let pair = line.split(separator: "=", maxSplits: 1).map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      if pair.count == 2 && pair[0] == "appearanceTheme" {
        switch pair[1] {
        case "\"light\"", "'light'": return "Day"
        case "\"dark\"", "'dark'": return "Night"
        default: break
        }
      }
    }
    return systemDark ? "Night" : "Day"
  }
  static func current() -> String {
    let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      ".codex/config.toml")
    let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return parse((try? String(contentsOf: file, encoding: .utf8)) ?? "", systemDark: dark)
  }
}
