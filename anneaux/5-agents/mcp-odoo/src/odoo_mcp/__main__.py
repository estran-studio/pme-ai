"""Point d'entrée : sert le MCP en HTTP sur :8000/mcp."""

from .server import mcp

if __name__ == "__main__":
    mcp.run(transport="streamable-http")
