# Strings

`Strings` operates on zero-terminated Oberon `ARRAY OF CHAR` strings.
Positions are zero-based. `Length` counts characters before the first
`0X`. Every argument that is read as a string must already contain its
terminator.

- `Insert` inserts text at the given position and moves the tail right.
  `Append` inserts at the end.
- `Delete` removes up to `n` characters starting at the given position.
- `Replace` overwrites as many characters as the source contains. If the
  source extends past the old end, the result grows up to the capacity.
- `Extract` copies up to `n` characters from the source position into the
  destination. Extraction stops at the end of the source.
- `Pos` finds the first case-sensitive match at or after the starting
  position. It returns `-1` for a missing match or an out-of-range start.
  An empty pattern matches at any valid starting position.
- `Cap` converts ASCII lowercase letters to uppercase up to the first
  terminator.

Insert, append, delete, replace, and extract reserve one byte for the
terminator. A destination must have room for at least that byte. Editing
positions range from zero through the string length, and counts must be
nonnegative. The same array may serve as source and destination.

Run `make test-strings` for RISC5 or set `STRINGS_TARGET` to `cortexm` or
`host` to test those targets.
