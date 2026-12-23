import SwiftUI

/// A glass button over the chat while a model downloads. The download is a background `URLSession`, so leaving
/// Local Models does not stop it. Tap opens Local Models again.
struct DownloadProgressBanner: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell

    private var banner: DownloadBanner? {
        DownloadBannerLogic.banner(app.hub.catalog.map {
            DownloadBannerLogic.Item(name: $0.descriptor.shortName, state: app.hub.downloadState(for: $0.id))
        })
    }

    var body: some View {
        if let banner {
            Button {
                shell.open(.hub, closeSidebar: true)
            } label: {
                // One line when it fits, else the detail under the title: at large text the title was cut to "Dow…".
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                        title(banner)
                        Spacer(minLength: 8)
                        detail(banner)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        title(banner)
                        detail(banner)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(.primary)
                .frame(minHeight: 30)
                .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.roundedRectangle(radius: ARTheme.radiusXL))
            .frame(minHeight: 44)
            // It sits in the top bar, so like the system's bars it stops growing; the chat under it keeps its room.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal)
            .padding(.bottom, 4)
            .accessibilityIdentifier("download.banner")
        }
    }

    private func title(_ banner: DownloadBanner) -> some View {
        Text(banner.title).font(.subheadline.weight(.semibold))
    }

    private func detail(_ banner: DownloadBanner) -> some View {
        Text(banner.detail).font(.subheadline).foregroundStyle(.secondary)
    }
}

struct UseAppWhileDownloading: View {
    @Environment(ShellModel.self) private var shell

    var body: some View {
        Button("Use the app") { shell.useTheApp() }
            .accessibilityIdentifier("download.use-app")
    }
}
