An alias that is the result of an arrow needs its parentheses: without
them, 'a -> < m : 'b > as 'b reads as ('a -> < m : 'b >) as 'b, another
type. Pprintast drops them; the mock keeps them.

  $ mkdir real
  $ cat > real/a.mli <<'EOF'
  > val f : 'a -> (< m : 'b > as 'b)
  > val g : x:int -> ?y:int -> (< n : 'b -> unit > as 'b)
  > module type S = sig type t end
  > val h : (module S) -> ([> `A of 'a ] as 'a)
  > val i : ((< m : 'b > as 'b) -> int) -> int -> (< m : 'c > as 'c)
  > EOF
  $ ocamlc -c real/a.mli
  $ mockerface real/a.cmi -o mocks --stubs
  $ cat mocks/a.mli
  val f : 'a -> ((< m: 'b   >  as 'b))
  val g : x:int -> ?y:int -> ((< n: 'a -> unit   >  as 'a))
  module type S  = sig type t end
  val h : (module S) -> (([> `A of 'a ] as 'a))
  val i : ((< m: 'a   >  as 'a) -> int) -> int -> ((< m: 'b   >  as 'b))
  $ faithful -I real mocks/a.cmi
  1 interfaces, 0 not equivalent to their mock

Printed again from the mock's interface, it is the same text.

  $ mockerface mocks/a.cmi -o again
  $ diff mocks/a.mli again/a.mli && echo same
  same
