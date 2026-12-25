import SwiftUI
import UIKit

/// Press and hold the Bots tab for the quick list of bots, then slide to one and let go. A tap still opens the tab.
struct BotsTabMenuHost: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @State private var failure: String?

    var body: some View {
        BotsTabMenu(
            entries: app.agents.quickList,
            open: { shell.openChat(of: $0, in: app, failure: $failure) },
            create: { shell.requestNewBot() })
            .allowsHitTesting(false)
            .failureAlert($failure)
    }
}

/// SwiftUI has no menu for one tab (`contextMenu` of a `Tab` is for sidebars), so this adds the stock context menu to the
/// system's own tab bar and answers only over the Bots item. It does nothing when it finds no bar or no item.
private struct BotsTabMenu: UIViewRepresentable {
    let entries: [BotQuickListLogic.Entry]
    let open: (String) -> Void
    let create: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Finder { Finder(coordinator: context.coordinator) }

    func updateUIView(_ view: Finder, context: Context) {
        context.coordinator.menu = self
        view.attachSoon()
    }

    /// A view with no look and no touches that knows its window.
    final class Finder: UIView {
        private let coordinator: Coordinator

        init(coordinator: Coordinator) {
            self.coordinator = coordinator
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachSoon()
        }

        /// The bar can be built after this view in the same pass.
        func attachSoon() {
            Task { @MainActor [weak self] in
                guard let self, let root = self.window?.rootViewController, let bar = Self.tabBar(in: root) else { return }
                coordinator.attach(to: bar)
            }
        }

        private static func tabBar(in controller: UIViewController) -> UITabBar? {
            if let tabs = controller as? UITabBarController { return tabs.tabBar }
            for child in controller.children {
                if let bar = tabBar(in: child) { return bar }
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var menu: BotsTabMenu?
        private weak var bar: UITabBar?
        private lazy var interaction = UIContextMenuInteraction(delegate: self)

        func attach(to tabBar: UITabBar) {
            if bar !== tabBar {
                bar?.removeInteraction(interaction)
                tabBar.addInteraction(interaction)
                bar = tabBar
            }
            // VoiceOver cannot slide over a menu it has not opened: the same list as actions of the tab.
            item(in: tabBar)?.accessibilityCustomActions = actions
        }

        private func item(in tabBar: UITabBar) -> UITabBarItem? {
            tabBar.items?.first { $0.title == RootTab.bots.title }
        }

        private func itemFrame(in tabBar: UITabBar) -> CGRect? {
            item(in: tabBar)?.frame(in: tabBar)
        }

        private var actions: [UIAccessibilityCustomAction] {
            guard let menu else { return [] }
            var result = menu.entries.map { entry in
                UIAccessibilityCustomAction(name: entry.name) { _ in
                    menu.open(entry.id)
                    return true
                }
            }
            result.append(UIAccessibilityCustomAction(name: "New Bot") { _ in
                menu.create()
                return true
            })
            return result
        }

        private func list(_ menu: BotsTabMenu) -> UIMenu {
            let symbol = UIImage(systemName: RootTab.bots.systemImage)
            let bots = menu.entries.map { entry in
                UIAction(title: entry.name, subtitle: entry.note, image: symbol) { _ in menu.open(entry.id) }
            }
            let new = UIAction(title: "New Bot", image: UIImage(systemName: "plus")) { _ in menu.create() }
            return UIMenu(children: [UIMenu(options: .displayInline, children: bots), new])
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard let bar, let menu, itemFrame(in: bar)?.contains(location) == true else { return nil }
            let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                self?.list(menu)
            }
            // The first of the list, a bot that needs the user, is nearest the finger.
            configuration.preferredMenuElementOrder = .priority
            return configuration
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
            highlightPreviewForItemWithIdentifier identifier: any NSCopying
        ) -> UITargetedPreview? {
            preview
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
            dismissalPreviewForItemWithIdentifier identifier: any NSCopying
        ) -> UITargetedPreview? {
            preview
        }

        /// Without one the whole tab bar lifts. An empty view over the item leaves the bar as it is.
        private var preview: UITargetedPreview? {
            // A preview target outside a window raises, and a pick hides the bar.
            guard let bar, bar.window != nil, let frame = itemFrame(in: bar) else { return nil }
            let empty = UIView(frame: CGRect(origin: .zero, size: frame.size))
            empty.backgroundColor = .clear
            let parameters = UIPreviewParameters()
            parameters.backgroundColor = .clear
            parameters.shadowPath = UIBezierPath()
            let target = UIPreviewTarget(container: bar, center: CGPoint(x: frame.midX, y: frame.midY))
            return UITargetedPreview(view: empty, parameters: parameters, target: target)
        }
    }
}
