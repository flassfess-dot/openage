# Copyright 2015-2022 the openage authors. See copying.md for legal info.

def decode_until_null(data: bytes, encoding: str = 'utf-8') -> str:
    """
    decodes a bytes object, aborting at the first \\0 character.

    >>> decode_until_null(b"foo\\0bar")
    'foo'
    """
    end = data.find(0)
    if end != -1:
        data = data[:end]

    return data.decode(encoding)
