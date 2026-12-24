open Types
open Ast_helper

let lid l = Location.mknoloc l
let construct name arg = Exp.construct (lid (Longident.Lident name)) arg
let assert_false = Exp.assert_ (construct "false" None)

(* A path through a functor application ([F(X).t]) has no source form for its
   constructors and fields ([F(X).Red] does not parse). *)
let rec through_application = function
  | Path.Papply _ -> true
  | Pdot (p, _) | Pextra_ty (p, _) -> through_application p
  | Pident _ -> false

let qualify type_path name =
  match type_path with
  | Path.Pdot (prefix, _) ->
      Longident.Ldot (lid (Untypeast.lident_of_path prefix), lid name)
  | _ -> Longident.Lident name

(* Whether [lid] names, in [env], a constructor or field of the type [p]: a
   later declaration can hide the module or the constructor it goes through
   (inside [N], after [module M : sig end], [M.Mock_t] no longer reaches the
   outer [M]'s). The type it names may re-export [p] ([type u = M.t = A |
   B]). *)
let reaches env p res =
  let norm p = Env.normalize_type_path None env p in
  let rec same q =
    Path.same (norm q) (norm p)
    ||
    match (Env.find_type q env).type_manifest with
    | Some m -> (
        match get_desc m with Tconstr (q, _, _) -> same q | _ -> false)
    | None -> false
    | exception Not_found -> false
  in
  match res () with q -> same q | exception Not_found -> false

let names_constructor env lid p =
  reaches env p (fun () ->
      Data_types.cstr_res_type_path (Env.find_constructor_by_name lid env))

let names_label env lid p =
  reaches env p (fun () ->
      Data_types.lbl_res_type_path (Env.find_label_by_name lid env))

(* The paths [ty] goes through as it expands: a constructor or field of the
   last can be written after any of them that defines it ([A] for [u] in
   [type u = M.t = A | B], where a later [module M] hides [M.A]). *)
let rec spellings env ty =
  match get_desc ty with
  | Tconstr (p, _, _) ->
      p
      ::
      (match Ctype.try_expand_once_opt env ty with
      | ty -> spellings env ty
      | exception Ctype.Cannot_expand -> [])
  | _ -> []

(* The first of [spellings] after which [names env (qualify q name) p]. *)
let spelling env spellings names p name =
  List.find_opt (fun q -> names env (qualify q name) p) (spellings @ [ p ])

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

let polymorphic_parameter env ty =
  let seen = Hashtbl.create 16 in
  let rec walk ty =
    let ty = Ctype.expand_head env ty in
    (not (Hashtbl.mem seen (get_id ty)))
    && begin
      Hashtbl.add seen (get_id ty) ();
      match get_desc ty with
      | Tarrow (_, arg, _, _)
        when match get_desc arg with Tpoly (_, _ :: _) -> true | _ -> false ->
          true
      | _ ->
          let found = ref false in
          Btype.iter_type_expr (fun t -> found := !found || walk t) ty;
          !found
    end
  in
  walk ty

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
    let spellings = spellings env ty in
    let ty = Ctype.expand_head env ty in
    match get_desc ty with
    | Tarrow _ -> Some (failing_function env ty, false)
    | Ttuple components ->
        all
          (fun (label, t) ->
            Option.map (fun (e, m) -> ((label, e), m)) (build env (depth + 1) t))
          components
        |> Option.map (fun (es, m) -> (Exp.tuple es, m))
    | Tconstr (p, args, _) -> constr env depth ~spellings ty p args
    | Tvariant row -> variant env depth row
    | Tpoly (t, _) -> build env depth t
    | _ -> None

and constr env depth ~spellings ty p args =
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
  else if through_application p then None
  else
    match Env.find_type p env with
    | exception Not_found -> None
    | decl when decl.type_private = Asttypes.Private -> None
    | decl -> (
        match decl.type_kind with
        | Type_variant (cstrs, _) ->
            let constant, others =
              List.partition (fun c -> c.cd_args = Cstr_tuple []) cstrs
            in
            List.find_map
              (constructor env depth ~spellings ty p decl args)
              (constant @ others)
        | Type_record ([], _) -> None
        | Type_record ((l :: _ as labels), _) -> (
            match spelling env spellings names_label p (Ident.name l.ld_id) with
            | None -> None
            | Some q ->
                let instance t = Ctype.apply env decl.type_params t args in
                fields env depth ~qualify:(qualify q)
                  (List.map (fun l -> (l, instance l.ld_type)) labels))
        | Type_abstract _ | Type_open | Type_external _ -> None)

(* A constructor applied to dummies of its argument types. For a GADT
   constructor, its result type must unify with the wanted type; the
   unification is undone once the expression is built. *)
and constructor env depth ~spellings ty p decl args c =
  match spelling env spellings names_constructor p (Ident.name c.cd_id) with
  | None -> None
  | Some q -> (
      let name = lid (qualify q (Ident.name c.cd_id)) in
      let arg_types =
        match c.cd_args with
        | Cstr_tuple ts -> ts
        | Cstr_record labels -> List.map (fun l -> l.ld_type) labels
      in
      let build_with instances =
        match (c.cd_args, instances) with
        | Cstr_tuple [], _ -> Some (Exp.construct name None, false)
        | Cstr_tuple [ _ ], [ t ] ->
            build env (depth + 1) t
            |> Option.map (fun (e, m) -> (Exp.construct name (Some e), m))
        | Cstr_tuple _, ts ->
            all
              (fun t ->
                Option.map
                  (fun (e, m) -> ((None, e), m))
                  (build env (depth + 1) t))
              ts
            |> Option.map (fun (es, m) ->
                (Exp.construct name (Some (Exp.tuple es)), m))
        | Cstr_record labels, ts ->
            fields env depth
              ~qualify:(fun n -> Longident.Lident n)
              (List.combine labels ts)
            |> Option.map (fun (e, m) -> (Exp.construct name (Some e), m))
      in
      match c.cd_res with
      | None ->
          build_with
            (List.map
               (fun t -> Ctype.apply env decl.type_params t args)
               arg_types)
      | Some res -> (
          let snapshot = Btype.snapshot () in
          Fun.protect ~finally:(fun () -> Btype.backtrack snapshot) @@ fun () ->
          match Ctype.instance_list (res :: arg_types) with
          | res :: instances -> (
              match Ctype.unify env res (Ctype.instance ty) with
              | () -> build_with instances
              | exception Ctype.Unify _ -> None)
          | [] -> None))

and fields env depth ~qualify labels =
  all
    (fun (l, t) ->
      let name = Ident.name l.ld_id in
      build env (depth + 1) t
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
      (* A tag the type only may have ([< `A | `B ]) fits none of its
         instances: [`A] is not a [[< `B]]. *)
      | Reither _ | Rabsent -> None)
    (row_fields row)

type value = { expr : Parsetree.expression; mutable_state : bool }

let value env ty =
  match build env 0 ty with
  | Some (expr, false) -> Some { expr; mutable_state = false }
  | Some (expr, true) when Ctype.free_variables ty = [] ->
      Some { expr; mutable_state = true }
  | Some _ | None -> None
