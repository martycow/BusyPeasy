#!/usr/bin/env python3
"""Bridge for MCP clients that can only start a local command (stdio transport).

Reads MCP messages from stdin (one JSON per line), sends each to BusyPeasy's MCP server over HTTP and writes the
answer to stdout. Python standard library only.

    BUSYPEASY_MCP_TOKEN=<token> python3 tools/mcp/busypeasy_mcp_stdio.py

Environment:
    BUSYPEASY_MCP_TOKEN  the token from BusyPeasy → Settings → Управление (required)
    BUSYPEASY_MCP_URL    default http://127.0.0.1:7429/mcp
"""
import json
import os
import sys
import urllib.error
import urllib.request

URL = os.environ.get("BUSYPEASY_MCP_URL", "http://127.0.0.1:7429/mcp")
TOKEN = os.environ.get("BUSYPEASY_MCP_TOKEN", "")


def error_reply(message, text):
    if not isinstance(message, dict) or message.get("id") is None:
        return None
    return {"jsonrpc": "2.0", "id": message["id"], "error": {"code": -32000, "message": text}}


def forward(line):
    try:
        message = json.loads(line)
    except ValueError:
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
    request = urllib.request.Request(URL, data=line.encode("utf-8"), method="POST", headers={
        "Content-Type": "application/json",
        "Accept": "application/json, text/event-stream",
        "Authorization": "Bearer " + TOKEN,
    })
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            body = response.read()
            return json.loads(body) if body.strip() else None
    except urllib.error.HTTPError as e:
        detail = e.read().decode("utf-8", "replace").strip()
        return error_reply(message, f"BusyPeasy answered HTTP {e.code}: {detail}")
    except (urllib.error.URLError, OSError) as e:
        return error_reply(message, f"BusyPeasy is not reachable at {URL} ({e}). Is the app running with MCP turned on in Settings?")


def main():
    if not TOKEN:
        print("BUSYPEASY_MCP_TOKEN is not set", file=sys.stderr)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        reply = forward(line)
        if reply is not None:
            sys.stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
