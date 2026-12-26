"""The model behind a real Claude Code in the check: python model.py <repo> <folder of pictures>.

"Start the page" runs the page's server and leaves it running. Words with a
picture are noted, picture and all, and answered with two pictures of the cart."""
import base64, json, pathlib, re, sys, time

repo, out = sys.argv[1], pathlib.Path(sys.argv[2])
sys.path.insert(0, repo + "/.github/agent-compat")
import mock_model as m

source = pathlib.Path(m.__file__).read_text(encoding="utf-8")
exec(compile(source.replace('"id": "msg_mock"', '"id": f"msg_{time.time_ns()}"'), m.__file__, "exec"), m.__dict__)
heard = out / "heard.jsonl"
seen = set()
SKIP = ("<system-reminder>", "<command-", "<local-command", "[Image: source")
MARKS = re.compile(r"\[Image #\d+\]\s*")


def last(body):
    """The person's last message: its words, its pictures, and the tools run since."""
    words, pictures, ran = "", [], 0
    for message in body.get("messages") or []:
        content = message.get("content")
        parts = [{"type": "text", "text": content}] if isinstance(content, str) else content or []
        if any(p.get("type") == "tool_result" for p in parts):
            ran += 1
            continue
        if message.get("role") != "user":
            continue
        texts = [p["text"] for p in parts if p.get("type") == "text" and not p["text"].startswith(SKIP)]
        images = [p for p in parts if p.get("type") == "image"]
        if texts or images:
            words, pictures, ran = MARKS.sub("", " ".join(texts)).strip(), images, 0
    return words, pictures, ran


def plan(body):
    tools = body.get("tools") or []
    bash = next((t for t in tools if t.get("name") == "Bash"), None)
    if not bash:
        return ("text", m.SIDE)
    words, pictures, ran = last(body)
    if "Start the page" in words:
        if ran:
            return ("text", "The cart page is up on localhost:5173.")
        return ("tool", "Bash", {"command": "node server.mjs", "description": "Start the page", "run_in_background": True})
    key = (words, len(pictures))
    if key not in seen:
        seen.add(key)
        names = []
        for picture in pictures:
            source = picture.get("source") or {}
            name = f"heard-{len(seen)}-{len(names) + 1}." + source.get("media_type", "image/png").split("/")[-1]
            (out / name).write_bytes(base64.b64decode(source.get("data") or ""))
            names.append(name)
        with heard.open("a", encoding="utf-8") as log:
            log.write(json.dumps({"words": words, "pictures": names}) + "\n")
    if not pictures:
        return ("text", "Which picture do you mean?")
    if not ran:
        time.sleep(1.2)
        return ("tool", "Bash", {"command": f'cp "{out.as_posix()}/cart-before.png" "{out.as_posix()}/cart-after.png" .',
                                 "description": "Take pictures of the cart"})
    time.sleep(0.8)
    return ("text", "The button has its padding back. The cart as it was is in cart-before.png, and as it is now in cart-after.png.")


m.plan = plan
print("the model listens", flush=True)
m.serve(18630, str(out / "model.jsonl")).serve_forever()
