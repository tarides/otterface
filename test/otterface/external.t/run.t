A unit whose signature copies an external of a C function from a
dependency. include and module type of copy the item itself into the unit's
signature, so the mock must keep the external: a val would change the
unit's signature. The .mlo keeps it too; mockerface turns it into a val
when it mocks the .mlo, so that the mocks never need the C function.

  $ cat > a.mli <<'EOF'
  > external f : int -> int = "c_f"
  > external g : float -> float = "c_g_byte" "c_g" [@@unboxed] [@@noalloc]
  > val v : int
  > EOF
  $ ocamlc -c a.mli
  $ echo 'include A' > b.ml
  $ otterface -o b.mlo -- ocamlc -c b.ml
  $ cat b.mlo
  module A :
  sig
    external f : int -> int = "c_f"
    external g : float -> float = "c_g_byte" "c_g"[@@unboxed ][@@noalloc ]
    val v : int
  end
  $ mockerface b.mlo -o mocks
  $ cat mocks/a.mli
  val f : int -> int
  val g : float -> float
  val v : int
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks b.ml && echo compiles
  compiles

  $ echo 'module type S = module type of A' > c.ml
  $ otterface -o c.mlo -- ocamlc -c c.ml
  $ cat c.mlo
  module A :
  sig
    external f : int -> int = "c_f"
    external g : float -> float = "c_g_byte" "c_g"[@@unboxed ][@@noalloc ]
    val v : int
  end

A unit of the standard library.

  $ echo 'include Bytes' > d.ml
  $ otterface -o d.mlo -- ocamlc -c d.ml
  $ grep -c 'external' d.mlo
  9
