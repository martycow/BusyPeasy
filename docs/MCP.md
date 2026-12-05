# Controlling BusyPeasy over MCP (the Telegram bot Dictator and other agents)

BusyPeasy can work as an **MCP server** (Model Context Protocol server). Any MCP client (the Telegram bot
Dictator, Claude Desktop, Claude Code, Cursor, OpenClaw) can show messages on the bar, switch pages, and control
lights, sound, the BUSY timer and automation rules.

```
Telegram ──► Dictator (LLM agent, MCP client) ──HTTP POST /mcp + Bearer token──► BusyPeasy ──► BUSY Bar, Govee lamps
```

## Turn it on

1. BusyPeasy → Settings (⌘,) → **Control** → "Allow control over MCP".
2. On the same page, copy the **address** (by default `http://127.0.0.1:7429/mcp`) and the **token**.
3. If the bot runs on another computer (Raspberry Pi, a server), turn on "Access from the local network" and
   use an address like `http://<mac-name>.local:7429/mcp`.

The server works while BusyPeasy is running. The token is stored in the Keychain; "Make a new token" disables the old one.

## Connect Dictator

Dictator is a separate program; it is not in this repository. Below are three ways to connect it, simplest first.

### 1. The client speaks MCP over HTTP (Streamable HTTP)

The "Copy client settings" button gives JSON in the common `mcpServers` format:

```json
{
  "mcpServers": {
    "busypeasy": {
      "type": "http",
      "url": "http://127.0.0.1:7429/mcp",
      "headers": { "Authorization": "Bearer <token>" }
    }
  }
}
```

Paste it into your agent's MCP configuration (OpenClaw, Claude Desktop, Cursor and so on).
For Claude Code: `claude mcp add --transport http busypeasy http://127.0.0.1:7429/mcp --header "Authorization: Bearer <token>"`.

If the bot is written in Python with the official `mcp` SDK:

```python
from mcp import ClientSession
from mcp.client.streamable_http import streamablehttp_client

async with streamablehttp_client(URL, headers={"Authorization": f"Bearer {TOKEN}"}) as (read, write, _):
    async with ClientSession(read, write) as session:
        await session.initialize()
        tools = await session.list_tools()          # give these to the model as tools
        await session.call_tool("show_message", {"text": "Lunch!"})
```

### 2. The client speaks only stdio (runs a local command)

```json
{
  "mcpServers": {
    "busypeasy": {
      "command": "python3",
      "args": ["/path/to/BusyPeasy/tools/mcp/busypeasy_mcp_stdio.py"],
      "env": { "BUSYPEASY_MCP_TOKEN": "<token>", "BUSYPEASY_MCP_URL": "http://127.0.0.1:7429/mcp" }
    }
  }
}
```

The bridge `tools/mcp/busypeasy_mcp_stdio.py` uses only the Python standard library, so there is nothing to install.

### 3. A plain bot without AI (commands like `/lights off`)

This is the same HTTP, one JSON-RPC request per command:

```bash
curl -s http://127.0.0.1:7429/mcp \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"set_lights","arguments":{"target":"all","on":false}}}'
```

## Tools

| Tool | What it does | Arguments |
|------|--------------|-----------|
| `get_status` | State: bar, BUSY timer, page, lamps, music | — |
| `get_screen` | PNG picture of the bar's current screen (can be forwarded to Telegram) | `scale` 1…16 |
| `show_message` | A message on the bar over everything else | `text`, `seconds`, `color`, `background`, `sound`, `led` |
| `blink_led` | Blink the status LED | `color` |
| `list_pages` | Pages and their widgets | — |
| `show_page` | Open a page | `page` (name, id, `next`, `previous`) |
| `set_screen` | Widgets on/off, page rotation, give way to the timer | `widgets_on`, `rotate_pages`, `yield_to_busy` |
| `list_lights` | Lamps, groups, rooms, scenes | — |
| `set_lights` | On/off, brightness, color, white temperature | `target`, `on`, `brightness`, `color`, `kelvin` |
| `apply_scene` | Turn on a light scene | `scene` |
| `restore_lights` | Bring the lights back to how they were before the scene | — |
| `list_sounds` / `play_sound` / `stop_sound` | Bar sounds | `sound` |
| `start_busy` / `stop_busy` | BUSY focus timer | `slot`: `busy` / `custom` |
| `set_bar` | Screen brightness and volume | `brightness` (`auto` or 0…100), `volume` |
| `set_music_sync` | Lights and screen follow the music | `on` |
| `list_rules` / `run_rule` | Automation rules | `rule` |

Names (of pages, lamps, groups, rooms, scenes, sounds, rules) can be written as in the app, case-insensitive;
ids work too. Colors: `#RRGGBB` or a name (`red`, `blue`, `amber`…).

## Security

- By default the server is off and listens only on `127.0.0.1`.
- Every request needs `Authorization: Bearer <token>`; requests with a foreign `Origin` (from a browser) are rejected.
- "Access from the local network" opens the port to the whole network: turn it on only on a trusted network.
- If anyone besides you talks to the bot, limit Dictator to your Telegram ID. Otherwise anyone who chats with the
  bot can control your lights and bar.

## Check

```bash
TOKEN=...   # from Settings
curl -s http://127.0.0.1:7429/mcp -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | python3 -m json.tool | head
```

Or MCP Inspector: `npx @modelcontextprotocol/inspector` → Transport "Streamable HTTP", the URL and the
`Authorization` header.
