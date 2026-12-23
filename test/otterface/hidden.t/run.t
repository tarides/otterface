Units using an interface in which a later declaration hides an item still
referred to after it: the mocks and the .mlo rename it with a destructive
substitution (see test/mockerface/hidden.t).

  $ mkdir ext
  $ cat > ext/c.mli <<'EOF'
  > module S : sig
  >   type t
  >   val make : unit -> t
  >   module G : sig
  >     type s := t
  >     type t
  >     val create : s -> t
  >     val size : t -> int
  >   end
  > end
  > EOF
  $ cat > ext/sh.mli <<'EOF'
  > module type S = sig val r : exn -> int end
  > type nonrec exn = exn
  > include S
  > EOF
  $ ocamlc -c ext/c.mli ext/sh.mli
  $ echo 'let n = C.S.G.(size (create (C.S.make ())))' > a.ml
  $ otterface -o a.mlo -- ocamlc -c -I ext a.ml
  $ cat a.mlo
  module C :
  sig
    module S :
    sig
      type t
      val make : unit -> t
      module G :
      sig type t_0 := t type t val create : t_0 -> t val size : t -> int end
    end
  end
  $ echo 'let n = Sh.r Not_found' > b.ml
  $ otterface -o b.mlo -- ocamlc -c -I ext b.ml
  $ cat b.mlo
  module Sh : sig type exn_0 := exn val r : exn_0 -> int end

A library of both: the mocks of each unit are merged, substitutions
included.

  $ otterface -o lib.mlo -- ocamlc -c -I ext a.ml -- ocamlc -c -I ext b.ml
  $ cat lib.mlo
  module C :
  sig
    module S :
    sig
      type t
      val make : unit -> t
      module G :
      sig type t_0 := t type t val create : t_0 -> t val size : t -> int end
    end
  end
  module Sh : sig type exn_0 := exn val r : exn_0 -> int end
  $ mockerface lib.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks a.ml b.ml && echo compiles
  compiles
