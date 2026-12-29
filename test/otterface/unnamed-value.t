A dependency holding a value no source can name, as ppx_deriving_yojson
makes one (it binds its functions again under a variable named _): the
value is dropped from the mock, since no unit can use it, and the rest is
mocked as usual.

  $ binary_ast _ under.mli && ocamlc -c under.mli
  $ printf 'include module type of Under\ntype t = A | B\nval name : t -> string\n' > dep.mli
  $ ocamlc -c dep.mli
  $ ocamlc -i dep.mli
  val _ : int
  type t = A | B
  val name : t -> string
  $ printf 'let s = Dep.name Dep.A\n' > user.ml
  $ otterface -o user.mlo -- ocamlc -c user.ml
  $ cat user.mlo
  module Dep :
  sig type t =
        | A 
        | B [@otterface.unused ] val name : t -> string end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks user.ml && echo sound
  sound
