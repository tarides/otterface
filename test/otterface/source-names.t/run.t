--source-names prints modules under the names sources use, for reading.
A unit of the standard library takes its name in Stdlib, which every unit
opens.

  $ cat > foo.ml <<'EOF'
  > let l = List.map succ [ 1 ]
  > let () = Printf.printf "%d\n" (List.length l)
  > EOF
  $ otterface --source-names -- ocamlc -c foo.ml
  module List :
  sig val length : 'a list -> int val map : ('a -> 'b) -> 'a list -> 'b list
  end
  module Printf : sig val printf : ('a, out_channel, unit) format -> 'a end

With --mock-stdlib, they are printed in place of Stdlib's aliases.

  $ otterface --source-names --mock-stdlib -- ocamlc -c foo.ml | sed -n '/^module Stdlib :/,/^end/p'
  module Stdlib :
  sig
    external succ : int -> int = "%succint"
    type out_channel
    type ('a, 'b, 'c, 'd, 'e, 'f) format6 =
      ('a, 'b, 'c, 'd, 'e, 'f) CamlinternalFormatBasics.format6
    type ('a, 'b, 'c, 'd) format4 = ('a, 'b, 'c, 'c, 'c, 'd) format6
    type ('a, 'b, 'c) format = ('a, 'b, 'c, 'c) format4
    module List :
    sig val length : 'a list -> int val map : ('a -> 'b) -> 'a list -> 'b list
    end
    module Printf : sig val printf : ('a, out_channel, unit) format -> 'a end
  end

A unit that a module alias names, as in a dune-style wrapped library, is
printed in place of the alias.

  $ mkdir wrapped && cd wrapped
  $ cat > mylib__Helper.mli <<'EOF'
  > val greet : string -> string
  > val unused : int
  > EOF
  $ printf 'module Helper = Mylib__Helper\nmodule Other = Mylib__Other\n' > mylib.ml
  $ ocamlc -c mylib__Helper.mli
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ printf 'let s = Helper.greet "x"\n' > mylib__User.ml
  $ otterface --source-names -- ocamlc -c -I . -no-alias-deps -open Mylib -o mylib__User.cmo mylib__User.ml
  module Mylib : sig module Helper : sig val greet : string -> string end end
  $ cd ..

A path to a renamed unit is rewritten: Bar's mock names Stdlib__Digest,
since Bar shadows Stdlib.

  $ mkdir shadow && cd shadow
  $ cat > bar.mli <<'EOF'
  > module Stdlib : sig val x : int end
  > type h = (string * Digest.t) list
  > val v : h
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let n = List.map snd Bar.v\n' > foo.ml
  $ otterface --source-names -- ocamlc -c -I . foo.ml
  module Digest : sig type t end
  module Bar : sig type h = (string * Digest.t) list val v : h end
  module List : sig val map : ('a -> 'b) -> 'a list -> 'b list end
  $ cd ..

A unit of the standard library keeps its unit name when another module has
its name: here Option is a unit only -H provides.

  $ mkdir clash && cd clash
  $ mkdir h lib
  $ printf 'type t = int\n' > h/option.mli
  $ (cd h && ocamlc -c option.mli)
  $ printf 'val f : Option.t -> unit\n' > lib/a.mli
  $ (cd lib && ocamlc -c -I ../h a.mli)
  $ printf 'let g = A.f\nlet o = Option.some 1\n' > foo.ml
  $ otterface --source-names -- ocamlc -c -I lib -H h foo.ml
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end
  module Stdlib__Option : sig val some : 'a -> 'a option end
  $ cd ..

A path that the place of an inlined unit would capture is qualified: in
Helper, Seq is Stdlib's, while Mylib binds a Seq of its own before.

  $ mkdir qualify && cd qualify
  $ printf 'type t = int\n' > mylib__Seq.mli
  $ printf "val f : 'a Stdlib.Seq.t -> unit\n" > mylib__Helper.mli
  $ printf 'module Seq = Mylib__Seq\nmodule Helper = Mylib__Helper\n' > mylib.ml
  $ ocamlc -c mylib__Seq.mli mylib__Helper.mli
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ printf 'let x : Seq.t = 1\nlet () = Helper.f Stdlib.Seq.empty\n' > mylib__User.ml
  $ otterface --source-names -- ocamlc -c -I . -no-alias-deps -open Mylib -o mylib__User.cmo mylib__User.ml
  module Mylib :
  sig
    module Seq : sig type t = int end
    module Helper : sig val f : 'a Stdlib.Seq.t -> unit end
  end
  module Seq : sig type 'a t val empty : 'a t end
  $ cd ..

When it cannot be qualified, the unit is not inlined: Helper names the
global Ext, which Mylib's own Ext would capture.

  $ mkdir demote && cd demote
  $ printf 'type t\n' > ext.mli
  $ printf 'val x : int\n' > mylib__Ext.mli
  $ printf 'val g : Ext.t -> unit\n' > mylib__Helper.mli
  $ printf 'module Ext = Mylib__Ext\nmodule Helper = Mylib__Helper\n' > mylib.ml
  $ ocamlc -c ext.mli mylib__Ext.mli mylib__Helper.mli
  $ ocamlc -c -no-alias-deps -w -49 mylib.ml
  $ printf 'let y = Ext.x\nlet g = Helper.g\n' > mylib__User.ml
  $ otterface --source-names -- ocamlc -c -I . -no-alias-deps -open Mylib -o mylib__User.cmo mylib__User.ml
  module Ext : sig type t end
  module Mylib__Helper : sig val g : Ext.t -> unit end
  module Mylib :
  sig module Ext : sig val x : int end module Helper = Mylib__Helper end
  $ cd ..

A module that a unit's own signature binds is not renamed: Bar's
Stdlib__List is its own.

  $ mkdir local && cd local
  $ cat > bar.mli <<'EOF'
  > module Stdlib__List : sig type t end
  > val v : Stdlib__List.t
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let v = Bar.v\nlet n = List.length []\n' > foo.ml
  $ otterface --source-names -- ocamlc -c -I . foo.ml
  module Bar :
  sig module Stdlib__List : sig type t end val v : Stdlib__List.t end
  module List : sig val length : 'a list -> int end
  $ cd ..

A unit that two aliases name is printed in place of the first; the second
names it by its new path.

  $ mkdir twice && cd twice
  $ printf 'val x : int\nval y : int\n' > w__U.mli
  $ printf 'module A = W__U\nmodule B = W__U\n' > w.ml
  $ ocamlc -c w__U.mli
  $ ocamlc -c -no-alias-deps -w -49 w.ml
  $ printf 'let s = W.A.x + W.B.y\n' > foo.ml
  $ otterface --source-names -- ocamlc -c -I . -no-alias-deps foo.ml
  module W : sig module A : sig val x : int val y : int end module B = W.A end
  $ cd ..
