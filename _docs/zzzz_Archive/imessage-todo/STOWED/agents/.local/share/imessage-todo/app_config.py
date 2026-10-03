"""Standard-library app configuration validation."""
import re
from urllib.parse import urlsplit
from inbox import InboxError

def validate_config(config):
    if not isinstance(config, dict) or set(config) - {"origin", "owner_login", "port", "repositories", "promotion_enabled"}:
        raise InboxError("Invalid app configuration")
    origin = config.get("origin", "")
    parsed = urlsplit(origin)
    if (parsed.scheme != "https" or not parsed.hostname or parsed.path or parsed.query
            or parsed.fragment or parsed.username or parsed.password
            or not re.fullmatch(r"https://[a-z0-9.-]+(?::[0-9]+)?", origin)):
        raise InboxError("Configure one exact HTTPS origin without a trailing slash")
    owner = config.get("owner_login", "")
    if not isinstance(owner, str) or not owner or any(c.isspace() or ord(c) < 32 for c in owner):
        raise InboxError("Configure the exact Tailscale owner login")
    port = config.get("port", 8766)
    if type(port) is not int or not 1024 <= port <= 65535:
        raise InboxError("Invalid app listener port")
    repos = config.get("repositories", [])
    if not isinstance(repos, list) or any(not isinstance(r, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", r) for r in repos):
        raise InboxError("Configure explicit owner/repository destinations")
    enabled = config.get("promotion_enabled", False)
    if type(enabled) is not bool:
        raise InboxError("Invalid promotion setting")
    return dict(origin=origin, owner_login=owner, port=port, repositories=repos, promotion_enabled=enabled)
