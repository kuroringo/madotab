import SwiftUI

struct SupportLinksSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsLinkRow(
                title: "Support DockDoor",
                description: "Help keep the project going with a small donation",
                icon: "heart.fill",
                iconColor: .pink,
                destination: Links.donate
            )

            Divider().padding(.leading, 40)

            SettingsLinkRow(
                title: "View Source Code",
                description: "DockDoor is open source on GitHub",
                icon: "chevron.left.forwardslash.chevron.right",
                iconColor: .purple,
                destination: Links.repository
            )
        }
    }
}
