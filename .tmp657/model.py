"""The stand-in model inside the distribution: answers by the words of the last message."""
import json, re, sys
sys.path.insert(0, "/home/ada/rig")
import mock_model as m
def last(body):
    if isinstance(body.get("input"), list):
        for i in reversed(body["input"]):
            if i.get("type", "").endswith("_output"): return None
            if i.get("role") == "user":
                t = " ".join(c.get("text", "") for c in i.get("content", []) if isinstance(c, dict))
                if not t.startswith("<"): return t
        return ""
    tool, words = asked(body)
    return None if tool else words
def asked(body):
    """The tool of the last message's result, and the person's words before it."""
    tool, words = None, ""
    for msg in body.get("messages") or []:
        c = msg["content"] if isinstance(msg["content"], list) else [{"type": "text", "text": msg["content"]}]
        for x in c:
            if x.get("type") == "tool_use": tool = x["name"]
            if msg["role"] == "user" and x.get("type") == "text" and not x["text"].lstrip().startswith("<"): words, tool = x["text"], None
    return tool, words
TOOLS = {"currency": "AskUserQuestion", "gift cards": "ExitPlanMode"}
def plan(body):
    names = {t.get("name"): t for t in body.get("tools") or [] if isinstance(t, dict)}
    words = last(body)
    if not names: return ("text", "Shop checkout")
    open("/home/ada/rig/tools.txt", "a").write(repr((words, sorted(map(str, names)))) + "\n")
    if words is None and asked(body)[0] == "ToolSearch":
        words = asked(body)[1]; names = dict(names, AskUserQuestion=1, ExitPlanMode=1)
    tool, said = asked(body)
    if "gift cards" in said and "ExitPlanMode" in names:
        # Claude Code shows the plan's file, which its first refusal or its instructions name.
        path = re.search(r"/home/ada/\.claude/plans/[\w-]+\.md", json.dumps(body))
        used = [x["name"] for msg in body["messages"] if isinstance(msg["content"], list) for x in msg["content"] if x.get("type") == "tool_use"]
        if "Write" in used and "ExitPlanMode" in used[used.index("Write"):]: return ("text", "Done.")
        if path and tool != "Write":
            return ("tool", "Write", {"file_path": path[0], "content": "# Gift cards\n\n1. Add a `gift_cards` table\n2. Take the balance off at checkout\n3. Test a card that runs out\n"})
        return ("tool", "ExitPlanMode", {})
    for word, tool in TOOLS.items():
        if words and word in words and tool not in names and "ToolSearch" in names:
            return ("tool", "ToolSearch", {"query": "select:" + tool, "max_results": 1})
    if words is None: return ("text", "Done. All 12 checkout tests pass.")
    if "tests" in words:
        found = m.shell_tool(body["tools"])
        a = m.shell_arguments(found[1], "npm test -- checkout 2>&1 | tee test-output.txt")
        if "description" in a: a["description"] = "Run the checkout tests"
        if "justification" in a: a["justification"] = "Run the checkout tests"
        return ("tool", found[0], a)
    if "currency" in words and "AskUserQuestion" in json.dumps([m["content"] for m in body["messages"] if m["role"] == "assistant"]): return ("text", "Prices will use euros.")
    if "currency" in words and "AskUserQuestion" in names:
        return ("tool", "AskUserQuestion", {"questions": [{"question": "Which currency should prices use?", "header": "Currency", "multiSelect": False, "options": [{"label": "Euro", "description": "Shown as €12.00"}, {"label": "Dollar", "description": "Shown as $12.00"}]}]})
    return ("text", "Noted: " + words[:200])
m.plan = plan
m.serve(18710, "/home/ada/rig/model.jsonl").serve_forever()
