"""Inbound authentication for the HTTP MCP transports.

The stdio transport is secured by the process boundary: only the client that
spawned it can talk to it. HTTP transports have no such boundary, so a remote
deployment needs a gate in front of every tool call (bm_write, bm_delete, ...).
"""

import hmac

from fastmcp.server.auth import TokenVerifier
from fastmcp.server.auth.auth import AccessToken


class _StaticBearerVerifier(TokenVerifier):
    """Accept exactly one shared bearer token, compared in constant time."""

    def __init__(self, token: str) -> None:
        super().__init__()
        self._expected = token.encode()

    async def verify_token(self, token: str) -> AccessToken | None:
        """Return the auth context for a matching token, or None to reject it."""
        if not token or not hmac.compare_digest(token.encode(), self._expected):
            return None
        # No claims: the shared secret already lives in the request header and on
        # the AccessToken itself, and must not be copied into auth context or logs.
        return AccessToken(token=token, client_id="basic-memory", scopes=[])


def static_bearer_auth(token: str | None) -> _StaticBearerVerifier | None:
    """Require a shared bearer token, or return None when none is configured.

    The token identifies the deployment, not the caller: every client presents the
    same secret, so this is a door, not an identity. Constant-time comparison keeps
    a wrong token from revealing how long a matching prefix was.
    """
    if not token:
        return None
    return _StaticBearerVerifier(token)
