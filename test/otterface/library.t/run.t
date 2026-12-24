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
  $ cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -w -49 -o out/mylib.cmo mylib.ml
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -o out/mylib__A.cmi mylib__A.mli
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -cmi-file out/mylib__A.cmi -o out/mylib__A.cmo mylib__A.ml
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -I out -no-alias-deps -open Mylib -o out/mylib__B.cmo mylib__B.ml && echo sound
  sound

Dune's commands, in any order: the alias module compiled from its
generated file with dune's flags (-nopervasives -nostdlib), a unit given
before the sibling its interface names, and a compiled sibling left out of
the commands, which is then a dependency like Ext.

  $ mkdir two && cd two
  $ printf 'module P = Lib2__P\nmodule Q = Lib2__Q\nmodule R = Lib2__R\n' > lib2.ml-gen
  $ printf 'type t = Ext.t list\nval make : unit -> t\n' > lib2__P.mli
  $ printf 'type t = Ext.t list\nlet make () = [ Ext.A ]\n' > lib2__P.ml
  $ printf 'val first : P.t -> int\n' > lib2__Q.mli
  $ printf 'let first = function x :: _ -> Ext.f x | [] -> R.zero\n' > lib2__Q.ml
  $ printf 'let zero = 0\nlet unused = 1\n' > lib2__R.ml
  $ ocamlc -c -nopervasives -nostdlib -w -49 -no-alias-deps -impl lib2.ml-gen
  $ for f in lib2__P.mli lib2__P.ml lib2__R.ml lib2__Q.mli lib2__Q.ml; do
  >   ocamlc -c -I ../ext -no-alias-deps -open Lib2 $f || echo "fails: $f"
  > done
  $ W='-w @1..3@5..28@31..39@43@46..47@49..57@61..62@67@69-40'
  $ F="$W -strict-sequence -strict-formats -short-paths -keep-locs -g -bin-annot -bin-annot-occurrences"
  $ otterface -o lib2.mlo \
  >   -- ocamlc -nopervasives -nostdlib $F -w -53 -w -49 -I . -no-alias-deps -opaque -o lib2.cmo -c -impl lib2.ml-gen \
  >   -- ocamlc $F -I . -I ../ext -cmi-file lib2__Q.cmi -no-alias-deps -opaque -open Lib2 -o lib2__Q.cmo -c -impl lib2__Q.ml \
  >   -- ocamlc $F -I . -I ../ext -cmi-file lib2__P.cmi -no-alias-deps -opaque -open Lib2 -o lib2__P.cmo -c -impl lib2__P.ml
  $ cat lib2.mlo
  module Ext : sig type t =
                     | A 
                     | B [@otterface.unused ] val f : t -> int end
  module Lib2__R : sig val zero : int end

It is sound: the alias module and the units given build against its mocks
alone, in build order.

  $ mockerface lib2.mlo -o mocks
  $ mkdir out
  $ S="-nostdlib -nocwd -I ../real -I mocks -I out -no-alias-deps"
  $ ocamlc -c $S -nopervasives -w -49 -o out/lib2.cmo -impl lib2.ml-gen
  $ ocamlc -c $S -open Lib2 -o out/lib2__P.cmi lib2__P.mli
  $ ocamlc -c $S -open Lib2 -cmi-file out/lib2__P.cmi -o out/lib2__P.cmo lib2__P.ml
  $ ocamlc -c $S -open Lib2 -o out/lib2__Q.cmi lib2__Q.mli
  $ ocamlc -c $S -open Lib2 -cmi-file out/lib2__Q.cmi -o out/lib2__Q.cmo lib2__Q.ml && echo sound
  sound

The same with Stdlib mocked: the alias module, compiled with -nostdlib,
sees no unit of the standard library, not even the compiler's support
units.

  $ otterface --mock-stdlib \
  >   -- ocamlc -nopervasives -nostdlib $F -w -53 -w -49 -I . -no-alias-deps -opaque -o lib2.cmo -c -impl lib2.ml-gen \
  >   -- ocamlc $F -I . -I ../ext -cmi-file lib2__Q.cmi -no-alias-deps -opaque -open Lib2 -o lib2__Q.cmo -c -impl lib2__Q.ml \
  >   -- ocamlc $F -I . -I ../ext -cmi-file lib2__P.cmi -no-alias-deps -opaque -open Lib2 -o lib2__P.cmo -c -impl lib2__P.ml
  module Stdlib : sig  end
  module Ext : sig type t =
                     | A 
                     | B [@otterface.unused ] val f : t -> int end
  module Lib2__R : sig val zero : int end
