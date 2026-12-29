A main module written by hand, compiled with -open Lib__, that applies a
functor of its library. The .cmi files store paths normalized to their
units (Lib__F.Make(X).t, Lib__S.call), and Printtyp would write Lib__F as
Lib.F whenever Lib.F is an alias of Lib__F: inside Lib, a path to the unit
being defined; inside Lib__F, a dependency on Lib that its real interface
does not have, and a cycle, since Lib depends on Lib__F. A unit that an
interface does not import is hidden while it is printed.

  $ mkdir lib
  $ printf 'module F = Lib__F\nmodule S = Lib__S\n' > lib/lib__.ml
  $ printf 'type call\n' > lib/lib__S.mli
  $ printf 'module C = struct include S end\nmodule Make (X : sig end) : sig type t end = struct type t = int end\n' > lib/lib__F.ml
  $ printf 'module S = S\nmodule F = F\nmodule G (X : sig end) = F.Make (X)\n' > lib/lib.ml
  $ (cd lib && ocamlc -c -no-alias-deps -w -49 lib__.ml && ocamlc -c lib__S.mli && ocamlc -c -no-alias-deps -open Lib__ lib__F.ml lib.ml)
  $ printf 'module H = Lib.G (struct end)\nlet f (x : H.t) (y : Lib.F.C.call) = (x, y)\n' > user.ml
  $ otterface -o user.mlo -- ocamlc -c -I lib user.ml
  $ cat user.mlo
  module Lib__ : sig module F = Lib__F end
  module Lib :
  sig module F = Lib__.F module G : (X : sig  end) -> sig type t end end
  module Lib__F : sig module C : sig type call end end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks user.ml && echo sound
  sound

Mockerface prints the same .cmi files the same way.

  $ mockerface -I lib lib/lib.cmi lib/lib__F.cmi -o whole
  $ cat whole/lib.mli whole/lib__F.mli
  module S = Lib__.S
  module F = Lib__.F
  module G : (X : sig  end) -> sig type t = Lib__F.Make(X).t end
  module C : sig type call = Lib__S.call end
  module Make : (X : sig  end) -> sig type t end
