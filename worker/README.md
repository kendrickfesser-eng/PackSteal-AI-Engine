# delta-agent

Cloudflare Worker + Durable Object that relays between the in-game console
(`DeltaAgent.lua`, running in Delta) and FreeMilk's remote MCP client.

## Setup (one time)

1. Create a free Cloudflare account (dash.cloudflare.com). Workers are on by default.
2. Copy your **Account ID**: Workers & Pages -> account menu -> Account ID.
3. Create an **API token**: My Profile -> API Tokens -> Create Token -> template
   "Edit Cloudflare Workers" -> Deploy -> copy the token.
4. GitHub -> this repo -> Settings -> Secrets and variables -> Actions -> add:
   - `CLOUDFLARE_API_TOKEN`
   - `CLOUDFLARE_ACCOUNT_ID`
5. Actions -> **deploy-worker** -> Run workflow. The log prints the URL:
   `https://delta-agent.<your-subdomain>.workers.dev`
6. FreeMilk -> Integrations -> Add MCP Server... -> paste
   `https://delta-agent.<your-subdomain>.workers.dev/mcp`
7. In Delta:

   ```lua
   getgenv().DELTA_AGENT_URL = "https://delta-agent.<your-subdomain>.workers.dev"
   loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/DeltaAgent.lua"))()
   ```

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
- `GET /game/poll?since=N` — console poll; returns `{seq, items[]}`
- `POST /game/say` — `{"text":"..."}` from the console
- `POST /game/result` — `{"id","ok","output"}` from the console
- `GET /status` — online flag + queue summary

## Optional key

Set a Worker secret `AGENT_KEY` (dashboard -> Worker -> Settings -> Variables and Secrets,
or `wrangler secret put AGENT_KEY`). Then every request needs `?k=<key>`,
`x-agent-key: <key>` or `Authorization: Bearer <key>`. In Delta set
`getgenv().DELTA_AGENT_KEY = "<key>"`; in FreeMilk use it as the MCP server's API key.
