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
submodule:

  $ cat > real/m.mli <<'EOF'
  > module M : sig type t = A end
  > module type S = sig val x : M.t end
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

  $ for f in c sh m mt ct ns; do ocamlc -c real/$f.mli 2>/dev/null; done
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
                   | A  end
  module type S  = sig val x : M.t end
  module N : sig module M_0 := M module M : sig  end val x : M_0.t end
  module type T  = sig type t end
  module type S  = sig module X : T end
  module N :
  sig module type T_0 := T module type T  = sig  end module X : T_0 end
  class type c = object method  m : int end
  module type S  = sig val x : c end
  module N : sig type c_0 := c class type c = object  end val x : c_0 end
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
  6 interfaces, 0 not equivalent to their mock
  $ mockerface mocks/*.cmi -o again
  $ for f in c sh m mt ct ns; do cmp -s mocks/$f.mli again/$f.mli || echo "$f differs"; done

Stubs and hooks. The stubs of a structure rename with an alias, since a
structure has no destructive substitution. A dummy whose constructor is no
longer reachable by name (M.A inside N) is not built; a hook whose type
names a hidden item is not generated.

  $ mockerface --stubs real/*.cmi -o stubs 2>&1 | tr -d '\r'
  mockerface: warning: no value for Ct.N.x : c/2; it raises Assert_failure when Ct is initialised
  mockerface: warning: no value for M.N.x : M/2.t; it raises Assert_failure when M is initialised
  mockerface: warning: no value for Ns.M.v : t; it raises Assert_failure when Ns is initialised
  $ mockerface --hooks real/*.cmi -o hooks 2>&1 | tr -d '\r'
  mockerface: warning: no hook for C.S.G.create : t/2 -> t (its type names a shadowed identifier); it raises Assert_failure when called
  mockerface: warning: no hook for Ct.N.x : c/2 (its type names a shadowed identifier), and no value; it raises Assert_failure when Mockerface_hooks__Ct is initialised
  mockerface: warning: no hook for M.N.x : M/2.t (its type names a shadowed identifier), and no value; it raises Assert_failure when Mockerface_hooks__M is initialised
  mockerface: warning: no value for Ns.M.v : t; it raises Assert_failure when Ns is initialised, unless Mockerface_hooks__Ns.M.V.value is set first
  mockerface: warning: no hook for Sh.r : exn/2 -> int (its type names a shadowed identifier); it raises Assert_failure when called
  $ grep t_0 stubs/ns.ml
  type t_0 = t
  type t = { x : t; y : t_0; }
