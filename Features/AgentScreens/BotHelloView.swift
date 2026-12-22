import SwiftUI

/// What the chat of a bot shows before its first message.
struct BotHelloView: View {
    let agentID: String
    @Environment(AppState.self) private var app

    var body: some View {
        if let agent = app.agents.agent(agentID) {
            ScrollView {
                VStack(spacing: 12) {
                    AgentFace(agent: agent, size: 96).accessibilityHidden(true)
                    Text(BotHelloLogic.greeting(name: agent.name)).font(.title2.bold())
                    if let task = BotHelloLogic.task(goal: agent.setup.goal) { Text(task) }
                    Text(BotHelloLogic.plan(app.agents.status(of: agent), now: .now)).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bot-hello")
            }
            .defaultScrollAnchor(.center)
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
