import Foundation
import Testing
@testable import AnyRouter

struct AgentPartsClientTests {
    private let tokens = FakeTokens("sk-ar-test")

    /// Answers with `reply` when the request is the expected one, and with 400 otherwise.
    private func client(
        _ method: String, _ path: String, query: [String] = [], body: String? = nil, reply: String
    ) -> AgentInstancesClient {
        let api = StubbedAPI { request in
            let sent = request.url?.query ?? ""
            let expected = body.flatMap { JSONValue.parse($0) }
            let isRight = request.httpMethod == method && request.url?.path == "/api/v1/agent/instances/a1/" + path
                && query.allSatisfy(sent.contains) && expected == JSONValue.parse(String(decoding: agentRequestBody(request), as: UTF8.self))
            return StubRegistry.Reply(status: isRight ? 200 : 400, body: Data(reply.utf8))
        }
        return AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" })
    }

    private let item = ##"{"id":"m1","scope":"user","kind":"fact","text":"Tea","source":"tidy","createdAt":1,"updatedAt":2,"deletedAt":null}"##
    private let schedule = ##"""
        {"id":"s1","title":"T","prompt":"P","rule":{"kind":"interval","minutes":90},"timezone":"UTC","enabled":true,
         "lastRunAt":null,"createdAt":1,"updatedAt":2,"deletedAt":null}
        """##
    private let run = ##"""
        {"id":"r1","agentId":"a1","trigger":"schedule","scheduleId":"s1","dueAt":5,"status":"running","modelRef":null,"deviceId":"d",
         "deviceName":"iPad","summary":null,"errorCode":null,"usage":{"input":1,"output":2,"costUsd":null},"toolCalls":3,
         "startedAt":1,"updatedAt":2,"endedAt":null}
        """##

    @Test func memoryIsReadWrittenAndDeleted() async throws {
        let list = client("GET", "memory", query: ["since=7", "limit=100", "cursor=c2"], reply: #"{"items":[\#(item)],"nextCursor":"c3"}"#)
        let page = try await list.memory(of: "a1", since: 7, cursor: "c2", tokens: tokens)
        #expect(page.nextCursor == "c3" && page.items.map(\.text) == ["Tea"] && page.items.first?.deletedAt == nil)
        let put = client(
            "PUT", "memory/m1", body: #"{"kind":"fact","scope":"user","source":"tidy","text":"Tea"}"#, reply: item)
        let body = AgentMemoryBody(scope: "user", kind: "fact", text: "Tea", source: "tidy")
        #expect(try await put.putMemory("m1", body, of: "a1", tokens: tokens).updatedAt == 2)
        try await client("DELETE", "memory/m1", reply: "").deleteMemory("m1", of: "a1", tokens: tokens)
    }

    @Test func aFullReadOfTheMemoryNamesNoTime() async throws {
        let api = StubbedAPI { [item] request in
            let isRight = request.url?.query?.contains("since") == false
            return StubRegistry.Reply(status: isRight ? 200 : 400, body: Data(#"{"items":[\#(item)],"nextCursor":null}"#.utf8))
        }
        let client = AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" })
        let page = try await client.memory(of: "a1", since: nil, cursor: nil, tokens: tokens)
        #expect(page.items.map(\.id) == ["m1"])
    }

    /// The exact answers of the server for a deleted item: nothing of what it was is left.
    @Test func whatIsLeftOfADeletedItemIsRead() async throws {
        let memory = ##"{"id":"m1","scope":"agent","kind":"","text":"","source":"user","createdAt":1,"updatedAt":9,"deletedAt":9}"##
        let items = try await client("GET", "memory", reply: #"{"items":[\#(memory)],"nextCursor":null}"#)
            .memory(of: "a1", since: 0, cursor: nil, tokens: tokens).items
        #expect(items.first?.deletedAt == 9 && items.first?.text == "")
        let schedule = ##"""
            {"id":"s1","title":"","prompt":"","rule":{"kind":"once","at":0},"timezone":"UTC","enabled":false,"lastRunAt":null,
             "createdAt":1,"updatedAt":9,"deletedAt":9}
            """##
        let schedules = try await client("GET", "schedules", reply: #"{"items":[\#(schedule)],"nextCursor":null}"#)
            .schedules(of: "a1", tokens: tokens).items
        #expect(schedules.first?.deletedAt == 9 && schedules.first?.enabled == false)
    }

    @Test func schedulesAreReadWrittenAndDeleted() async throws {
        let page = try await client("GET", "schedules", reply: #"{"items":[\#(schedule)],"nextCursor":null}"#)
            .schedules(of: "a1", tokens: tokens)
        let rule = JSONValue.object(["kind": .string("interval"), "minutes": .number(90)])
        #expect(page.items.first?.rule == rule && page.items.first?.enabled == true)
        let put = client(
            "PUT", "schedules/s1",
            body: #"{"title":"T","prompt":"P","rule":{"kind":"interval","minutes":90},"timezone":"UTC","enabled":true,"lastRunAt":9}"#,
            reply: schedule)
        let body = AgentScheduleBody(title: "T", prompt: "P", rule: rule, timezone: "UTC", enabled: true, lastRunAt: 9)
        #expect(try await put.putSchedule("s1", body, of: "a1", tokens: tokens).createdAt == 1)
        try await client("DELETE", "schedules/s1", reply: "").deleteSchedule("s1", of: "a1", tokens: tokens)
    }

    @Test func runsAreReadStartedAndChanged() async throws {
        let page = try await client("GET", "runs", query: ["limit=100"], reply: #"{"items":[\#(run)]}"#)
            .runs(of: "a1", cursor: nil, tokens: tokens)
        #expect(page.items.first?.usage == AgentRunUsage(input: 1, output: 2) && page.nextCursor == nil)
        let start = client(
            "POST", "runs", body: #"{"id":"r1","trigger":"schedule","scheduleId":"s1","dueAt":5}"#, reply: run)
        let started = try await start.startRun(
            AgentRunStart(id: "r1", trigger: "schedule", scheduleId: "s1", dueAt: 5), of: "a1", tokens: tokens)
        #expect(started.status == "running" && started.toolCalls == 3)
        let change = client(
            "PATCH", "runs/r1",
            body: #"{"status":"failed","errorCode":"offline","usage":{"input":1,"output":2,"costUsd":0.5},"toolCalls":3}"#, reply: run)
        let sent = AgentRunChange(
            status: "failed", errorCode: "offline", usage: AgentRunUsage(input: 1, output: 2, costUsd: 0.5), toolCalls: 3)
        #expect(try await change.changeRun("r1", sent, of: "a1", tokens: tokens).id == "r1")
    }

    /// An empty list deletes schedules on the device, so an answer that is not a list must not read as one.
    @Test func anAnswerWithoutItemsIsNotAnEmptyList() async {
        await #expect(throws: AnyRouterError.badResponse) {
            try await client("GET", "schedules", reply: "{}").schedules(of: "a1", tokens: tokens)
        }
    }

    @Test func aClaimedSlotHasItsOwnError() async {
        let api = StubbedAPI { _ in
            StubRegistry.Reply(status: 409, body: Data(##"{"error":{"code":"run_claimed","message":"Taken"}}"##.utf8))
        }
        let client = AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" })
        await #expect(throws: AgentRefused(code: .runClaimed, message: "Taken")) {
            try await client.startRun(AgentRunStart(id: "r1", trigger: "manual"), of: "a1", tokens: tokens)
        }
    }
}
