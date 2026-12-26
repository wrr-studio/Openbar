import { createServer } from "node:http";
import { readFileSync } from "node:fs";
createServer((ask, answer) => {
  answer.setHeader("content-type", "text/html; charset=utf-8");
  answer.end(readFileSync(new URL(ask.url.includes("after") ? "after.html" : "index.html", import.meta.url)));
}).listen(5173, "127.0.0.1");
