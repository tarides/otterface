A unit of an executable over compiler-libs, given the command dune runs
(dune rules): its flags, warnings and object directory. The seeded mock of
Ident does not compile (seeding breaks the Hashtbl.Make inside it), nor do
those of Stdlib__Format and Identifiable: each is taken whole, alone, and
the others start seeded or outlined.

  $ W=$OCAML_WHERE
  $ echo 'let p = Path.name (Path.Pident (Ident.create_local "x"))' > main.ml
  $ mkdir objs
  $ otterface -v -o main.mlo -- ocamlc \
  >   -w @1..3@5..28@31..39@43@46..47@49..57@61..62@67@69-40 \
  >   -strict-sequence -strict-formats -short-paths -keep-locs -g -bin-annot \
  >   -bin-annot-occurrences -I objs -I "$W/compiler-libs" -no-alias-deps \
  >   -opaque -o objs/dune__exe__Main.cmo -c -impl main.ml 2>&1 |
  >   grep -e whole -e starting
  otterface: taking Ident whole: its seeded or outlined mock fails
  otterface: taking Stdlib__Format whole: its seeded or outlined mock fails
  otterface: taking Identifiable whole: its seeded or outlined mock fails
  otterface: starting from 17 mocks (seeded, outlined, except Identifiable, Stdlib__Format, Ident)
  $ cat main.mlo
  module Ident : sig type t val create_local : string -> t end
  module Path :
  sig
    type t =
      | Pident of Ident.t 
      | Pdot of t * string [@otterface.unused ]
      | Papply of t * t [@otterface.unused ]
      | Pextra_ty of t * extra_ty [@otterface.unused ]
    and extra_ty
    val name : ?paren:(string -> bool) -> t -> string
  end

It is sound: the unit compiles against its mocks alone, with only Stdlib
itself real.

  $ mockerface main.mlo -o mocks
  $ mkdir real
  $ cp "$W/stdlib.cmi" "$W/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks -strict-sequence \
  >   -strict-formats -short-paths -no-alias-deps -o main.cmo main.ml && echo sound
  sound

Most candidates are rejected before compiling, on a name they leave
unbound. With OTTERFACE_VERIFY_UNBOUND, each is compiled anyway and must
fail the check: the outerface is the same.

  $ OTTERFACE_VERIFY_UNBOUND=1 otterface -o verified.mlo -- ocamlc \
  >   -w @1..3@5..28@31..39@43@46..47@49..57@61..62@67@69-40 \
  >   -strict-sequence -strict-formats -short-paths -keep-locs -g -bin-annot \
  >   -bin-annot-occurrences -I objs -I "$W/compiler-libs" -no-alias-deps \
  >   -opaque -o objs/dune__exe__Main.cmo -c -impl main.ml &&
  >   cmp main.mlo verified.mlo && echo same
  same
