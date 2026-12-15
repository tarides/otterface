An outerface written by hand; Bar depends on Baz but comes first.

  $ mockerface foo.mlo -o mocks
  $ ls mocks
  bar.cmi
  bar.mli
  baz.cmi
  baz.mli
  lib__Module.cmi
  lib__Module.mli
  $ ocamlc -c -I mocks foo.ml && echo sound
  sound

The attribute survives into the mock.

  $ grep unused mocks/baz.mli
    | B of int [@otterface.unused ]

A mock that misses an item fails the check.

  $ sed '/twice/d' foo.mlo > short.mlo
  $ mockerface short.mlo -o short
  $ ocamlc -c -I short foo.ml
  File "foo.ml", line 3, characters 8-25:
  3 | let w = Lib__Module.twice (Bar.size v)
              ^^^^^^^^^^^^^^^^^
  Error: Unbound value Lib__Module.twice
  [2]

A second run into the same directory removes the mocks of the first one: a
module that is no longer in the outerface is no longer there.

  $ mockerface foo.mlo -o again && ls again | grep lib__Module
  lib__Module.cmi
  lib__Module.mli
  $ sed '/^module Lib__Module/,$d' foo.mlo > nolib.mlo
  $ mockerface nolib.mlo -o again && ls again
  bar.cmi
  bar.mli
  baz.cmi
  baz.mli
