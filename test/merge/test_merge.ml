(* Mock.merge on two mocks of one interface, each pruned another way: the
   merge keeps what either demands, in the real interface's order. *)

open Otterface_sig
open Otterface_outer

let real =
  {|type t = A | B
type v = A | B
type w = v = A | B
type +!'a q
val x : int
val y : int
module type S = sig val s : int end
module N : sig
  type n = C | D
  val z : int
  module Deep : sig val d : int val e : int end
end
type a = A1 of b and b = B1 of a
exception E
module F (X : sig end) : sig val fx : int val fy : int end
|}

(* Pruned one way. *)
let mock_a =
  {|type t = A | B
type v = A | B
type w = A | B
type +'a q
val x : int
module type S
module N : sig val z : int module Deep : sig val d : int end end
type a
module F (X : sig end) : sig val fx : int end
|}

(* Pruned another way. *)
let mock_b =
  {|type t
type v = A | B
type w = v
type !'a q
module type S = sig val s : int end
module N : sig type n = C | D module Deep : sig val e : int end end
type b
exception E
module F (X : sig end) : sig val fy : int end
|}

(* What either demands, in the real order: [y] is in neither; [a] and [b]
   stay abstract, in their group; the abstract [q] has both annotations. *)
let union =
  {|type t = A | B
type v = A | B
type w = v = A | B
type +!'a q
val x : int
module type S = sig val s : int end
module N : sig
  type n = C | D
  val z : int
  module Deep : sig val d : int val e : int end
end
type a and b
exception E
module F (X : sig end) : sig val fx : int val fy : int end
|}

let parse text = Parse.interface (Lexing.from_string text)

let () =
  let dir = Filename.concat (Sys.getcwd ()) "real" in
  Mockdir.mkdir_p dir;
  Mockdir.write (Filename.concat dir "x.mli") real;
  if
    Ocamlc.run ~quiet:false "ocamlc"
      [ "-c"; "-nocwd"; Filename.concat dir "x.mli" ]
    <> 0
  then exit 1;
  Mockdir.init_load_path [ dir ];
  let m = Mock.load (Filename.concat dir "x.cmi") in
  let a = Mock.with_signature m (parse mock_a)
  and b = Mock.with_signature m (parse mock_b) in
  let text m = Mock.text m in
  let merged = Mock.merge a b in
  let expected = Mock.with_signature m (parse union) in
  if text merged <> text expected then begin
    prerr_string
      ("merge differs:\n--- expected\n" ^ text expected ^ "--- found\n"
     ^ text merged);
    exit 1
  end;
  (* Merging is symmetric up to which mock gives a shared item. *)
  if text (Mock.merge b a) <> text expected then begin
    prerr_string ("merge b a differs:\n" ^ text (Mock.merge b a));
    exit 1
  end;
  (* A mock merged with itself is unchanged. *)
  if text (Mock.merge a a) <> text a then begin
    prerr_string ("merge a a differs:\n" ^ text (Mock.merge a a));
    exit 1
  end

(* A value of an inferred signature, whose type shares two nodes: one mock
   keeps one alias, the other the other; the merge keeps both. *)
let () =
  let dir = Filename.concat (Sys.getcwd ()) "shared" in
  Mockdir.mkdir_p dir;
  Mockdir.write
    (Filename.concat dir "y.ml")
    "let h a b c d = (a = 1 && b = 1 && a = b, c = \"\" && d = \"\" && c = d)\n";
  if
    Ocamlc.run ~quiet:false "ocamlc"
      [ "-c"; "-nocwd"; Filename.concat dir "y.ml" ]
    <> 0
  then exit 1;
  Mockdir.init_load_path [ dir ];
  let m = Mock.load (Filename.concat dir "y.cmi") in
  let map f (m : Mock.t) =
    Mock.with_signature m
      (List.map
         (fun (item : Parsetree.signature_item) ->
           match item.psig_desc with
           | Psig_value vd -> { item with psig_desc = Psig_value (f vd) }
           | _ -> item)
         m.signature)
  in
  let a = map (Mock.drop_aliases ~keep:[ "a" ]) m
  and b = map (Mock.drop_aliases ~keep:[ "b" ]) m
  and none = map (Mock.drop_aliases ~keep:[]) m in
  let check name found expected =
    if Mock.text found <> expected then begin
      prerr_string (name ^ " differs:\n" ^ Mock.text found);
      exit 1
    end
  in
  check "the inferred mock" m
    "val h : (int as 'a) -> 'a -> (string as 'b) -> 'b -> (bool * bool)\n";
  check "dropping b" a
    "val h : (int as 'a) -> 'a -> string -> string -> (bool * bool)\n";
  check "dropping every alias" none
    "val h : int -> int -> string -> string -> (bool * bool)\n";
  check "merge a b" (Mock.merge a b) (Mock.text m);
  check "merge none none" (Mock.merge none none) (Mock.text none)
