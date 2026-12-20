// delta-agent — relay + remote MCP server for FreeMilk
//
// One Durable Object ("Room") keeps the shared message log:
//   - DeltaAgent.lua (in-game console, running in Delta) polls /game/poll
//   - FreeMilk (remote MCP client) calls /mcp and gets tools:
//       delta_chat, delta_read, delta_status, game_scan, game_look, game_test
//
// Routes
//   POST /mcp                 MCP JSON-RPC (Streamable HTTP)
//   GET  /game/poll?since=N   console poll -> { seq, items[] }   (chat + tasks)
//   POST /game/say            console text: {"text":"..."}
//   POST /game/result         task result: {"id","ok","output"}
//   GET  /status              online flag + queue summary
//
// Optional shared secret: Worker var/secret AGENT_KEY. When set, every
// request needs ?k=<key>, "x-agent-key: <key>" or "Authorization: Bearer <key>".
//
// Direct model chat (the in-game model picker): POST /game/llm streams a reply
// from WaveSpeedAI's OpenAI-compatible LLM API (https://llm.wavespeed.ai/v1),
// using the WAVESPEED_API_KEY var/secret. The model list comes live from
// GET https://llm.wavespeed.ai/v1/models (no key needed) and is cached for 10
// minutes. Without the key, Agent mode (the FreeMilk chat) still works.

const DEFAULT_WAIT_MS = 20000;
const MAX_WAIT_MS = 25000;
const MAX_EVENTS = 200;
const MAX_OUTBOX = 100;
const MAX_TASKS = 60;
const ONLINE_WINDOW_MS = 8000;

// Models the in-game console can pick from. "agent" is the FreeMilk chat (this
// relay); everything else is a WaveSpeedAI LLM model (provider-prefixed id).
const AGENT_MODEL = { id: "agent", label: "Agent", note: "FreeMilk chat (this one)" };
const WAVESPEED_LLM = "https://llm.wavespeed.ai/v1/chat/completions";
const WAVESPEED_MODELS = "https://llm.wavespeed.ai/v1/models";
const MODELS_TTL_MS = 10 * 60 * 1000;

const LLM_SYSTEM =
  "You are the in-game chat assistant inside the player's Roblox game, reached through the delta-agent console in Delta. The console is a small window on a phone: keep answers short and practical, plain text only. If you mention running something, say what you expect.";

const LLM_MAX_MESSAGES = 24;
const LLM_MAX_CHARS = 16000;
const LLM_MAX_REPLY_CHARS = 20000;
const LLM_MAX_TOKENS = 4096;

function trimHistory(history) {
  const trimmed = history.slice();
  while (trimmed.length > LLM_MAX_MESSAGES) trimmed.shift();
  while (trimmed.length > 2 && JSON.stringify(trimmed).length > LLM_MAX_CHARS) trimmed.shift();
  while (trimmed.length > 0 && trimmed[0].role !== "user") trimmed.shift();
  return trimmed;
}

function fmtPrice(perMillion) {
  if (!(perMillion > 0)) return "";
  if (perMillion >= 10) return "$" + Math.round(perMillion);
  if (perMillion >= 1) return "$" + perMillion.toFixed(1).replace(/\.0$/, "");
  return "$" + perMillion.toFixed(2).replace(/0+$/, "").replace(/\.$/, "");
}

function describeWaveModel(model) {
  const id = String((model && model.id) || "");
  const slash = id.indexOf("/");
  const provider = slash === -1 ? "" : id.slice(0, slash);
  const bits = [];
  if (provider) bits.push(provider);
  const context = num(model && model.max_context_tokens, 0);
  if (context >= 1000000) bits.push(Math.round(context / 100000) / 10 + "M ctx");
  else if (context >= 1000) bits.push(Math.round(context / 1000) + "K ctx");
  const input = num(model && model.pricing && model.pricing.input_price, 0) * 1000000;
  const output = num(model && model.pricing && model.pricing.output_price, 0) * 1000000;
  const inputText = fmtPrice(input);
  const outputText = fmtPrice(output);
  if (inputText) bits.push(inputText + "/M in");
  if (outputText) bits.push(outputText + "/M out");
  return bits.join(" · ");
}

function waveModelEntry(model) {
  const id = String((model && model.id) || "");
  const slash = id.indexOf("/");
  const label = slash === -1 ? id : id.slice(slash + 1);
  return { id, label, note: describeWaveModel(model) };
}

// Reads the WaveSpeedAI SSE stream: "data: {...}" lines, ignoring ": ..." keepalive
// comments. After HTTP 200 the service reports failures in the body (chunk.error,
// or a choice with error / finish_reason "error"), so those are checked too.
async function waveStream(apiKey, modelId, messages, onDelta) {
  const response = await fetch(WAVESPEED_LLM, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer " + apiKey,
    },
    body: JSON.stringify({
      model: modelId,
      messages,
      stream: true,
      max_tokens: LLM_MAX_TOKENS,
    }),
  });
  if (!response.ok) {
    const detail = await response.text().catch(() => "");
    throw new Error("WaveSpeedAI HTTP " + response.status + (detail ? ": " + detail.slice(0, 200) : ""));
  }
  if (!response.body) throw new Error("WaveSpeedAI sent no body");

  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let text = "";
  let failure = null;

  const handleLine = (line) => {
    if (!line || line.startsWith(":")) return;
    if (!line.startsWith("data:")) return;
    const payload = line.slice(5).trim();
    if (!payload || payload === "[DONE]") return;
    let chunk;
    try {
      chunk = JSON.parse(payload);
    } catch (_) {
      return;
    }
    if (chunk && chunk.error) {
      failure = String(chunk.error.message || JSON.stringify(chunk.error)).slice(0, 300);
      return;
    }
    const choices = Array.isArray(chunk && chunk.choices) ? chunk.choices : [];
    for (const choice of choices) {
      if (!choice) continue;
      if (choice.error) failure = String(choice.error.message || choice.error).slice(0, 300);
      if (choice.finish_reason === "error" && !failure) failure = "generation failed";
      const delta = choice.delta && choice.delta.content;
      if (typeof delta === "string" && delta) {
        text += delta;
        onDelta(delta);
      }
    }
  };

  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    let index;
    while ((index = buffer.indexOf("\n")) !== -1) {
      const line = buffer.slice(0, index).replace(/\r$/, "");
      buffer = buffer.slice(index + 1);
      handleLine(line);
    }
  }
  if (buffer.trim()) handleLine(buffer.trim());
  if (failure) throw new Error(failure);
  return text;
}

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

function json(value, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS },
  });
}

function num(value, fallback) {
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function clamp(value, min, max, fallback) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return fallback;
  return Math.min(Math.max(parsed, min), max);
}

async function sleep(ms) {
  if (typeof scheduler !== "undefined" && scheduler && typeof scheduler.wait === "function") {
    try {
      await scheduler.wait(ms);
      return;
    } catch (_) {
      // fall through to setTimeout
    }
  }
  await new Promise((resolve) => setTimeout(resolve, ms));
}

async function readJson(request) {
  try {
    const body = await request.json();
    return body && typeof body === "object" ? body : {};
  } catch (_) {
    return {};
  }
}

function authorized(request, env) {
  const key = String(env.AGENT_KEY || "");
  if (!key) return true;
  const url = new URL(request.url);
  if (url.searchParams.get("k") === key) return true;
  if (request.headers.get("x-agent-key") === key) return true;
  if (request.headers.get("authorization") === "Bearer " + key) return true;
  return false;
}

function roomStub(env) {
  return env.ROOM.get(env.ROOM.idFromName("main"));
}

// ---------------------------------------------------------------------------
// Worker entry
// ---------------------------------------------------------------------------

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS });
    }
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (path === "/") {
      return json({ ok: true, service: "delta-agent", mcp: "/mcp" });
    }

    if (!authorized(request, env)) {
      return json({ error: "unauthorized" }, 401);
    }

    if (path === "/mcp") return handleMcp(request, env);

    if (
      path === "/status" ||
      path === "/enqueue" ||
      path === "/events" ||
      path === "/task" ||
      path.startsWith("/game/")
    ) {
      return roomStub(env).fetch(request);
    }

    return json({ error: "not_found" }, 404);
  },
};

// ---------------------------------------------------------------------------
// Durable Object: the shared room
// ---------------------------------------------------------------------------

export class Room {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.data = { seq: 0, events: [], outbox: [], tasks: {}, lastPoll: 0 };
    this.ready = this.state.blockConcurrencyWhile(async () => {
      const stored = await this.state.storage.get("data");
      const data = stored && typeof stored === "object" ? stored : {};
      this.data = {
        seq: num(data.seq, 0),
        events: Array.isArray(data.events) ? data.events : [],
        outbox: Array.isArray(data.outbox) ? data.outbox : [],
        tasks: data.tasks && typeof data.tasks === "object" ? data.tasks : {},
        chats: data.chats && typeof data.chats === "object" ? data.chats : {},
        models: Array.isArray(data.models) ? data.models : [],
        modelsAt: num(data.modelsAt, 0),
        lastPoll: num(data.lastPoll, 0),
      };
    });
  }

  persist() {
    this.state.storage.put("data", this.data).catch(() => {});
  }

  nextSeq() {
    this.data.seq += 1;
    return this.data.seq;
  }

  pushEvent(event) {
    const entry = { seq: this.nextSeq(), at: Date.now(), ...event };
    this.data.events.push(entry);
    if (this.data.events.length > MAX_EVENTS) {
      this.data.events.splice(0, this.data.events.length - MAX_EVENTS);
    }
    return entry;
  }

  pushOutbox(item) {
    const entry = { seq: this.nextSeq(), at: Date.now(), item };
    this.data.outbox.push(entry);
    if (this.data.outbox.length > MAX_OUTBOX) {
      this.data.outbox.splice(0, this.data.outbox.length - MAX_OUTBOX);
    }
    return entry;
  }

  async fetch(request) {
    await this.ready;
    const url = new URL(request.url);
    const path = url.pathname;
    try {
      if (path === "/game/config") return this.gameConfig();
      if (path === "/game/poll") return this.gamePoll(url);
      if (path === "/game/say") return this.gameSay(request);
      if (path === "/game/llm") return this.llmChat(request);
      if (path === "/game/llm/reset") return this.llmReset(request);
      if (path === "/game/result") return this.gameResult(request);
      if (path === "/enqueue") return this.enqueue(request);
      if (path === "/events") return this.events(url);
      if (path === "/task") return this.task(request);
      if (path === "/status") return this.status();
      return json({ error: "not_found" }, 404);
    } catch (error) {
      return json({ error: String((error && error.message) || error) }, 500);
    }
  }

  async gamePoll(url) {
    const since = num(url.searchParams.get("since"), 0);
    this.data.lastPoll = Date.now();
    this.persist();
    const items = this.data.outbox
      .filter((entry) => entry.seq > since)
      .map((entry) => ({ seq: entry.seq, ...entry.item }));
    return json({ seq: this.data.seq, items });
  }

  async gameSay(request) {
    const body = await readJson(request);
    const text = String((body && body.text) || "").trim().slice(0, 4000);
    if (!text) return json({ ok: false, error: "empty_text" }, 400);
    this.data.lastPoll = Date.now();
    const entry = this.pushEvent({ kind: "user", text });
    this.persist();
    return json({ ok: true, seq: entry.seq });
  }

  async gameConfig() {
    return json({
      models: [AGENT_MODEL, ...(await this.waveModels())],
      llm: Boolean(this.env.WAVESPEED_API_KEY),
      seq: this.data.seq,
    });
  }

  // The WaveSpeedAI model catalog (no key needed to list; with the key it lists
  // what the key can use). Cached in the room for MODELS_TTL_MS.
  async waveModels() {
    const now = Date.now();
    const cached = Array.isArray(this.data.models) ? this.data.models : [];
    if (cached.length > 0 && now - num(this.data.modelsAt, 0) < MODELS_TTL_MS) return cached;
    try {
      const headers = {};
      const key = String(this.env.WAVESPEED_API_KEY || "");
      if (key) headers.Authorization = "Bearer " + key;
      const response = await fetch(WAVESPEED_MODELS, { headers });
      if (!response.ok) throw new Error("HTTP " + response.status);
      const payload = await response.json();
      const list = Array.isArray(payload && payload.data) ? payload.data : [];
      const models = list
        .filter((m) => m && typeof m.id === "string" && m.id)
        .map(waveModelEntry)
        .sort((a, b) => a.id.localeCompare(b.id));
      if (models.length > 0) {
        this.data.models = models;
        this.data.modelsAt = now;
        this.persist();
        return models;
      }
    } catch (_) {
      // keep the last cached list
    }
    return cached;
  }

  async llmChat(request) {
    const body = await readJson(request);
    const text = String((body && body.text) || "").trim().slice(0, 8000);
    const modelId = String((body && body.model) || "anthropic/claude-opus-5.5");
    if (!text) return json({ ok: false, error: "empty_text" }, 400);
    if (!modelId || modelId === "agent") return json({ ok: false, error: "bad_model" }, 400);
    const modelsNow = await this.waveModels();
    const model =
      modelsNow.find((entry) => entry.id === modelId) ||
      { id: modelId, label: modelId.split("/").pop() || modelId, note: "" };

    this.data.lastPoll = Date.now();
    const replyId = "r" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
    const apiKey = String(this.env.WAVESPEED_API_KEY || "");
    if (!apiKey) {
      this.pushOutbox({
        type: "chat",
        text: "(the worker has no WAVESPEED_API_KEY yet - add it as a Worker secret, then send again. Agent mode still works.)",
      });
      this.persist();
      return json({ ok: true, replyId, llm: false });
    }

    let history = Array.isArray(this.data.chats[modelId]) ? this.data.chats[modelId] : [];
    history.push({ role: "user", content: text });
    history = trimHistory(history);

    this.pushOutbox({ type: "chat_start", id: replyId, label: model.label });
    this.persist();

    let streamed = "";
    let pushed = 0;
    let note = "";
    let failed = null;
    try {
      const messages = [{ role: "system", content: LLM_SYSTEM }].concat(history);
      let lastPush = 0;
      await waveStream(apiKey, modelId, messages, (delta) => {
        streamed += delta;
        const now = Date.now();
        if (now - lastPush >= 450) {
          lastPush = now;
          const chunk = streamed.slice(pushed);
          pushed = streamed.length;
          if (chunk) {
            this.pushOutbox({ type: "chat_delta", id: replyId, text: chunk });
            this.persist();
          }
        }
      });
    } catch (error) {
      failed = error;
    }

    if (streamed.length > pushed) {
      this.pushOutbox({ type: "chat_delta", id: replyId, text: streamed.slice(pushed) });
      pushed = streamed.length;
    }

    if (failed) {
      const message = String((failed && failed.message) || failed);
      if (!streamed) {
        this.pushOutbox({ type: "chat_delta", id: replyId, text: "(error: " + message.slice(0, 300) + ")" });
      }
      this.pushOutbox({ type: "chat_end", id: replyId, ok: false, note: message.slice(0, 160) });
    } else {
      const reply = (streamed || "(no reply)").slice(0, LLM_MAX_REPLY_CHARS);
      history.push({ role: "assistant", content: reply });
      this.data.chats[modelId] = trimHistory(history);
      this.pushOutbox({ type: "chat_end", id: replyId, ok: true, note });
    }
    this.persist();
    return json({ ok: true, replyId, llm: true });
  }

  async llmReset(request) {
    const body = await readJson(request);
    const modelId = String((body && body.model) || "");
    if (modelId && this.data.chats && typeof this.data.chats === "object") {
      delete this.data.chats[modelId];
    }
    this.persist();
    return json({ ok: true });
  }

  async gameResult(request) {
    const body = await readJson(request);
    const id = String((body && body.id) || "");
    const ok = Boolean(body && body.ok);
    const output = String((body && body.output) || "").slice(0, 20000);
    const task = this.data.tasks[id];
    if (task) {
      task.done = true;
      task.ok = ok;
      task.output = output;
      task.doneAt = Date.now();
    }
    this.data.lastPoll = Date.now();
    const entry = this.pushEvent({
      kind: "result",
      taskId: id,
      name: task ? task.kind : "task",
      ok,
      text: output,
    });
    this.persist();
    return json({ ok: true, seq: entry.seq });
  }

  async enqueue(request) {
    const body = await readJson(request);
    const item = body && body.item;
    if (!item || typeof item !== "object") return json({ ok: false, error: "bad_item" }, 400);
    const entry = this.pushOutbox(item);
    this.persist();
    return json({ ok: true, seq: entry.seq });
  }

  async events(url) {
    const since = num(url.searchParams.get("since"), 0);
    const wait = clamp(
      num(url.searchParams.get("wait"), DEFAULT_WAIT_MS),
      0,
      MAX_WAIT_MS,
      DEFAULT_WAIT_MS
    );
    const deadline = Date.now() + wait;
    while (true) {
      const events = this.data.events.filter(
        (event) => event.seq > since && (event.kind === "user" || event.kind === "result")
      );
      if (events.length > 0) return json({ seq: this.data.seq, events });
      if (Date.now() >= deadline) return json({ seq: this.data.seq, events: [], timeout: true });
      await sleep(200);
    }
  }

  async task(request) {
    const body = await readJson(request);
    const kind = String((body && body.kind) || "");
    if (kind !== "scan" && kind !== "look" && kind !== "test") {
      return json({ ok: false, error: "bad_kind" }, 400);
    }
    const id = "t" + Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
    const task = { id, kind, createdAt: Date.now(), done: false };
    this.data.tasks[id] = task;

    const ids = Object.keys(this.data.tasks);
    if (ids.length > MAX_TASKS) {
      ids.sort((a, b) => (this.data.tasks[a].createdAt || 0) - (this.data.tasks[b].createdAt || 0));
      for (const old of ids.slice(0, ids.length - MAX_TASKS)) delete this.data.tasks[old];
    }

    this.pushOutbox({
      type: "task",
      id,
      kind,
      code: String((body && body.code) || "").slice(0, 20000),
      what: String((body && body.what) || "all").slice(0, 40),
    });
    this.persist();

    const wait = clamp(num(body && body.wait, DEFAULT_WAIT_MS), 0, MAX_WAIT_MS, DEFAULT_WAIT_MS);
    const deadline = Date.now() + wait;
    while (!task.done && Date.now() < deadline) await sleep(200);

    if (task.done) return json({ id, done: true, ok: task.ok, output: task.output, kind });
    return json({ id, done: false, pending: true, kind, timeout: true });
  }

  async status() {
    return json({
      online: Date.now() - this.data.lastPoll < ONLINE_WINDOW_MS,
      lastPoll: this.data.lastPoll,
      seq: this.data.seq,
      outbox: this.data.outbox.length,
      events: this.data.events.length,
      waiting: Object.values(this.data.tasks).filter((task) => !task.done).length,
    });
  }
}

// ---------------------------------------------------------------------------
// MCP (Streamable HTTP, JSON responses)
// ---------------------------------------------------------------------------

const PROTOCOL_VERSIONS = ["2025-06-18", "2025-03-26", "2024-11-05", "2024-10-07"];

const TOOLS = [
  {
    name: "delta_chat",
    description:
      "Send a message to the player's in-game Delta Agent console. The player reads it inside Roblox while they are in the game.",
    inputSchema: {
      type: "object",
      properties: {
        text: { type: "string", description: "Message text shown in the in-game console." },
      },
      required: ["text"],
    },
  },
  {
    name: "delta_read",
    description:
      "Read what the player typed in the in-game console, plus any finished game results, since a seq cursor. Long-polls up to wait_s seconds. Returns each event with its seq; pass the highest seq back as since next time.",
    inputSchema: {
      type: "object",
      properties: {
        since: { type: "number", description: "Last seq already seen (0 or omitted for everything new)." },
        wait_s: { type: "number", description: "Seconds to wait for something new (default 20, max 25)." },
      },
    },
  },
  {
    name: "delta_status",
    description:
      "Check whether the in-game console is online (it polled the relay recently), the current seq and how many tasks are waiting for a result.",
    inputSchema: { type: "object", properties: {} },
  },
  {
    name: "game_scan",
    description:
      "Ask the game for a snapshot: place id, name and creator, job id, local player, display name, user id, character, health, team, player list, executor and time. Waits up to wait_s seconds for the console to answer.",
    inputSchema: {
      type: "object",
      properties: {
        wait_s: { type: "number", description: "Seconds to wait for the answer (default 20, max 25)." },
      },
    },
  },
  {
    name: "game_look",
    description:
      "Ask the game what the player is looking at and what is around them: raycast target, nearest parts with distances, on-screen GUI text, inventory tools, nearby players and camera position.",
    inputSchema: {
      type: "object",
      properties: {
        what: { type: "string", description: "Optional focus label, e.g. nearby, gui or inventory (default all)." },
        wait_s: { type: "number", description: "Seconds to wait for the answer (default 20, max 25)." },
      },
    },
  },
  {
    name: "game_test",
    description:
      "Run a Lua snippet inside the game through the player's executor and return its print output, return value and errors.",
    inputSchema: {
      type: "object",
      properties: {
        code: { type: "string", description: "Lua code to run in the game." },
        wait_s: { type: "number", description: "Seconds to wait for the answer (default 20, max 25)." },
      },
      required: ["code"],
    },
  },
];

async function handleMcp(request, env) {
  if (request.method === "GET") {
    // No server-initiated SSE stream; tell the client to use POST only.
    return new Response(null, { status: 405, headers: { Allow: "POST, OPTIONS", ...CORS } });
  }
  if (request.method === "DELETE") {
    return new Response(null, { status: 204, headers: CORS });
  }
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  let body;
  try {
    body = await request.json();
  } catch (_) {
    return json({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "Parse error" } }, 400);
  }

  const messages = Array.isArray(body) ? body : [body];
  const responses = [];
  for (const message of messages) {
    const response = await handleMessage(message, env);
    if (response) responses.push(response);
  }
  if (responses.length === 0) return new Response(null, { status: 202, headers: CORS });
  return json(Array.isArray(body) ? responses : responses[0]);
}

async function handleMessage(message, env) {
  const { id, method, params } = message || {};
  const isNotification = id === undefined || id === null;

  if (method === "initialize") {
    const asked = params && params.protocolVersion;
    const protocolVersion = PROTOCOL_VERSIONS.includes(asked) ? asked : PROTOCOL_VERSIONS[0];
    return {
      jsonrpc: "2.0",
      id,
      result: {
        protocolVersion,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: "delta-agent", version: "0.1.0" },
        instructions:
          "Relay to the player's in-game Delta console (DeltaAgent.lua in Delta). Call delta_read with a since cursor to pick up text the player typed in the game; answer with delta_chat. game_scan, game_look and game_test ask the game for a snapshot, a look around and a Lua test run.",
      },
    };
  }
  if (isNotification) return null;
  if (method === "ping") return { jsonrpc: "2.0", id, result: {} };
  if (method === "tools/list") return { jsonrpc: "2.0", id, result: { tools: TOOLS } };

  if (method === "tools/call") {
    try {
      const outcome = await callTool(env, params && params.name, (params && params.arguments) || {});
      return {
        jsonrpc: "2.0",
        id,
        result: {
          content: [{ type: "text", text: outcome.text }],
          isError: Boolean(outcome.isError),
        },
      };
    } catch (error) {
      return {
        jsonrpc: "2.0",
        id,
        result: {
          content: [{ type: "text", text: "Tool failed: " + String((error && error.message) || error) }],
          isError: true,
        },
      };
    }
  }

  return { jsonrpc: "2.0", id, error: { code: -32601, message: "Method not found: " + String(method) } };
}

async function callTool(env, name, args) {
  const room = roomStub(env);
  const call = async (path, body) => {
    const response = await room.fetch("https://room" + path, {
      method: body === undefined ? "GET" : "POST",
      headers: body === undefined ? {} : { "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return response.json();
  };
  args = args && typeof args === "object" ? args : {};

  if (name === "delta_chat") {
    const text = String(args.text || "");
    if (!text) return { text: "text is required", isError: true };
    const result = await call("/enqueue", { item: { type: "chat", text } });
    return { text: "Queued for the in-game console (seq " + result.seq + ")." };
  }

  if (name === "delta_status") {
    const status = await call("/status");
    const age = status.lastPoll ? Math.round((Date.now() - status.lastPoll) / 1000) + "s ago" : "never";
    return {
      text:
        (status.online ? "ONLINE" : "OFFLINE") +
        " — last console poll " + age +
        ", seq " + status.seq +
        ", " + status.waiting + " task(s) waiting.",
    };
  }

  if (name === "delta_read") {
    const since = Number(args.since) || 0;
    const waitSeconds = clamp(args.wait_s, 0, 25, 20);
    const result = await call("/events?since=" + since + "&wait=" + Math.round(waitSeconds * 1000));
    const events = Array.isArray(result.events) ? result.events : [];
    if (events.length === 0) {
      return {
        text:
          "No new in-game text or results since seq " + since +
          " (waited " + waitSeconds + "s). Cursor: " + result.seq + ".",
      };
    }
    const lines = events.map((event) =>
      event.kind === "user"
        ? "[" + event.seq + "] PLAYER TEXT: " + event.text
        : "[" + event.seq + "] RESULT " + (event.name || "task") + " " +
          (event.ok ? "ok" : "FAILED") + ": " + (event.text || "")
    );
    return { text: lines.join("\n") + "\nCursor: " + result.seq + "." };
  }

  if (name === "game_scan" || name === "game_look" || name === "game_test") {
    const kind = name.slice(5);
    const body = { kind, wait: Math.round(clamp(args.wait_s, 0, 25, 20) * 1000) };
    if (kind === "test") body.code = String(args.code || "");
    if (kind === "look") body.what = String(args.what || "all");
    if (kind === "test" && !body.code) return { text: "code is required", isError: true };

    const result = await call("/task", body);
    if (result.done) {
      return {
        text: (result.ok ? "OK" : "FAILED") + " (" + kind + " " + result.id + "):\n" + (result.output || "(empty)"),
        isError: !result.ok,
      };
    }
    return {
      text:
        "No answer within the wait; task " + result.id + " is queued. The console is probably not polling " +
        "(player is out of Roblox or DeltaAgent.lua is stopped). Try " + name + " again, or delta_read to pick up the result.",
    };
  }

  return { text: "Unknown tool: " + String(name), isError: true };
}
