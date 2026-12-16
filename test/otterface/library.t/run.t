The outerface of a library: every command of a dune-style wrapped library,
its alias module included. Each unit's outerface is inferred, the results
are merged, and the merge is pruned again while every unit, compiled in
order against the mocks, resolves its names as before. The library's own
units are left out: what remains is what it needs from other libraries.

  $ mkdir ext
  $ cat > ext/ext.mli <<'EOF'
  > type t = A | B
  > type u
  > val f : t -> int
  > val mk : unit -> u
  > val g : u -> u
  > val unused : int
  > EOF
  $ ocamlc -c ext/ext.mli
  $ cat > mylib.ml <<'EOF'
  > module A = Mylib__A
  > module B = Mylib__B
  > EOF
  $ cat > mylib__A.mli <<'EOF'
  > module type S = sig val h : Ext.u -> int end
  > val x : int
  > EOF
  $ cat > mylib__A.ml <<'EOF'
  > module type S = sig val h : Ext.u -> int end
  > let x = Ext.f Ext.A
  > EOF
  $ printf 'let y = A.x + 1\nlet v = Ext.g (Ext.mk ())\n' > mylib__B.ml
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml

The alias module compiles before its siblings, as dune builds it: its
outerface is inferred without their interfaces.

  $ otterface -- ocamlc -c -I . -no-alias-deps -w -49 -o mylib.cmo mylib.ml
  $ ocamlc -c -I ext -no-alias-deps -open Mylib mylib__A.mli mylib__A.ml
  $ ocamlc -c -I ext -no-alias-deps -open Mylib mylib__B.ml

Each unit alone: the alias module needs nothing (an alias that
-no-alias-deps did not load is not a dependency), not even Ext, which a
sibling's interface names but its command cannot see; each unit gets its
sibling through it.

  $ otterface -- ocamlc -c -I . -no-alias-deps -w -49 -o mylib.cmo mylib.ml
  $ otterface -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__A.cmo mylib__A.ml
  module Ext :
  sig type t =
        | A 
        | B [@otterface.unused ] type u val f : t -> int end
  module Mylib : sig  end
  $ otterface -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__B.cmo mylib__B.ml
  module Ext : sig type u val mk : unit -> u val g : u -> u end
  module Mylib : sig module A = Mylib__A end
  module Mylib__A : sig val x : int end

The library: the merge holds only Ext, the units of the library being
left out, with what either unit needs; no unit uses B.

  $ otterface -v -o mylib.mlo \
  >   -- ocamlc -c -I . -no-alias-deps -w -49 -o mylib.cmo mylib.ml \
  >   -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__A.cmo mylib__A.ml \
  >   -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__B.cmo mylib__B.ml 2>&1 | grep -e merged -e unpruned
  otterface: library Mylib Mylib__A Mylib__B: 1 mock merged
  otterface: starting from 1 mock (merged)
  $ cat mylib.mlo
  module Ext :
  sig
    type t =
      | A 
      | B [@otterface.unused ]
    type u
    val f : t -> int
    val mk : unit -> u
    val g : u -> u
  end

It is sound: the library builds against its mocks alone, unit by unit,
with only Stdlib itself real (no standard library directory on the load
path, where a missing Stdlib__X mock would be found).

  $ mockerface mylib.mlo -o mocks
  $ mkdir real out
  $ cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -w -49 -o out/mylib.cmo mylib.ml
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -o out/mylib__A.cmi mylib__A.mli
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -cmi-file out/mylib__A.cmi -o out/mylib__A.cmo mylib__A.ml
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -o out/mylib__B.cmo mylib__B.ml && echo sound
  sound
