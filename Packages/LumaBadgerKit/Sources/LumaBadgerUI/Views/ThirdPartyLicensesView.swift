import Foundation

enum ThirdPartyNotices {
    static func load(from url: URL?) -> String? {
        guard let url, let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        // Keep the license text verbatim, excluding the contributor instructions.
        let document = markdown.components(separatedBy: "\n## Updating This File").first ?? markdown
        let text = document
            .components(separatedBy: "\n")
            .filter { $0 != "```" && $0 != "# Third-Party Notices" }
            .map { $0.hasPrefix("## ") ? String($0.dropFirst(3)) : $0 }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

#if canImport(UIKit)
import SwiftUI

struct ThirdPartyLicensesView: View {
    private let notices = ThirdPartyNotices.load(
        from: Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md")
    )

    var body: some View {
        Group {
            if let notices {
                ScrollView {
                    Text(verbatim: notices)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            } else {
                ContentUnavailableView("Licenses Unavailable", systemImage: "doc.text")
            }
        }
        .navigationTitle("Third-Party Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
