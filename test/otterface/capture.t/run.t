Removing a declaration must not let a name elsewhere in the mocks resolve
to another type of the same name: without Bar.extension_constructor, the
argument of B would be OCaml's predefined extension_constructor, and the
mock would still compile. Each real interface must match its mock, so the
type stays (abstract).

  $ cat > bar.mli <<'EOF'
  > type extension_constructor = E
  > type t = B of extension_constructor
  > val x : t
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let y = match Bar.x with Bar.B _ -> 0\n' > foo.ml
  $ otterface -- ocamlc -c -I . foo.ml
  module Bar :
  sig
    type extension_constructor
    type t =
      | B of extension_constructor 
    val x : t
  end
