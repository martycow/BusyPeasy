# Управление BusyPeasy через MCP (Telegram-бот Dictator и другие агенты)

BusyPeasy умеет работать как **MCP server** (сервер Model Context Protocol). Любой MCP-клиент — Telegram-бот
Dictator, Claude Desktop, Claude Code, Cursor, OpenClaw — может показывать сообщения на баре, листать страницы,
управлять светом, звуком, таймером BUSY и правилами автоматизации.

```
Telegram ──► Dictator (LLM-агент, MCP client) ──HTTP POST /mcp + Bearer token──► BusyPeasy ──► BUSY Bar, лампы Govee
```

## Включить

1. BusyPeasy → Настройки (⌘,) → **Управление** → «Разрешить управление через MCP».
2. Там же скопируйте **адрес** (по умолчанию `http://127.0.0.1:7429/mcp`) и **токен**.
3. Если бот работает на другом компьютере (Raspberry Pi, сервер), включите «Доступ из локальной сети» и
   используйте адрес вида `http://<имя-мака>.local:7429/mcp`.

Сервер работает, пока BusyPeasy запущен. Токен хранится в Связке ключей; «Создать новый токен» отключает старый.

## Подключить Dictator

Dictator — отдельная программа, в этом репозитории её нет. Ниже три способа, от самого простого.

### 1. Клиент умеет MCP по HTTP (Streamable HTTP)

Кнопка «Скопировать настройки для клиента» даёт JSON в общем формате `mcpServers`:

```json
{
  "mcpServers": {
    "busypeasy": {
      "type": "http",
      "url": "http://127.0.0.1:7429/mcp",
      "headers": { "Authorization": "Bearer <токен>" }
    }
  }
}
```

Вставьте его в конфигурацию MCP вашего агента (OpenClaw, Claude Desktop, Cursor и т. п.).
Для Claude Code: `claude mcp add --transport http busypeasy http://127.0.0.1:7429/mcp --header "Authorization: Bearer <токен>"`.

Если бот написан на Python с официальным SDK `mcp`:

```python
from mcp import ClientSession
from mcp.client.streamable_http import streamablehttp_client

async with streamablehttp_client(URL, headers={"Authorization": f"Bearer {TOKEN}"}) as (read, write, _):
    async with ClientSession(read, write) as session:
        await session.initialize()
        tools = await session.list_tools()          # отдать модели как инструменты
        await session.call_tool("show_message", {"text": "Обед!"})
```

### 2. Клиент умеет только stdio (запускает локальную команду)

```json
{
  "mcpServers": {
    "busypeasy": {
      "command": "python3",
      "args": ["/путь/к/BusyPeasy/tools/mcp/busypeasy_mcp_stdio.py"],
      "env": { "BUSYPEASY_MCP_TOKEN": "<токен>", "BUSYPEASY_MCP_URL": "http://127.0.0.1:7429/mcp" }
    }
  }
}
```

Мост `tools/mcp/busypeasy_mcp_stdio.py` — только стандартная библиотека Python, ничего ставить не нужно.

### 3. Обычный бот без ИИ (команды вроде `/lights off`)

Это тот же HTTP, один запрос JSON-RPC на команду:

```bash
curl -s http://127.0.0.1:7429/mcp \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"set_lights","arguments":{"target":"all","on":false}}}'
```

## Инструменты (tools)

| Tool | Что делает | Аргументы |
|------|-----------|-----------|
| `get_status` | Состояние: бар, таймер BUSY, страница, лампы, музыка | — |
| `get_screen` | PNG-картинка текущего экрана бара (можно переслать в Telegram) | `scale` 1…16 |
| `show_message` | Сообщение на баре поверх всего | `text`, `seconds`, `color`, `background`, `sound`, `led` |
| `blink_led` | Мигнуть индикатором | `color` |
| `list_pages` | Страницы и их виджеты | — |
| `show_page` | Открыть страницу | `page` (имя, id, `next`, `previous`) |
| `set_screen` | Виджеты вкл/выкл, автолистание, уступать таймеру | `widgets_on`, `rotate_pages`, `yield_to_busy` |
| `list_lights` | Лампы, группы, комнаты, сцены | — |
| `set_lights` | Вкл/выкл, яркость, цвет, температура белого | `target`, `on`, `brightness`, `color`, `kelvin` |
| `apply_scene` | Включить сцену света | `scene` |
| `restore_lights` | Вернуть свет, каким он был до сцены | — |
| `list_sounds` / `play_sound` / `stop_sound` | Звуки бара | `sound` |
| `start_busy` / `stop_busy` | Таймер фокуса BUSY | `slot`: `busy` / `custom` |
| `set_bar` | Яркость экрана и громкость | `brightness` (`auto` или 0…100), `volume` |
| `set_music_sync` | Свет и экран под музыку | `on` |
| `list_rules` / `run_rule` | Правила автоматизации | `rule` |

Имена (страниц, ламп, групп, комнат, сцен, звуков, правил) можно писать как в приложении, без учёта регистра;
id тоже подходят. Цвета: `#RRGGBB` или имя (`red`, `blue`, `amber`…).

## Безопасность

- По умолчанию сервер выключен и слушает только `127.0.0.1`.
- Каждый запрос требует `Authorization: Bearer <токен>`; запросы с чужим `Origin` (из браузера) отклоняются.
- «Доступ из локальной сети» открывает порт для всей сети — включайте только в доверенной сети.
- Если боту пишет кто-то, кроме вас, ограничьте Dictator вашим Telegram ID: иначе любой собеседник бота сможет
  управлять светом и баром.

## Проверка

```bash
TOKEN=...   # из настроек
curl -s http://127.0.0.1:7429/mcp -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | python3 -m json.tool | head
```

Или MCP Inspector: `npx @modelcontextprotocol/inspector` → Transport «Streamable HTTP», URL и заголовок
`Authorization`.
