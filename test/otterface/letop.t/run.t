Binding operators and rebound exceptions resolve names too: with both
modules opened, the unit uses Aa's ( let* ) and Aa's Oops.

  $ for m in zz aa; do
  >   printf 'val ( let* ) : int option -> (int -> int option) -> int option\nexception Oops\n' > $m.mli
  > done
  $ ocamlc -c zz.mli aa.mli
  $ cat > foo.ml <<'EOF'
  > open Zz
  > open Aa
  > let x = let* y = Some 1 in Some y
  > exception E = Oops
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Aa :
  sig
    val ( let* ) : int option -> (int -> int option) -> int option
    exception Oops 
  end
  module Zz : sig  end
