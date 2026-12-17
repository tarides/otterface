let in_env env f = Printtyp.wrap_printing_env ~error:false env f

let group_items (g : Signature_group.rec_group) =
  g.pre_ghosts
  @ List.concat_map Signature_group.flatten (Signature_group.rec_items g.group)

let functor_param_name = function Some id -> Ident.name id | None -> "_"

exception Unprintable of string

(* What the declarations of a recursive type group refer to: one of the
   group's own types, and an outer type named like one of them (as
   [include S with type t := t] leaves in a .cmi, e.g. [type t = t] where the
   right-hand [t] is an outer type). *)
let references ids decls =
  let names = List.map Ident.name ids in
  let self = ref false and namesake = ref false in
  let seen = Hashtbl.create 16 in
  let rec walk ty =
    let key = Types.get_id ty in
    if not (Hashtbl.mem seen key) then begin
      Hashtbl.add seen key ();
      (match Types.get_desc ty with
      | Tconstr (Pident id', _, _) ->
          if List.exists (Ident.same id') ids then self := true
          else if List.mem (Ident.name id') names then namesake := true
      | _ -> ());
      Btype.iter_type_expr walk ty
    end
  in
  List.iter
    (fun (decl : Types.type_declaration) ->
      Option.iter walk decl.type_manifest;
      Btype.iter_type_expr_kind walk decl.type_kind)
    decls;
  (!self, !namesake)

(* A recursive type group that refers to an outer namesake but not to itself
   is printed [type nonrec ...]. One that refers to both has no source form:
   inside the group, the name can only mean the group's own type. *)
let type_group path (g : Signature_group.rec_group) =
  let types =
    List.filter_map
      (fun (item : Signature_group.sig_item) ->
        match item with
        | { src = Sig_type (id, decl, _, vis); post_ghosts = [] } ->
            Some (id, decl, vis)
        | _ -> None)
      (Signature_group.rec_items g.group)
  in
  if
    g.pre_ghosts <> []
    || List.length types <> List.length (Signature_group.rec_items g.group)
  then None
  else
    let ids = List.map (fun (id, _, _) -> id) types in
    match references ids (List.map (fun (_, d, _) -> d) types) with
    | _, false -> None
    | false, true ->
        Some
          (List.mapi
             (fun i (id, decl, vis) ->
               Types.Sig_type
                 (id, decl, (if i = 0 then Types.Trec_not else Trec_next), vis))
             types)
    | true, true ->
        raise
          (Unprintable
             (Printf.sprintf
                "type %s refers both to its own definition and to an outer \
                 type of the same name, which no source text can express"
                (String.concat " and "
                   (List.map (fun id -> path ^ Ident.name id) ids))))

(* Each syntactic group (an item, a recursive group, a class with its ghost
   items) is printed in an environment holding the groups before it, and
   itself only if it is recursive, as in OCaml's own scoping:
   - a recursive [type fpclass = Stdlib.fpclass = ...] sees itself, so it
     keeps its qualification instead of turning into a cyclic
     [fpclass = fpclass];
   - later groups are absent: [type obj_t = t] followed by [type t] (as in
     [Obj.Ephemeron]) does not become [t/3];
   - non-recursive items do not see themselves: [type nonrec t = t] (as in
     [Effect.Deep]) stays so, and so does [module T : sig type t = T.t end]
     where [T.t] is a functor parameter's (as in [Identifiable.Make]);
   - a recursive-marked type group that refers to an outer type of the same
     name but not to itself is printed [type nonrec] (see [type_group]).
   Nested signatures are printed by this same function, not by Printtyp,
   which would lose these rules one level down. Top-level module aliases are
   printed with their raw path: Printtyp would rewrite [Stdlib__Arg] as
   [Stdlib.Arg], which inside the unit [Stdlib] (or a dune alias module
   [Mylib]) refers to the unit itself. *)
let rec signature ?(path = "") env items =
  let buf = Buffer.create 4096 in
  let _ =
    Signature_group.fold
      (fun env (g : Signature_group.rec_group) ->
        let items, recursive =
          match g.group with
          | Rec_group _ -> (
              match type_group path g with
              | Some items -> (items, false)
              | None -> (group_items g, true))
          | Not_rec _ -> (group_items g, false)
        in
        let after = Env.add_signature items env in
        (* As in OCaml's scoping, only a recursive group sees itself. *)
        let env = if recursive then after else env in
        (match g.group with
        | Not_rec
            {
              src =
                Sig_module (id, Mp_absent, { md_type = Mty_alias p; _ }, _, _);
              _;
            } ->
            Printf.bprintf buf "module %s = %s\n" (Ident.name id) (Path.name p)
        | Not_rec
            {
              src = Sig_module (id, Mp_present, md, Trec_not, _);
              post_ghosts = [];
            }
          when has_signature md.md_type ->
            Printf.bprintf buf "module %s : %s\n" (Ident.name id)
              (modtype ~path:(path ^ Ident.name id ^ ".") env md.md_type)
        | Not_rec
            {
              src = Sig_modtype (id, { mtd_type = Some mty; _ }, _);
              post_ghosts = [];
            }
          when has_signature mty ->
            Printf.bprintf buf "module type %s = %s\n" (Ident.name id)
              (modtype ~path:(path ^ Ident.name id ^ ".") env mty)
        | _ ->
            Buffer.add_string buf
              (in_env env (fun () ->
                   Format.asprintf "%a@." Printtyp.signature items)));
        after)
      env items
  in
  Buffer.contents buf

and has_signature = function
  | Types.Mty_signature _ -> true
  | Mty_functor (_, result) -> has_signature result
  | Mty_ident _ | Mty_alias _ -> false

and modtype ?(path = "") env (mty : Types.module_type) =
  match mty with
  | Mty_signature sg -> Printf.sprintf "sig\n%send" (signature ~path env sg)
  | Mty_functor (Unit, result) ->
      Printf.sprintf "functor () -> %s" (modtype ~path env result)
  | Mty_functor (Named (id, arg), result) ->
      let env' =
        match id with
        | Some id -> Env.add_module id Mp_present arg env
        | None -> env
      in
      Printf.sprintf "functor (%s : %s) -> %s" (functor_param_name id)
        (modtype ~path env arg)
        (modtype ~path env' result)
  | Mty_ident _ | Mty_alias _ ->
      in_env env (fun () -> Format.asprintf "%a" Printtyp.modtype mty)

(* A module of the signature may reuse the name of a global unit, as
   [Misc.Stdlib] does: after it, [Stdlib.Format.stag] (the global [Stdlib])
   would read as [Misc.Stdlib.Format.stag]. The only spelling that still
   reaches the global is its unit name, so every alias such a global exports
   ([Stdlib.Format]) is replaced by its target ([Stdlib__Format]). *)
let rec module_names acc (sg : Types.signature) =
  List.fold_left
    (fun acc (item : Types.signature_item) ->
      match item with
      | Sig_module (id, _, md, _, _) -> (
          let acc = Ident.name id :: acc in
          match md.md_type with
          | Mty_signature sg -> module_names acc sg
          | _ -> acc)
      | _ -> acc)
    acc sg

let unshadow env sg =
  let subst =
    List.fold_left
      (fun subst name ->
        let global = Path.Pident (Ident.create_persistent name) in
        match Env.find_module global env with
        | { md_type = Mty_signature items; _ } ->
            List.fold_left
              (fun subst (item : Types.signature_item) ->
                match item with
                | Sig_module
                    (x, Mp_absent, { md_type = Mty_alias target; _ }, _, _) ->
                    Subst.Unsafe.add_module_path
                      (Path.Pdot (global, Ident.name x))
                      target subst
                | _ -> subst)
              subst items
        | _ | (exception Not_found) -> subst)
      Subst.identity
      (List.sort_uniq String.compare (module_names [] sg))
  in
  match Subst.Unsafe.signature Keep subst sg with Ok sg -> sg | Error _ -> sg

let path env p = in_env env (fun () -> Format.asprintf "%a" Printtyp.path p)

let type_expr env ty =
  in_env env (fun () -> Format.asprintf "%a" Printtyp.type_expr ty)

let type_exprs env tys =
  in_env env (fun () ->
      Out_type.prepare_for_printing tys;
      List.map (Format_doc.asprintf "%a" Out_type.prepared_type_expr) tys)
