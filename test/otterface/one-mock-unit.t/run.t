With --one-mock-unit, each check compiles the mocks as members of one unit,
Otterface_mocks, which the unit opens. The outerface is the same as with
separate mocks, after as many checks. same runs otterface both ways and
compares the outerfaces and the counts of checks.

  $ same() {
  >   otterface -v -o sep.mlo "$@" 2> sep.log || cat sep.log
  >   otterface -v --one-mock-unit -o one.mlo "$@" 2> one.log || cat one.log
  >   grep 'checks in' sep.log | cut -d' ' -f2 > sep.n
  >   grep 'checks in' one.log | cut -d' ' -f2 > one.n
  >   cmp -s sep.mlo one.mlo && cmp -s sep.n one.n && echo same \
  >     || diff sep.mlo one.mlo; diff sep.n one.n
  > }
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/

A unit of a wrapped library using two siblings through the alias module.
The alias module aliases both and one names the other through it
(Mylib.Helper.t): in one signature, the alias module must follow them, and
Mylib__Other names Mylib__Helper.t instead.

  $ mkdir wrapped && cd wrapped
  $ printf 'module Helper = Mylib__Helper\nmodule Other = Mylib__Other\n' > mylib.ml
  $ printf 'type t = A\nval unused : int\n' > mylib__Helper.mli
  $ printf 'val f : Helper.t -> int\n' > mylib__Other.mli
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ ocamlc -c -no-alias-deps -open Mylib mylib__Helper.mli mylib__Other.mli
  $ printf 'let n = Other.f Helper.A\n' > mylib__User.ml
  $ same -- ocamlc -c -I . -no-alias-deps -open Mylib -o mylib__User.cmo mylib__User.ml
  same
  $ cat one.mlo
  module Mylib :
  sig module Helper = Mylib__Helper module Other = Mylib__Other end
  module Mylib__Helper : sig type t =
                               | A [@otterface.unused ] end
  module Mylib__Other : sig val f : Mylib.Helper.t -> int end
  $ cd ..

A library: each unit, then the merge, checked as members of one unit.

  $ mkdir lib && cd lib && mkdir ext
  $ printf 'type t = A | B\ntype u\nval f : t -> int\nval mk : unit -> u\nval unused : int\n' > ext/ext.mli
  $ ocamlc -c ext/ext.mli
  $ printf 'module A = Mylib__A\nmodule B = Mylib__B\n' > mylib.ml
  $ printf 'let x = Ext.f Ext.A\n' > mylib__A.ml
  $ printf 'let y = A.x + 1\nlet v = Ext.mk ()\n' > mylib__B.ml
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ ocamlc -c -I ext -no-alias-deps -open Mylib mylib__A.ml mylib__B.ml
  $ same \
  >   -- ocamlc -c -I . -no-alias-deps -w -49 -o mylib.cmo mylib.ml \
  >   -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__A.cmo mylib__A.ml \
  >   -- ocamlc -c -I . -I ext -no-alias-deps -open Mylib -o mylib__B.cmo mylib__B.ml
  same
  $ cat one.mlo
  module Ext :
  sig
    type t =
      | A 
      | B [@otterface.unused ]
    type u
    val f : t -> int
    val mk : unit -> u
  end
  $ cd ..

A sibling named like a Stdlib module shadows it as a member too; a unit only
-H provides stays a unit of its own, which the unit cannot name, and so does
the mock of A, which names it.

  $ mkdir sibling && cd sibling
  $ printf 'type t = int\nval unused : int\n' > option.mli
  $ printf 'val f : Option.t -> unit\n' > a.mli
  $ ocamlc -c option.mli a.mli
  $ printf 'let g = A.f\nlet o = Option.unused\n' > foo.ml
  $ same -- ocamlc -c -I . foo.ml
  same
  $ cat one.mlo
  module Option : sig type t val unused : int end
  module A : sig val f : Option.t -> unit end
  $ mkdir h lib
  $ mv option.mli option.cmi h/ && rm a.cmi && mv a.mli lib/
  $ (cd lib && ocamlc -c -I ../h a.mli)
  $ printf 'let g = A.f\nlet o = Option.some 1\n' > hfoo.ml
  $ same -- ocamlc -c -I lib -H h hfoo.ml
  same
  $ cat one.mlo
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end
  module Stdlib__Option : sig val some : 'a -> 'a option end
  $ cd ..

Translation looks up CamlinternalLazy by its unit name: it stays a unit of
its own, as does every mock of the standard library, with --mock-stdlib
too.

  $ mkdir lazy && cd lazy
  $ printf 'let x = lazy (print_endline "x")\nlet () = Lazy.force x\n' > foo.ml
  $ same -- ocamlc -c foo.ml
  same
  $ same --mock-stdlib -- ocamlc -c foo.ml
  same
  $ cd ..

An alias module that also holds a type its unit names, and aliases that
unit: no signature can hold both in order.

  $ mkdir cycle && cd cycle
  $ printf 'module H = Mylib__H\ntype t = int\n' > mylib.ml
  $ printf 'val f : Mylib.t -> int\n' > mylib__H.mli
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ ocamlc -c -no-alias-deps mylib__H.mli
  $ printf 'let n = Mylib.H.f 1\n' > user.ml
  $ otterface --one-mock-unit -- ocamlc -c -I . -no-alias-deps user.ml
  otterface: error: --one-mock-unit: the interfaces of Mylib -> Mylib__H -> Mylib name each other through module aliases in a way no single signature can hold; run otterface without it
  [1]
  $ otterface -- ocamlc -c -I . -no-alias-deps user.ml
  module Mylib : sig module H = Mylib__H type t = int end
  module Mylib__H : sig val f : Mylib.t -> int end
  $ cd ..

The unit's name is reserved.

  $ printf 'let x = 1\n' > otterface_mocks.ml
  $ otterface --one-mock-unit -- ocamlc -c otterface_mocks.ml
  otterface: error: --one-mock-unit: the unit Otterface_mocks is named Otterface_mocks or imports it
  [1]
