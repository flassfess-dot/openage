"""Read the original Rise of Rome data2/empires.dat with the Python standard library."""

from pathlib import Path
from zlib import decompress

from .schema.empiresdat import EmpiresDat, EmpiresDatWrapper
from .value_members import ContainerMember, ValueMember
from .version import GameVersion


def _parse(source: bytes) -> tuple[EmpiresDatWrapper, list[ValueMember]]:
    wrapper = EmpiresDatWrapper()
    _, members = wrapper.read(decompress(source, -15), 0, GameVersion())
    return wrapper, members


def read_gamespec(path: Path) -> ContainerMember:
    """Return the named values used by the unit, graphics, terrain and sound catalogs."""
    _, members = _parse(path.read_bytes())
    return members[0].value[0]


def read_map_data(source: bytes) -> EmpiresDat:
    """Return the raw records, including the random-map fields omitted from named values."""
    wrapper, _ = _parse(source)
    return wrapper.empiresdat[0]
