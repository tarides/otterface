A unit of a dune-style wrapped library: it reaches its sibling through the
alias module, opened with -open. The alias module is mocked like any
dependency.

  $ cat > mylib__Helper.mli <<'EOF'
  > val greet : string -> string
  > val unused : int
  > EOF
  $ cat > mylib.ml <<'EOF'
  > module Helper = Mylib__Helper
  > module Other = Mylib__Other
  > EOF
  $ ocamlc -c mylib__Helper.mli
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ printf 'let s = Helper.greet "x"\n' > mylib__User.ml
  $ otterface -o user.mlo -- ocamlc -c -I . -no-alias-deps -open Mylib -o mylib__User.cmo mylib__User.ml
  $ cat user.mlo
  module Mylib : sig module Helper = Mylib__Helper end
  module Mylib__Helper : sig val greet : string -> string end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -no-alias-deps -open Mylib -o mylib__User.cmo mylib__User.ml && echo sound
  sound
