# delta-agent

Cloudflare Worker + Durable Object that relays between the in-game console
(`DeltaAgent.lua`, running in Delta) and FreeMilk's remote MCP client.

## Setup (one time, fast path)

1. Free Cloudflare account: https://dash.cloudflare.com/sign-up (verify the email).
2. Token: https://dash.cloudflare.com/profile/api-tokens -> Create Token ->
   template "Edit Cloudflare Workers" -> Continue -> Create Token -> copy.
3. GitHub -> this repo -> Settings -> Secrets and variables -> Actions -> add
   `CLOUDFLARE_API_TOKEN` (that one secret is enough; wrangler finds the account).
4. Actions -> **deploy-worker** -> Run workflow. The log prints the URL:
   `https://delta-agent.<your-subdomain>.workers.dev`
5. FreeMilk -> Integrations -> Add MCP Server... -> paste
   `https://delta-agent.<your-subdomain>.workers.dev/mcp`
6. In Delta:

   ```lua
   getgenv().DELTA_AGENT_URL = "https://delta-agent.<your-subdomain>.workers.dev"
   loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/DeltaAgent.lua"))()
   ```

If the deploy says it cannot find the account (for example a token that can't
list accounts), add `CLOUDFLARE_ACCOUNT_ID` as a second secret (copy it from
Workers & Pages -> account menu -> Account ID) and run the workflow again.

## Model picker (direct models)

The in-game console's title button (**Agent ▼**) and `/model` open the model
picker (it has a filter box). The list is the WaveSpeedAI LLM catalog, fetched
live from `GET https://llm.wavespeed.ai/v1/models` and cached in the room for
10 minutes:

- **Agent** - the FreeMilk chat (this relay, the MCP tools above).
- **Every WaveSpeedAI LLM model** (Claude, GPT, Gemini, DeepSeek, Qwen, ...;
  provider-prefixed ids like `anthropic/claude-opus-5.5`) - the worker asks
  that model through WaveSpeedAI's OpenAI-compatible Chat Completions API
  (`https://llm.wavespeed.ai/v1/chat/completions`, streamed) and streams the
  reply into the console bubble. Needs `WAVESPEED_API_KEY`.

The key sits in both `wrangler.toml` files under `[vars]`, so it is public in
this repo; to keep it private, add a Secret named `WAVESPEED_API_KEY` and
remove the `[vars]` entry.

Commands typed in the console: `/model` (picker), `/new` (new chat), `/scan`,
`/look`, `/remotes` (list RemoteEvents / RemoteFunctions), `/test <lua>` (run code
in the game).

## MCP tools

| tool | what it does |
| --- | --- |
| `delta_chat` | send a message to the in-game console |
| `delta_read` | read in-game text + results since a seq cursor (waits up to 25 s) |
| `delta_status` | is the console online, queue summary |
| `game_scan` | place, job id, player, character, players, executor |
| `game_look` | raycast target, nearby parts, GUI text, inventory, nearby players |
| `game_test` | run a Lua snippet in the game, return prints/return/errors |

## Routes

- `POST /mcp` — MCP JSON-RPC (Streamable HTTP, JSON responses)
- `GET /game/config` — model list (Agent + WaveSpeedAI catalog) and whether `WAVESPEED_API_KEY` is set
- `GET /game/poll?since=N` — console poll; returns `{seq, items[]}` (`chat`,
  `chat_start`, `chat_delta`, `chat_end`, `task`)
- `POST /game/say` — `{"text":"..."}` from the console to the FreeMilk chat
- `POST /game/llm` — `{"model":"anthropic/claude-opus-5.5","text":"..."}`; streams a reply
  from that WaveSpeedAI model into the console
- `POST /game/llm/reset` — `{"model":"..."}`; clears that model's chat history
- `POST /game/result` — `{"id","ok","output"}` from the console
- `GET /status` — online flag + queue summary

## Optional key

Set a Worker secret `AGENT_KEY` (dashboard -> Worker -> Settings -> Variables and Secrets,
or `wrangler secret put AGENT_KEY`). Then every request needs `?k=<key>`,
`x-agent-key: <key>` or `Authorization: Bearer <key>`. In Delta set
`getgenv().DELTA_AGENT_KEY = "<key>"`; in FreeMilk use it as the MCP server's API key.
