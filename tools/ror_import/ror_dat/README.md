# Rise of Rome DAT reader

The six catalog exporters in `tools/ror_import` use this package to read the original Rise of Rome `data2/empires.dat`. It runs with the Python standard library. The reader exposes named values for the game catalogs and raw records for the random-map exporter.

The binary schemas, value types, terrain names and string decoding originated in [SFTtech/openage](https://github.com/SFTtech/openage/tree/9a5a7ccbfc20c2de658fc746462cd4a69aa758ef/openage/convert). The game-specific fields are preserved from the project's `c95cd3a7` revision. The random-map JSON retains the historical parser label for compatibility with existing catalogs.

Original copyright notices are retained in the source files. See [copying.md](../../../copying.md) and [the GPL license](../../../legal/GPLv3).
