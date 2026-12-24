An item hidden by a later declaration of the same name, but still referred
to after it, would print as t/2, M/2.t or T/2, which does not parse. The
mock renames it before the declaration that hides it, with a destructive
substitution that leaves no trace in the compiled interface.

A local substitution, as in re's Compile:

  $ mkdir real
  $ cat > real/c.mli <<'EOF'
  > module S : sig
  >   type t
  >   module G : sig
  >     type s := t
  >     type t
  >     val create : s -> t
  >   end
  > end
  > EOF

The predefined exn, hidden by an alias of itself, as in ppx_deriving's
runtime:

  $ cat > real/sh.mli <<'EOF'
  > module type S = sig val r : exn -> int end
  > type nonrec exn = exn
  > include S
  > EOF

A module, a module type and the type of a class type, hidden in a
submodule. The module is also the target of an alias and the owner of a
type re-exported with its definition:

  $ cat > real/m.mli <<'EOF'
  > module M : sig type t = A type r = int ref end
  > module type S = sig
  >   val x : M.t
  >   val y : M.r
  >   module A = M
  >   type u = M.t = A
  >   val z : u
  > end
  > module N : sig module M : sig end include S end
  > EOF
  $ cat > real/mt.mli <<'EOF'
  > module type T = sig type t end
  > module type S = sig module X : T end
  > module N : sig module type T = sig end include S end
  > EOF
  $ cat > real/ct.mli <<'EOF'
  > class type c = object method m : int end
  > module type S = sig val x : c end
  > module N : sig class type c = object end include S end
  > EOF

A recursive type referring both to itself and to the outer type of the
same name: the group itself refers to the new name, and so does what comes
after it.

  $ cat > real/ns.mli <<'EOF'
  > module type S = sig
  >   type u
  >   module M : sig type t = { x : t; y : u } val v : t end
  > end
  > type t
  > include S with type u := t
  > EOF

The same type group, with a later item hiding the group's own type: the
group and that item are renamed together, or the item's reference to the
group would go unnoticed.

  $ cat > real/rg.mli <<'EOF'
  > module type S = sig
  >   type u
  >   module M : sig
  >     type t = { x : t; y : u }
  >     module type T = sig val v : t end
  >     module P : sig type t include T end
  >   end
  > end
  > type t
  > include S with type u := t
  > EOF

A type hidden by a re-export of itself: its constructors are still written
A, after the type that re-exports it.

  $ cat > real/rx.mli <<'EOF'
  > type t = A | B
  > module type S = sig val v : t end
  > module N : sig type nonrec t = t = A | B val w : t include S end
  > EOF

  $ for f in c sh m mt ct ns rg rx; do ocamlc -c real/$f.mli 2>/dev/null; done
  $ mockerface real/*.cmi -o mocks
  $ cat mocks/c.mli mocks/sh.mli
  module S :
  sig type t module G : sig type t_0 := t type t val create : t_0 -> t end end
  module type S  = sig val r : exn -> int end
  type exn_0 := exn
  type nonrec exn = exn
  val r : exn_0 -> int
  $ cat mocks/m.mli mocks/mt.mli mocks/ct.mli
  module M : sig type t =
                   | A  type r = int ref end
  module type S  =
    sig val x : M.t val y : M.r module A = M type u = M.t =
                                               | A  val z : u end
  module N :
  sig
    module M_0 := M
    module M : sig  end
    val x : M_0.t
    val y : M_0.r
    module A = M_0
    type u = M_0.t =
      | A 
    val z : u
  end
  module type T  = sig type t end
  module type S  = sig module X : T end
  module N :
  sig module type T_0 := T module type T  = sig  end module X : T_0 end
  class type c = object method  m : int end
  module type S  = sig val x : c end
  module N : sig type c_0 := c class type c = object  end val x : c_0 end
  $ cat mocks/rg.mli mocks/rx.mli
  module type S  =
    sig
      type u
      module M :
      sig
        type t = {
          x: t ;
          y: u }
        module type T  = sig val v : t end
        module P : sig type t_0 := t type t val v : t_0 end
      end
    end
  type t
  module M :
  sig
    type t_0 := t
    type t = {
      x: t ;
      y: t_0 }
    module type T  = sig val v : t end
    module P : sig type t_1 := t type t val v : t_1 end
  end
  type t =
    | A 
    | B 
  module type S  = sig val v : t end
  module N :
  sig type t_0 := t type nonrec t = t =
                      | A 
                      | B  val w : t val v : t_0 end
  $ cat mocks/ns.mli
  module type S  =
    sig type u module M : sig type t = {
                                x: t ;
                                y: u } val v : t end end
  type t
  module M : sig type t_0 := t type t = {
                                 x: t ;
                                 y: t_0 } val v : t end

Each mock is equivalent to its real interface, and prints again
identically.

  $ faithful -I real mocks/*.cmi
  8 interfaces, 0 not equivalent to their mock
  $ mockerface mocks/*.cmi -o again
  $ for f in c sh m mt ct ns rg rx; do cmp -s mocks/$f.mli again/$f.mli || echo "$f differs"; done

Stubs and hooks rename with an alias, an item of the structure, since a
structure has no destructive substitution. What they print themselves
names the alias too: the module alias, the dummies and their annotations,
the hooks' types. Only values with no dummy at all (an object, a recursive
record) get a warning.

  $ mockerface --stubs real/*.cmi -o stubs 2>&1 | tr -d '\r'
  mockerface: warning: no value for Ct.N.x : c_0; it raises Assert_failure when Ct is initialised
  mockerface: warning: no value for Ns.M.v : t; it raises Assert_failure when Ns is initialised
  mockerface: warning: no value for Rg.M.P.v : t_1; it raises Assert_failure when Rg is initialised
  $ mockerface --hooks real/*.cmi -o hooks 2>&1 | tr -d '\r'
  mockerface: warning: no value for Ct.N.x : c_0; it raises Assert_failure when Ct is initialised, unless Mockerface_hooks__Ct.N.X.value is set first
  mockerface: warning: no value for Ns.M.v : t; it raises Assert_failure when Ns is initialised, unless Mockerface_hooks__Ns.M.V.value is set first
  mockerface: warning: no value for Rg.M.P.v : t_1; it raises Assert_failure when Rg is initialised, unless Mockerface_hooks__Rg.M.P.V.value is set first
  $ sed -n '/^module N/,$p' stubs/m.ml
  module N = struct
  module M_0 = M
  module M = struct
  end
  let x = M_0.A
  let (y : M_0.r) = { Stdlib.contents = 0 }
  module A = M_0
  type u = M_0.t = A
  let z = A
  end
  $ grep t_0 stubs/ns.ml
  type nonrec t_0 = t
  type t = { x : t; y : t_0; }
