#!/usr/bin/env python3
"""Agent v2 K1 codemod (docs/research/agent-v2.md). Kept for the length of K1 so each wave can be rerun and reviewed.

Usage: scripts/k1-codemod.py <wave> [--check]
  k1a   ToolSpec.inputSchemaJSON (String) becomes schema (JSONSchema), everywhere it is declared, passed or read.
  k1a2  ChatDelta and StepEvent .usage(prompt:completion:) becomes .usage(Usage), where a usage is built. Matches
        (`case .usage(let prompt, let completion)`) mean something different at each site and are rewritten by hand.
  k1b3  ChatMessage becomes ModelMessage everywhere (K1b's last wave). No typealias is left; the parts it holds came in
        wave 1 and the run's rounds as parts in wave 2.
  k1c1  ModelDescriptor and CatalogEntry capabilities become ModelCapabilities: string literal lists after
        `capabilities:` or `capabilities ==`, and contains/insert/remove of a string. Declarations, the catalog's
        decoding and the tag helpers are rewritten by hand. ModelKind.classify keeps its [String].
  k1c2  ChatDelta becomes ModelPart, and .done(finishReason:) becomes .finish(reason:). A bare .done in a case
        pattern becomes .finish, except in the files of TraceStatus, whose .done is its own.
  k1c3a An engine's stream(model:messages:params:tools:) becomes model(for:).stream(ModelRequest), and the system
        prompt moves from GenerationParams into ModelPrompt. A test engine's stream becomes model(for:), which hands out
        a ScriptedModel running the same body. makeChatRequest, AnyRouterStep and ApplePrompt.build take a ModelPrompt.
        The engines, their callers in the app and the engines that resume or run subagents are rewritten by hand; the
        wave lists every site it leaves (a system prompt set apart from its call, engine(for:)) and exits 1.
  k1c3b ChatEngine becomes ModelProvider and EngineRegistry becomes ModelRegistry, no typealias. The files are moved
        by hand: Core/ModelRegistry.swift, Tests/Core/ModelRegistryTests.swift, and the protocol into
        Core/Agent/ModelContract.swift.
  k2a   Agent v2 K2a: one Agent runs every model's rounds. A StepFunction script becomes a one-round ChatModel
        (StepEvent is ModelPart, .proposed is .toolCall, .end(finishReason:) is .finish(reason:), step(rounds, toolsOn)
        is stream(request) reading request.runRounds and request.toolsOn). AgentLoop.stream(step:host:maxToolRounds:)
        becomes Agent(model:prompt:host:stops:).run(resuming:), and a model's stream(ModelRequest(... tools: host)) an
        Agent run. The engines, the app and the loop models that read request.tools are rewritten by hand; the wave
        lists what it leaves and exits 1.
--check only lists the files a wave would change.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDERS = ["App", "Core", "Design", "Engines", "Features", "Shared", "Controls", "Share", "Tests", "UITests"]
# Files whose schema code is rewritten by hand in the same wave.
# Readers that want the schema itself, not its text, are rewritten by hand after the script runs: AnyRouterEngine.wireTool,
# LocalToolFormat, AppleDynamicTool and PinnedTool.mcpTool.
K1A_BY_HAND = {"Core/Tools.swift"}

RAW = r'(?:#+"(?:[^"]|"(?!#))*"#+|"(?:[^"\\]|\\.)*")'   # a raw or plain one-line string literal


def k1a(text: str) -> str:
    # Declarations: a stored property or a protocol requirement typed String.
    text = re.sub(r'\bvar inputSchemaJSON: String\b', 'var schema: JSONSchema', text)
    # `let inputSchemaJSON = <literal>` in a tool, and `static let`.
    text = re.sub(r'\b(static )?let inputSchemaJSON = (' + RAW + ')', r'\1let schema: JSONSchema = \2', text)
    # One binding of a list: `let name = "x", inputSchemaJSON = "{}"`.
    text = re.sub(r', inputSchemaJSON = (' + RAW + ')', r', schema: JSONSchema = \1', text)
    # `let inputSchemaJSON = SomeLogic.constant` (a String constant kept as it is).
    text = re.sub(r'\b(static )?let inputSchemaJSON = ([A-Za-z_][\w.]*)', r'\1let schema = JSONSchema(parsing: \2)', text)
    # Argument labels. Order matters: the most specific value first.
    text = re.sub(r'\binputSchemaJSON: String\b', 'schema: JSONSchema', text)
    text = re.sub(r'\binputSchemaJSON: (' + RAW + ')', r'schema: \1', text)
    text = re.sub(r'\binputSchemaJSON: ([A-Za-z_][\w.]*)\.inputSchema\.jsonString\(\)', r'schema: JSONSchema(\1.inputSchema)', text)
    text = re.sub(r'\binputSchemaJSON: ([A-Za-z_][\w.]*)\.inputSchemaJSON\b', r'schema: \1.schema', text)
    text = re.sub(r'\binputSchemaJSON: inputSchemaJSON\b', 'schema: schema', text)
    text = re.sub(r'\binputSchemaJSON: ([A-Za-z_][\w.]*)', r'schema: JSONSchema(parsing: \1)', text)
    # Reads that want the text.
    text = re.sub(r'\.inputSchemaJSON\b', '.schema.json', text)
    return text


def k1a2(text: str) -> str:
    return re.sub(r'\.usage\(prompt: ([^,()]+), completion: ([^()]+?)\)', r'.usage(Usage(input: \1, output: \2))', text)


def k1b3(text: str) -> str:
    return re.sub(r'\bChatMessage\b', 'ModelMessage', text)


KNOWN = {"chat", "vision", "tools", "reasoning"}
# Not a list already wrapped, nor a Set<String> union.
LITERALS = re.compile(r'(?<!ModelCapabilities\()(?<!union\()\[\s*("[a-z_-]+"(?:\s*,\s*"[a-z_-]+")*)\s*\]')


def capability_list(match: re.Match) -> str:
    names = re.findall(r'"([a-z_-]+)"', match.group(1))
    if all(name in KNOWN for name in names):
        return "[" + ", ".join("." + name for name in names) + "]"
    return "ModelCapabilities([" + ", ".join(f'"{name}"' for name in names) + "])"


def k1c1(text: str) -> str:
    out = []
    for line in text.split("\n"):
        if "classify(" not in line:
            # Every string list after the label (both arms of a ternary too), and a comparison with one.
            # A label, a comparison, an assignment, the second argument of XCTAssertEqual, and the arguments of a
            # capabilities(...) helper.
            for anchor in ("capabilities: ", "capabilities == ", "capabilities = ", "capabilities, ", "capabilities(", "caps: "):
                start = line.find(anchor)
                if start >= 0 and "Set<String>" not in line and "[String]" not in line and "func " not in line:
                    head, tail = line[: start + len(anchor)], line[start + len(anchor):]
                    line = head + LITERALS.sub(capability_list, tail)
            line = re.sub(r'capabilities\.(contains|insert|remove)\("([a-z_-]+)"\)',
                          lambda m: f'capabilities.{m.group(1)}(.{m.group(2)})' if m.group(2) in KNOWN
                          else f'capabilities.{m.group(1)}(tag: "{m.group(2)}")', line)
        out.append(line)
    return "\n".join(out)


def k1c2(text: str) -> str:
    text = re.sub(r'\bChatDelta\b', 'ModelPart', text)
    text = text.replace("case done(finishReason: String?)", "case finish(reason: String?)")
    text = re.sub(r'\.done\(finishReason:', '.finish(reason:', text)
    return re.sub(r'((?:\bcase|,)\s*)\.done\b', r'\1.finish', text)


# --- k1c3a: ChatEngine.stream becomes ChatModel.stream(ModelRequest); the system prompt moves into ModelPrompt. ---

class Unparsed(Exception):
    pass


def _skip_string(text: str, i: int) -> int:
    """Index just past the string literal that starts at i (plain, raw #"..."#, or multi-line)."""
    hashes = 0
    while text[i] == "#":
        hashes += 1
        i += 1
    if text.startswith('"""', i):
        end = text.find('"""' + "#" * hashes, i + 3)
        if end < 0:
            raise Unparsed("unterminated multi-line string")
        return end + 3 + hashes
    i += 1
    while i < len(text):
        c = text[i]
        if c == "\\" and hashes == 0:
            i += 2
            continue
        if c == "\\" and text.startswith("#" * hashes, i + 1) and hashes:
            i += 1 + hashes
            continue
        if c == '"' and text.startswith("#" * hashes, i + 1):
            return i + 1 + hashes
        if c == "\n":
            raise Unparsed("newline in a one-line string")
        i += 1
    raise Unparsed("unterminated string")


def _match(text: str, i: int) -> int:
    """i is at an opening ( [ or {; returns the index of its partner. Strings and // comments are skipped."""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = []
    while i < len(text):
        c = text[i]
        if c == '"' or (c == "#" and re.match(r'#+"', text[i:])):
            i = _skip_string(text, i)
            continue
        if text.startswith("//", i):
            i = text.index("\n", i)
            continue
        if c in pairs:
            stack.append(pairs[c])
        elif c in ")]}":
            if not stack or stack.pop() != c:
                raise Unparsed("unbalanced " + c)
            if not stack:
                return i
        i += 1
    raise Unparsed("no closing bracket")


def _args(inner: str) -> list:
    """Top-level arguments of a call as (label, value) pairs; label is None for an unlabeled one."""
    out, depth, start, i = [], 0, 0, 0
    while i <= len(inner):
        if i == len(inner) or (inner[i] == "," and depth == 0):
            piece = inner[start:i].strip()
            if piece:
                m = re.match(r"([A-Za-z_]\w*)\s*:\s*(?!:)(.*)$", piece, re.S)
                out.append((m.group(1), m.group(2).strip()) if m and not piece.startswith("{") else (None, piece))
            start = i + 1
            i += 1
            continue
        c = inner[i]
        if c == '"' or (c == "#" and re.match(r'#+"', inner[i:])):
            i = _skip_string(inner, i)
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        i += 1
    return out


def _line(text: str, i: int) -> int:
    return text.count("\n", 0, i) + 1


def _system_split(params: str):
    """(system, params) for a params expression: GenerationParams(systemPrompt: X, ...) gives up its systemPrompt."""
    m = re.match(r"GenerationParams\((.*)\)$", params, re.S)
    if not m:
        return None, params
    args = _args(m.group(1))
    system = next((v for k, v in args if k == "systemPrompt"), None)
    rest = [(k, v) for k, v in args if k != "systemPrompt"]
    return system, "GenerationParams(" + ", ".join(f"{k}: {v}" for k, v in rest) + ")"


def _prompt(messages: str, system) -> str:
    if messages == "request.prompt.messages" and system is None:
        return "request.prompt"
    return f"ModelPrompt(system: {system}, messages: {messages})" if system else f"ModelPrompt(messages: {messages})"


def _request(args: dict) -> str:
    system, params = _system_split(args.get("params", "GenerationParams()"))
    tools = args.get("tools", "nil")
    resume = args.get("resuming", "nil")
    if args["messages"] == "request.prompt.messages" and params == "request.settings" and system is None \
            and resume == "nil" and tools in ("nil", "request.tools"):
        return "request" if tools == "request.tools" else "ModelRequest(prompt: request.prompt, settings: request.settings)"
    fields = ["prompt: " + _prompt(args["messages"], system)]
    if tools != "nil":
        fields.append("tools: " + tools)
    if params != "GenerationParams()":
        fields.append("settings: " + params)
    if resume != "nil":
        fields.append("resume: " + resume)
    return "ModelRequest(" + ", ".join(fields) + ")"


def _calls(text: str, path: str, problems: list) -> str:
    """Every `.stream(model:, messages:, params:[, tools:][, resuming:])` call asks the model for the descriptor."""
    out, pos = [], 0
    for m in re.finditer(r"\.stream\(\s*model:", text):
        if m.start() < pos:
            continue
        open_at = m.start() + len(".stream")
        try:
            close = _match(text, open_at)
            args = dict(_args(text[open_at + 1:close]))
        except Unparsed as e:
            problems.append(f"{path}:{_line(text, m.start())}: {e}")
            continue
        if set(args) - {"model", "messages", "params", "tools", "resuming"} or "messages" not in args:
            problems.append(f"{path}:{_line(text, m.start())}: unexpected stream arguments {sorted(args)}")
            continue
        head = text[pos:m.start()]
        receiver = re.search(r"\.engine\(for: " + re.escape(args["model"]) + r"\)$", head)
        if receiver:
            head = head[:receiver.start()]
        out.append(head + f".model(for: {args['model']}).stream({_request(args)})")
        pos = close + 1
    out.append(text[pos:])
    return "".join(out)


def _labelled(text: str, name: str, rewrite, path: str, problems: list) -> str:
    """Rewrites each call of `name(` whose arguments `rewrite` takes; it returns None to leave one as it is."""
    out, pos = [], 0
    for m in re.finditer(re.escape(name) + r"\(", text):
        if m.start() < pos:
            continue
        open_at = m.end() - 1
        try:
            close = _match(text, open_at)
            args = _args(text[open_at + 1:close])
        except Unparsed as e:
            problems.append(f"{path}:{_line(text, m.start())}: {e}")
            continue
        new = rewrite(args)
        if new is None:
            continue
        out.append(text[pos:m.start()] + name + "(" + new + ")")
        pos = close + 1
    out.append(text[pos:])
    return "".join(out)


def _prompted(args: list):
    """messages: X, params: P  ->  prompt: ModelPrompt(...), params: P (makeChatRequest, AnyRouterStep)."""
    keys = [k for k, _ in args]
    if "messages" not in keys or "params" not in keys:
        return None
    values = dict(args)
    system, params = _system_split(values["params"])
    out = []
    for k, v in args:
        if k == "messages":
            out.append("prompt: " + _prompt(v, system))
        elif k == "params":
            out.append("params: " + params)
        else:
            out.append(f"{k}: {v}" if k else v)
    return ", ".join(out)


def _apple_build(args: list):
    values = dict(args)
    if set(values) != {"messages", "params"}:
        return None
    system, params = _system_split(values["params"])
    if params != "GenerationParams()":
        return None
    return _prompt(values["messages"], system)


STREAM_DECL = re.compile(
    r"\n([ \t]*)(?:(?:private|fileprivate) )?func stream\(model: ModelDescriptor, messages: \[ModelMessage\], params: GenerationParams"
    r"(?P<tools>, tools: \(any ToolHost\)\?)?(?P<resume>, resuming: AgentResume\?)?\)\s*->\s*AsyncThrowingStream<ModelPart, Error>\s*\{")


def _body_names(body: str, tools: bool) -> str:
    """A stream body as the closure of a ScriptedModel: its arguments are read from the request."""
    body = re.sub(r"\bparams\.systemPrompt\b", "request.prompt.system", body)
    names = {"messages": "request.prompt.messages", "params": "request.settings"}
    if tools:
        names["tools"] = "request.tools"
    for old, new in names.items():
        body = re.sub(r"(?<![.\w])" + old + r"\b(?!\s*:(?!:))", new, body)
    return body


def _decls(text: str, path: str, problems: list) -> str:
    """A test engine's stream becomes `model(for:)`, which hands out a ScriptedModel running the same body."""
    found = []
    for m in STREAM_DECL.finditer(text):
        open_at = m.end() - 1
        try:
            close = _match(text, open_at)
        except Unparsed as e:
            problems.append(f"{path}:{_line(text, m.start())}: {e}")
            return text
        body = text[open_at + 1:close]
        forward = re.fullmatch(r"\s*(?:return )?stream\(model: model, messages: messages, params: params(, tools: (nil|tools))?(, resuming: nil)?\)\s*", body)
        found.append((m, close, body, bool(forward)))
    if not found:
        return text
    if any(m.group("resume") for m, _, _, _ in found):
        problems.append(f"{path}: an engine with resuming: is by hand")
        return text
    out, pos = [], 0
    for m, close, body, forward in found:
        indent = m.group(1)
        start = m.start()
        # A forwarder goes, with the blank line or doc comment above it.
        if forward:
            head = text[pos:start]
            out.append(re.sub(r"(\n[ \t]*///[^\n]*)*$", "", head))
            pos = close + 1
            # and the end of its last line, so one blank line stays between its neighbours
            if text.startswith("\n", pos):
                pos += 1
            continue
        lines = _body_names(body, bool(m.group("tools"))).split("\n")
        shifted = "\n".join(("    " + line) if line.strip() else line for line in lines)
        out.append(text[pos:start])
        out.append(f"\n{indent}func model(for model: ModelDescriptor) -> any ChatModel {{\n"
                   f"{indent}    ScriptedModel(model) {{ request in{shifted.rstrip()}\n{indent}    }}\n{indent}}}")
        pos = close + 1
    out.append(text[pos:])
    primaries = [f for f in found if not f[3]]
    if len(primaries) != 1:
        problems.append(f"{path}: {len(primaries)} stream bodies that are not forwarders; one per engine is expected")
    return "".join(out)


K1C3A_PROBLEMS = []


def k1c3a(text: str, path: str = "") -> str:
    problems = K1C3A_PROBLEMS
    if path.startswith("Tests/") or path.startswith("UITests/"):
        text = _decls(text, path, problems)
    text = _calls(text, path, problems)
    text = _labelled(text, "makeChatRequest", _prompted, path, problems)
    text = _labelled(text, "AnyRouterStep", _prompted, path, problems)
    text = _labelled(text, "ApplePrompt.build", _apple_build, path, problems)
    for m in re.finditer(r"\b(?:params|generationParams|p)\.systemPrompt\b|GenerationParams\([^)]*systemPrompt|\bengine\(for:|\bResumableEngine\b|\bSubagentEngine\b|childStep\(model:", text):
        problems.append(f"{path}:{_line(text, m.start())}: by hand: {m.group(0)}")
    return text



def k1c3b(text: str) -> str:
    text = re.sub(r"\bChatEngine\b", "ModelProvider", text)
    text = re.sub(r"\bEngineRegistryTests\b", "ModelRegistryTests", text)
    return re.sub(r"\bEngineRegistry\b", "ModelRegistry", text)


# TraceStatus has a .done of its own.
K1C2_BY_HAND = {
    "Features/Memory/MemoryUpdateRow.swift", "Features/Chat/TraceRow.swift", "Features/Chat/SubagentLogic.swift",
    "Features/Chat/ToolChainView.swift", "Features/Skills/SkillProposalRow.swift", "Features/Chat/TraceStatus.swift",
    "Features/Chat/ToolRowLogic.swift", "Features/Chat/ToolChain.swift", "Tests/Features/ToolChainTests.swift",
}

# ModelKind.classify reads the API's own [String] of tags.
K1C1_BY_HAND = {"Engines/AnyRouter/ModelKind.swift"}

# Engines whose models can go on from a saved run or run a subagent, and files whose system prompt is set apart from
# the call that sends it.
K1C3A_BY_HAND = {
    "Tests/Features/AgentResumeChatTests.swift", "Tests/Features/SubagentChatTests.swift",
}

K2A_PROBLEMS = []


def _receiver_start(text: str, end: int) -> int:
    """Start of the expression that ends at end: names, dots and calls, as in engine.model(for: model)."""
    i = end
    while i > 0:
        c = text[i - 1]
        if c == ")":
            depth, j = 0, i - 1
            while j >= 0:
                depth += {")": 1, "(": -1}.get(text[j], 0)
                if depth == 0:
                    break
                j -= 1
            i = j
        elif c.isalnum() or c in "_.":
            i -= 1
        else:
            break
    return i


def _k2a_loops(text: str, rewrite) -> str:
    """Rewrites each AgentLoop.stream(...) call; rewrite gets its args and line and returns the new text or None."""
    out, pos = [], 0
    for m in re.finditer(r"\bAgentLoop\.stream\(", text):
        close = _match(text, m.end() - 1)
        new = rewrite(dict(_args(text[m.end():close])), _line(text, m.start()))
        if new is not None:
            out.append(text[pos:m.start()] + new)
            pos = close + 1
    return "".join(out) + text[pos:]


def k2a(text: str, path: str = "") -> str:
    text = re.sub(r"\bStepEvent\b", "ModelPart", text)
    text = re.sub(r"\bStepFunction\b", "ChatModel", text)
    text = re.sub(r"\.end\(finishReason: ", ".finish(reason: ", text)
    text = re.sub(r"\.proposed\(", ".toolCall(", text)
    text = re.sub(r"\bAgentLoop\.(repeatedFailureText|continuationText)\b", r"Agent.\1", text)
    text = re.sub(r"\bAgentLoop\.recitesFromRound\b", "ChatStepPreparer.recitesFromRound", text)
    text = re.sub(r"\bLocalToolStep\.", "LocalToolModel.", text)
    text = re.sub(r"\n[ \t]*func tokens\(_ rounds: \[AgentRound\], toolsOn: Bool\) -> Int \{ 0 \}\n(\s*\n)?", "\n", text)
    text = re.sub(r"\blet budget: RunBudgetLogic\.Budget\? = nil\b", "let descriptor = testModel()", text)

    # A script's round reads its rounds and tool choice from the request.
    decl = "func step(_ rounds: [AgentRound], toolsOn: Bool) -> AsyncThrowingStream<ModelPart, Error> {"
    while decl in text:
        at = text.index(decl)
        brace = at + len(decl) - 1
        body = text[brace + 1:_match(text, brace)]
        indent = re.search(r"[ \t]*$", text[:at]).group(0) + "    "
        reads = [f"{indent}let rounds = request.runRounds\n"] if re.search(r"\brounds\b", body) else []
        reads += [f"{indent}let toolsOn = request.toolsOn\n"] if re.search(r"\btoolsOn\b", body) else []
        new = "func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {\n" + "".join(reads)
        text = text[:at] + new + text[brace + 2:]

    def loop(args, line):
        if args.get("host") == "request.tools":
            K2A_PROBLEMS.append(f"{path}:{line}: a loop model's own AgentLoop")
            return None
        stops = [f".steps({args['maxToolRounds']})", ".repeatedCall"]
        if "tokenBudget" in args:
            stops.append(f".tokenBudget({args['tokenBudget']})")
        agent = f"Agent(model: {args['step']}, prompt: ModelPrompt(messages: []), host: {args['host']}, stops: [{', '.join(stops)}])"
        return agent + (f".run(resuming: {args['resume']})" if "resume" in args else ".run()")

    def run(receiver, args, line):
        if not receiver or "tools" not in args:
            return None
        if args["tools"] == "request.tools":
            K2A_PROBLEMS.append(f"{path}:{line}: a loop model passes its request on")
            return None
        settings = f", settings: {args['settings']}" if "settings" in args else ""
        agent = f"Agent(model: {receiver}, prompt: {args['prompt']}, host: {args['tools']}{settings})"
        return agent + (f".run(resuming: {args['resume']})" if "resume" in args else ".run()")

    text = _k2a_loops(text, loop)
    # A model's whole reply with tools is an Agent run. Last first, so earlier offsets hold.
    for m in reversed(list(re.finditer(r"\.stream\(ModelRequest\(", text))):
        inner_open = m.end() - 1
        close = _match(text, m.start() + len(".stream"))
        if _match(text, inner_open) != close - 1:
            continue
        start = _receiver_start(text, m.start())
        new = run(text[start:m.start()], dict(_args(text[inner_open + 1:close - 1])), _line(text, m.start()))
        if new is not None:
            text = text[:start] + new + text[close + 1:]
    for m in re.finditer(r"\bAgentLoop\b|\bResumableModel\b|\bSubagentModel\b|\bAnyRouterStep\b|\bchildStep\(|request\.resume\b", text):
        K2A_PROBLEMS.append(f"{path}:{_line(text, m.start())}: {m.group(0)}")
    return text


WAVES = {"k1a": (k1a, K1A_BY_HAND), "k1a2": (k1a2, set()), "k1b3": (k1b3, set()), "k1c1": (k1c1, K1C1_BY_HAND),
         "k1c2": (k1c2, K1C2_BY_HAND), "k1c3a": (k1c3a, K1C3A_BY_HAND),
         "k1c3b": (k1c3b, set()), "k2a": (k2a, set())}


def main() -> int:
    if len(sys.argv) < 2 or sys.argv[1] not in WAVES:
        print(__doc__)
        return 2
    transform, by_hand = WAVES[sys.argv[1]]
    check = "--check" in sys.argv
    changed = []
    for folder in FOLDERS:
        for path in sorted((ROOT / folder).rglob("*.swift")) if (ROOT / folder).exists() else []:
            rel = str(path.relative_to(ROOT))
            if rel in by_hand:
                continue
            old = path.read_text(encoding="utf-8")
            new = transform(old, rel) if transform in (k1c3a, k2a) else transform(old)
            if new != old:
                changed.append(rel)
                if not check:
                    path.write_text(new, encoding="utf-8")
    print("\n".join(changed))
    print(f"{len(changed)} files {'would change' if check else 'changed'}", file=sys.stderr)
    for problem in K1C3A_PROBLEMS + K2A_PROBLEMS:
        print("by hand: " + problem, file=sys.stderr)
    return 1 if K1C3A_PROBLEMS or K2A_PROBLEMS else 0


if __name__ == "__main__":
    sys.exit(main())