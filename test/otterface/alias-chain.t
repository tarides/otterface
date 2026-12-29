A dependency names a type through an alias that leads to another alias
module. The units the mocks need are found by resolving each alias through
the alias map of the unit it leads to, not in an empty environment, where
the chain stops at the first alias module.

Nested alias modules, as dune's (include_subdirs qualified) makes them:
Lib.Template.Row_type is Lib__Template.Row_type, an alias of
Lib__Template__Row_type.

  $ mkdir lib
  $ printf 'module Error = Lib__Error\nmodule Template = Lib__Template\n' > lib/lib.ml
  $ printf 'module Row_type = Lib__Template__Row_type\n' > lib/lib__Template.ml
  $ printf 'type any\n' > lib/lib__Template__Row_type.mli
  $ printf 'type t = { typ : Lib.Template.Row_type.any }\nval typ : t -> Lib.Template.Row_type.any\n' > lib/lib__Error.mli
  $ (cd lib && ocamlc -c -no-alias-deps -w -49 lib.ml lib__Template.ml && ocamlc -c lib__Template__Row_type.mli lib__Error.mli)
  $ printf 'let _ = Lib.Error.typ\n' > user.ml
  $ otterface -o user.mlo -- ocamlc -c -I lib user.ml
  $ cat user.mlo
  module Lib :
  sig module Error = Lib__Error module Template = Lib__Template end
  module Lib__Template : sig module Row_type = Lib__Template__Row_type end
  module Lib__Template__Row_type : sig type any end
  module Lib__Error : sig type t val typ : t -> Lib.Template.Row_type.any end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks user.ml && echo sound
  sound

A main module written by hand and compiled with -open Y__: its
"module Basic = Basic" is stored as Y__.Basic, an alias of Y__Basic.

  $ mkdir y g
  $ printf 'module Basic = Y__Basic\n' > y/y__.ml
  $ printf 'type t\n' > y/y__Basic.mli
  $ printf 'module Basic = Basic\n' > y/y.mli
  $ (cd y && ocamlc -c -no-alias-deps -w -49 y__.ml && ocamlc -c y__Basic.mli && ocamlc -c -no-alias-deps -open Y__ y.mli)
  $ printf 'val x : Y.Basic.t\n' > g/g.mli
  $ ocamlc -c -I y g/g.mli
  $ printf 'let _ = G.x\n' > user2.ml
  $ otterface -o user2.mlo -- ocamlc -c -I y -I g user2.ml
  $ cat user2.mlo
  module Y__ : sig module Basic = Y__Basic end
  module Y : sig module Basic = Y__.Basic end
  module Y__Basic : sig type t end
  module G : sig val x : Y.Basic.t end
  $ mockerface user2.mlo -o mocks2
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks2 user2.ml && echo sound
  sound
