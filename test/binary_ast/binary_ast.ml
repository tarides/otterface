(* binary_ast [-type] NAME FILE: writes FILE as a binary-AST interface
   declaring [val NAME : int], or with -type [type NAME]. The compiler reads a
   file that starts with the AST magic number as an AST already parsed
   (Pparse), and checks no name in it, so NAME need not be an identifier: a
   ppx or -pp can make such an interface. *)

let write file signature =
  Out_channel.with_open_bin file (fun oc ->
      output_string oc Config.ast_intf_magic_number;
      output_value oc file;
      output_value oc (signature : Parsetree.signature))

let () =
  let open Ast_helper in
  match Sys.argv with
  | [| _; name; file |] ->
      let int = Typ.constr (Location.mknoloc (Longident.Lident "int")) [] in
      write file [ Sig.value (Val.mk (Location.mknoloc name) int) ]
  | [| _; "-type"; name; file |] ->
      write file [ Sig.type_ Recursive [ Type.mk (Location.mknoloc name) ] ]
  | _ ->
      prerr_endline "usage: binary_ast [-type] NAME FILE";
      exit 2
