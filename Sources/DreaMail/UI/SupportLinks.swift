import AppKit
import SwiftUI

/// The "Support DreaMail" buttons of the README, shown in About and in
/// Settings → Support. Fixed URLs, opened with NSWorkspace.
enum SupportLink: CaseIterable {
    case githubSponsors, patreon, buyMeACoffee

    var url: URL {
        switch self {
        case .githubSponsors: return URL(string: "https://github.com/sponsors/bateman")!
        case .patreon: return URL(string: "https://patreon.com/DreaMail")!
        case .buyMeACoffee: return URL(string: "https://buymeacoffee.com/bateman")!
        }
    }
    /// The README's alt text.
    var label: String {
        switch self {
        case .githubSponsors: return "Sponsor on GitHub"
        case .patreon: return "Support on Patreon"
        case .buyMeACoffee: return "Buy me a coffee"
        }
    }
    var imageName: String {
        switch self {
        case .githubSponsors: return "SupportGitHub"
        case .patreon: return "SupportPatreon"
        case .buyMeACoffee: return "SupportCoffee"
        }
    }
    var identifier: String {
        switch self {
        case .githubSponsors: return "support.github"
        case .patreon: return "support.patreon"
        case .buyMeACoffee: return "support.coffee"
        }
    }

    /// The button image at `height`, keeping its aspect ratio.
    func nsImage(height: CGFloat) -> NSImage {
        let image = (NSImage(named: imageName) ?? NSImage()).copy() as! NSImage
        let size = image.size
        if size.height > 0 { image.size = NSSize(width: size.width * height / size.height, height: height) }
        image.accessibilityDescription = label
        return image
    }
}

/// Settings → Support: the three buttons and the ways to reach the project.
struct SupportSettings: View {
    private static let reportProblem = URL(string: "https://github.com/dreamail-app/dreamail/issues/new?template=bug_report.yml")!
    private static let email = URL(string: "mailto:support@dreamail.app")!
    private static let website = URL(string: "https://dreamail.app/")!

    var body: some View {
        PaneScaffold(title: "Support",
                     subtitle: "DreaMail is free and open source, with no ads and no tracking.") {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    ForEach(SupportLink.allCases, id: \.self) { link in
                        Button { NSWorkspace.shared.open(link.url) } label: {
                            Image(nsImage: link.nsImage(height: 40))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(link.label)
                        .accessibilityIdentifier(link.identifier)
                    }
                }
                HStack {
                    Button("Report a problem") { NSWorkspace.shared.open(Self.reportProblem) }
                        .accessibilityIdentifier("support.report")
                        .accentTextTint()
                    Button("Write to us") { NSWorkspace.shared.open(Self.email) }
                        .accessibilityIdentifier("support.email")
                        .accentTextTint()
                    Button("dreamail.app") { NSWorkspace.shared.open(Self.website) }
                        .accessibilityIdentifier("support.website")
                        .accentTextTint()
                }
            }
            .padding(20)
        }
    }
}
