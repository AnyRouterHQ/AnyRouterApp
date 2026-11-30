import SwiftUI

/// A capsule over the chat while a model downloads. The download is a background `URLSession`, so leaving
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
        ZStack {
            if let banner {
                Button {
                    shell.open(.hub, closeSidebar: true)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                        Text(banner.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(banner.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal)
                .accessibilityIdentifier("download.banner")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.default, value: banner)
        .allowsHitTesting(banner != nil)
    }
}

/// Closes the sheets over the chat. The download keeps running.
struct UseAppWhileDownloading: View {
    @Environment(ShellModel.self) private var shell

    var body: some View {
        Button("Use the app") { shell.useTheApp() }
            .accessibilityIdentifier("download.use-app")
    }
}
