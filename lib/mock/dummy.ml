open Types
open Ast_helper

let lid l = Location.mknoloc l
let construct name arg = Exp.construct (lid (Longident.Lident name)) arg
let assert_false = Exp.assert_ (construct "false" None)

let qualify type_path name =
  match type_path with
  | Path.Pdot (prefix, _) ->
      Longident.Ldot (lid (Untypeast.lident_of_path prefix), lid name)
  | _ -> Longident.Lident name

let failing_function env ty =
  let rec params ty =
    match get_desc (Ctype.expand_head env ty) with
    | Tarrow (label, _, result, _) ->
        {
          Parsetree.pparam_loc = Location.none;
          pparam_desc = Pparam_val (label, None, Pat.any ());
        }
        :: params result
    | _ -> []
  in
  match params ty with
  | [] -> assert_false
  | ps -> Exp.function_ ps None (Pfunction_body assert_false)

let max_depth = 8

let all f xs =
  List.fold_right
    (fun x acc ->
      match (acc, f x) with
      | Some (es, m), Some (e, m') -> Some (e :: es, m || m')
      | _ -> None)
    xs
    (Some ([], false))

(* [build] returns the expression and whether it allocates mutable state
   (hence is expansive and does not generalise). *)
let rec build env depth ty =
  if depth > max_depth then None
  else
    let ty = Ctype.expand_head env ty in
    match get_desc ty with
    | Tarrow _ -> Some (failing_function env ty, false)
    | Ttuple components ->
        all
          (fun (label, t) ->
            Option.map (fun (e, m) -> ((label, e), m)) (build env (depth + 1) t))
          components
        |> Option.map (fun (es, m) -> (Exp.tuple es, m))
    | Tconstr (p, args, _) -> constr env depth p args
    | Tvariant row -> variant env depth row
    | Tpoly (t, _) -> build env depth t
    | _ -> None

and constr env depth p args =
  let const c = Some (Exp.constant c, false) in
  let pure e = Some (e, false) in
  let is q = Path.same p q in
  if is Predef.path_int then const (Const.integer "0")
  else if is Predef.path_char then const (Const.char 'x')
  else if is Predef.path_string then const (Const.string "")
  else if is Predef.path_float then const (Const.float "0.")
  else if is Predef.path_int32 then const (Const.integer ~suffix:'l' "0")
  else if is Predef.path_int64 then const (Const.integer ~suffix:'L' "0")
  else if is Predef.path_nativeint then const (Const.integer ~suffix:'n' "0")
  else if is Predef.path_bool then pure (construct "false" None)
  else if is Predef.path_unit then pure (construct "()" None)
  else if is Predef.path_list then pure (construct "[]" None)
  else if is Predef.path_option then pure (construct "None" None)
  else if is Predef.path_array then pure (Exp.array [])
  else if is Predef.path_lazy_t then pure (Exp.lazy_ assert_false)
  else if is Predef.path_exn then pure (construct "Not_found" None)
  else
    match Env.find_type p env with
    | exception Not_found -> None
    | decl when decl.type_private = Asttypes.Private -> None
    | decl -> (
        let instance t = Ctype.apply env decl.type_params t args in
        match decl.type_kind with
        | Type_variant (cstrs, _) ->
            if List.exists (fun c -> c.cd_res <> None) cstrs then None
            else
              let constant, others =
                List.partition (fun c -> c.cd_args = Cstr_tuple []) cstrs
              in
              List.find_map
                (fun c ->
                  let name = qualify p (Ident.name c.cd_id) in
                  match c.cd_args with
                  | Cstr_tuple [] -> Some (Exp.construct (lid name) None, false)
                  | Cstr_tuple [ t ] ->
                      build env (depth + 1) (instance t)
                      |> Option.map (fun (e, m) ->
                          (Exp.construct (lid name) (Some e), m))
                  | Cstr_tuple ts ->
                      all
                        (fun t ->
                          Option.map
                            (fun (e, m) -> ((None, e), m))
                            (build env (depth + 1) (instance t)))
                        ts
                      |> Option.map (fun (es, m) ->
                          (Exp.construct (lid name) (Some (Exp.tuple es)), m))
                  | Cstr_record labels ->
                      fields env depth
                        ~qualify:(fun n -> Longident.Lident n)
                        instance labels
                      |> Option.map (fun (e, m) ->
                          (Exp.construct (lid name) (Some e), m)))
                (constant @ others)
        | Type_record (labels, _) ->
            fields env depth ~qualify:(qualify p) instance labels
        | Type_abstract _ | Type_open | Type_external _ -> None)

and fields env depth ~qualify instance labels =
  all
    (fun l ->
      let name = Ident.name l.ld_id in
      build env (depth + 1) (instance l.ld_type)
      |> Option.map (fun (e, m) ->
          ((lid (qualify name), e), m || l.ld_mutable = Asttypes.Mutable)))
    labels
  |> Option.map (fun (fs, m) ->
      (* Only the first label needs qualifying. *)
      let fs =
        List.mapi
          (fun i ((l : Longident.t Location.loc), e) ->
            if i = 0 then (l, e)
            else
              match l.txt with
              | Longident.Ldot (_, s) -> (lid (Longident.Lident s.txt), e)
              | _ -> (l, e))
          fs
      in
      (Exp.record fs None, m))

and variant env depth row =
  List.find_map
    (fun (label, field) ->
      match row_field_repr field with
      | Rpresent None -> Some (Exp.variant label None, false)
      | Rpresent (Some t) ->
          build env (depth + 1) t
          |> Option.map (fun (e, m) -> (Exp.variant label (Some e), m))
      | Reither _ | Rabsent -> None)
    (row_fields row)

type value = { expr : Parsetree.expression; mutable_state : bool }

let value env ty =
  match build env 0 ty with
  | Some (expr, false) -> Some { expr; mutable_state = false }
  | Some (expr, true) when Ctype.free_variables ty = [] ->
      Some { expr; mutable_state = true }
  | Some _ | None -> None
