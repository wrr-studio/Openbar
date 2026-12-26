import { createServer } from "node:http";
import { readFileSync } from "node:fs";
// Like a dev server, it keeps a line open to the page to reload it by.
createServer((ask, answer) => {
  if (ask.url === "/live") {
    answer.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store" });
    answer.write(": here\n\n");
    return;
  }
  answer.setHeader("content-type", "text/html; charset=utf-8");
  const page = readFileSync(new URL(ask.url.includes("after") ? "after.html" : "index.html", import.meta.url), "utf8");
  answer.end(page + '<script>new EventSource("/live")</script>');
}).listen(5173, "127.0.0.1");
