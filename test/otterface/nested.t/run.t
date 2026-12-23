A submodule named like a Stdlib module, before an item naming that module's
type, as re's Pmark does. Printed as a whole, the submodule's signature
would spell the type Stdlib.Set.Make(Int).t in a check, whose load path
holds stdlib.cmi, and Set.Make(Int).t in the reference: the facts print
every item on its own, at every depth.

  $ cat > setsh.ml <<'EOF'
  > module Set = struct
  >   module Set = Set.Make (Int)
  >   include Set
  > end
  > EOF
  $ otterface -o setsh.mlo -- ocamlc -c setsh.ml
  $ grep "^module" setsh.mlo
  module Stdlib__Int : sig type t = int val compare : int -> int -> int end
  module Stdlib__Seq : sig type 'a t end
  module Stdlib__Set :

The same inside a functor's result, and in a module type.

  $ cat > fsh.ml <<'EOF'
  > module F (X : sig type t end) = struct
  >   module Set = struct
  >     module Set = Set.Make (Int)
  >     include Set
  >   end
  > end
  > module type S = sig
  >   module Set : sig
  >     module Set : sig end
  >     type t = Stdlib.Set.Make(Int).t
  >   end
  > end
  > EOF
  $ otterface -o fsh.mlo -- ocamlc -c fsh.ml
  $ grep "^module" fsh.mlo
  module Stdlib__Int : sig type t = int val compare : int -> int -> int end
  module Stdlib__Seq : sig type 'a t end
  module Stdlib__Set :
