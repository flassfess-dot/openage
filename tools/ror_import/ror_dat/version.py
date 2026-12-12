"""Edition key used by the DAT layout tables and their caches."""

from typing import NamedTuple


class Edition(NamedTuple):
    game_id: str


class GameVersion(NamedTuple):
    edition: Edition = Edition("ROR")
    expansions: tuple[Edition, ...] = ()
