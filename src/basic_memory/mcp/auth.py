"""Inbound authentication for the HTTP MCP transports.

The stdio transport is secured by the process boundary: only the client that
spawned it can talk to it. HTTP transports have no such boundary, so a remote
deployment needs a gate in front of every tool call (bm_write, bm_delete, ...).
"""

import hmac

from fastmcp.server.auth.providers.debug import DebugTokenVerifier


def static_bearer_auth(token: str | None) -> DebugTokenVerifier | None:
    """Require a shared bearer token, or return None when none is configured.

    The token identifies the deployment, not the caller: every client presents the
    same secret, so this is a door, not an identity. Constant-time comparison keeps
    a wrong token from revealing how long a matching prefix was.
    """
    if not token:
        return None

    expected = token.encode()

    def matches(candidate: str) -> bool:
        return hmac.compare_digest(candidate.encode(), expected)

    return DebugTokenVerifier(validate=matches, client_id="basic-memory")
