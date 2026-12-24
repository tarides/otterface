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
   is printed [type nonrec ...]. Inside one that refers to both, the name can
   only mean the group's own type: [rename_hidden] renames the outer type
   first, so that this group no longer refers to a namesake; [Unprintable]
   is raised if it still does. *)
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

(* Every path in [items], at any depth, every name they declare, and every
   type declaration. The path that names an object type [#c] goes to [hash]
   (default [path]). *)
let iter_signature ~path ?(hash = path) ?(type_decl = fun _ _ -> ()) ~decl items
    =
  let seen = Hashtbl.create 64 in
  let rec ty t =
    let key = Types.get_id t in
    if not (Hashtbl.mem seen key) then begin
      Hashtbl.add seen key ();
      (match Types.get_desc t with
      | Tconstr (p, _, _) -> path p
      | Tpackage pack -> path pack.pack_path
      | Tobject (_, { contents = Some (p, _) }) -> hash p
      | Tvariant row -> Option.iter (fun (p, _) -> path p) (Types.row_name row)
      | _ -> ());
      Btype.iter_type_expr ty t
    end
  in
  let rec modtype : Types.module_type -> unit = function
    | Mty_ident p | Mty_alias p -> path p
    | Mty_signature sg -> List.iter item sg
    | Mty_functor (Named (id, arg), result) ->
        Option.iter decl id;
        modtype arg;
        modtype result
    | Mty_functor (Unit, result) -> modtype result
  and class_type : Types.class_type -> unit = function
    | Cty_constr (p, tys, cty) ->
        path p;
        List.iter ty tys;
        class_type cty
    | Cty_signature csig ->
        ty csig.csig_self;
        ty csig.csig_self_row;
        Types.Vars.iter (fun _ (_, _, t) -> ty t) csig.csig_vars;
        Types.Meths.iter (fun _ (_, _, t) -> ty t) csig.csig_meths
    | Cty_arrow (_, t, cty) ->
        ty t;
        class_type cty
  and item : Types.signature_item -> unit = function
    | Sig_value (id, vd, _) ->
        decl id;
        ty vd.val_type
    | Sig_type (id, d, _, _) ->
        decl id;
        type_decl id d;
        List.iter ty d.type_params;
        Option.iter ty d.type_manifest;
        Btype.iter_type_expr_kind ty d.type_kind
    | Sig_typext (id, ext, _, _) ->
        decl id;
        path ext.ext_type_path;
        List.iter ty ext.ext_type_params;
        Btype.iter_type_expr_cstr_args ty ext.ext_args;
        Option.iter ty ext.ext_ret_type
    | Sig_module (id, _, md, _, _) ->
        decl id;
        modtype md.md_type
    | Sig_modtype (id, mtd, _) ->
        decl id;
        Option.iter modtype mtd.mtd_type
    | Sig_class (id, c, _, _) ->
        decl id;
        List.iter ty c.cty_params;
        class_type c.cty_type
    | Sig_class_type (id, c, _, _) ->
        decl id;
        List.iter ty c.clty_params;
        class_type c.clty_type
  in
  List.iter item items

(* Whether [items] refer to [id], and whether as [#c]. *)
let mentions id items =
  let plain = ref false and hash = ref false in
  let mark r p = if Path.exists_free [ id ] p then r := true in
  iter_signature items ~decl:ignore ~path:(mark plain) ~hash:(mark hash);
  (!plain || !hash, !hash)

(* A type of [items] that re-exports [id] with its definition ([type u = t =
   A | B]), if any. *)
let reexport id items =
  let found = ref None in
  iter_signature items ~decl:ignore ~path:ignore
    ~type_decl:(fun u (d : Types.type_declaration) ->
      match (d.type_kind, Option.map Types.get_desc d.type_manifest) with
      | Type_abstract _, _ -> ()
      | _, Some (Tconstr (Pident p, _, _))
        when Ident.same p id && Option.is_none !found ->
          found := Some u
      | _ -> ());
  !found

(* Whether a type's parameters carry a constraint: one that is not a
   variable, or a variable given twice. The compiler refuses a destructive
   substitution of such a type. *)
let constrained params =
  let rec go seen = function
    | [] -> false
    | p :: ps -> (
        match Types.get_desc p with
        | Tvar _ -> List.exists (Types.eq_type p) seen || go (p :: seen) ps
        | _ -> true)
  in
  go [] params

let rec path_names acc : Path.t -> string list = function
  | Pident id -> Ident.name id :: acc
  | Pdot (p, s) | Pextra_ty (p, Pcstr_ty s) -> path_names (s :: acc) p
  | Papply (p1, p2) -> path_names (path_names acc p1) p2
  | Pextra_ty (p, Pext_ty) -> path_names acc p

let names items =
  let names = Hashtbl.create 64 in
  let add n = Hashtbl.replace names n () in
  iter_signature items
    ~decl:(fun id -> add (Ident.name id))
    ~path:(fun p -> List.iter add (path_names [] p));
  names

(* What a declaration of [items] hides: the item of the same name that [env]
   holds, when the signature can still refer to it. *)
type renamable =
  | Type of Types.type_declaration
  | Module of Types.module_declaration
  | Modtype of Types.modtype_declaration

type hidden =
  | Renamable of Ident.t * renamable
  | Unrenamable of string * Ident.t  (** A class, a class type, a [#c]. *)

let hidden env (item : Types.signature_item) =
  let find f name =
    match f (Longident.Lident name) env with
    | Path.Pident prev, decl -> Some (prev, decl)
    | _ -> None
    | exception Not_found -> None
  in
  let other id = function
    | Some (prev, decl) when not (Ident.same prev id) -> Some (prev, decl)
    | _ -> None
  in
  let renamable f kind id =
    Option.map
      (fun (prev, decl) -> Renamable (prev, kind decl))
      (other id (find f (Ident.name id)))
  in
  let unrenamable f kind id =
    Option.map
      (fun (prev, _) -> Unrenamable (kind, prev))
      (other id (find f (Ident.name id)))
  in
  match item with
  | Sig_type (id, _, _, _) ->
      renamable Env.find_type_by_name (fun d -> Type d) id
  | Sig_module (id, _, _, _, _) ->
      renamable Env.find_module_by_name (fun d -> Module d) id
  | Sig_modtype (id, _, _) ->
      renamable Env.find_modtype_by_name (fun d -> Modtype d) id
  | Sig_class (id, _, _, _) -> unrenamable Env.find_class_by_name "class" id
  | Sig_class_type (id, _, _, _) ->
      unrenamable Env.find_cltype_by_name "class type" id
  | Sig_value _ | Sig_typext _ -> None

(* A name for the hidden [name], fresh in the signature and in [env]. Not
   [t__0]: Printtyp reads a name with a double underscore as a unit's
   ([Mylib__Helper]) and looks its prefix up as a module, which fails when a
   file [c.cmi] holds the unit [C]. *)
let fresh ~taken ~bound name =
  let rec go k =
    let candidate = Printf.sprintf "%s_%d" name k in
    if Hashtbl.mem taken candidate || bound (Longident.Lident candidate) then
      go (k + 1)
    else candidate
  in
  go 0

let is_bound find lid env =
  match find lid env with _ -> true | exception Not_found -> false

(* The hidden item [prev], renamed [fresh]. *)
type renaming = { prev : Ident.t; fresh : Ident.t; kind : renamable }

(* A group that hides an item the rest of the signature still refers to
   (after [type s := t], [type t], then [val create : s -> t], or [type nonrec
   exn = exn] before an [include] mentioning the predefined [exn]) would print
   that item [t/2]. The hidden item gets a fresh name, declared before the
   group, and the rest refers to that name; so does the group when it is
   recursive, as a recursive type referring to both itself and its outer
   namesake must. Returns the environment with the fresh names, the
   renamings, the group and the rest.

   A signature declares the fresh name with a destructive substitution
   ([~destructive:true]), which leaves no trace in the compiled interface; a
   structure, which has none, with an alias (see [aliases]). Some items
   cannot be renamed: a class, a class type, a [#c] type, a type with a
   constraint (in a signature) and a type re-exported with its definition
   ([type u = t_0 = A | B] does not compile: a re-export does not look
   through an abbreviation). *)
let rename_hidden ~path ~destructive ~recursive env group rest =
  let taken = lazy (names (group @ rest)) in
  (* The names that paths start with: only those can be hidden and referred
     to. A name looked up in [env] may load a unit's .cmi, and an unrelated
     one on the load path can be inconsistent with the mocks. *)
  let heads =
    lazy
      (let heads = Hashtbl.create 16 in
       iter_signature (group @ rest) ~decl:ignore ~path:(fun p ->
           List.iter
             (fun id -> Hashtbl.replace heads (Ident.name id) ())
             (Path.heads p));
       heads)
  in
  let env, renamings, group, rest =
    List.fold_left
      (fun ((env, renamings, group, rest) as acc) item ->
        let named =
          Hashtbl.mem (Lazy.force heads)
            (Ident.name (Types.signature_item_id item))
        in
        match if named then hidden env item else None with
        | None -> acc
        | Some h -> (
            let prev =
              match h with Renamable (id, _) | Unrenamable (_, id) -> id
            in
            let in_group, hash_in_group =
              if recursive then mentions prev group else (false, false)
            in
            let in_rest, hash_in_rest = mentions prev rest in
            let name = Ident.name prev in
            (* What the substitution rewrites: the rest, and the group too
               when it refers to the hidden item. *)
            let renamed = if in_group then group @ rest else rest in
            let unprintable fmt =
              Printf.ksprintf (fun s -> raise (Unprintable s)) fmt
            in
            match h with
            | _ when not (in_group || in_rest) -> acc
            | Unrenamable (kind, _) ->
                unprintable
                  "%s %s is hidden by %s%s but referred to after it as %s, \
                   which no source text can express"
                  kind name path name name
            | Renamable (_, Type _) when hash_in_group || hash_in_rest ->
                unprintable
                  "type %s is hidden by %s%s but referred to after it as #%s, \
                   which no source text can express"
                  name path name name
            | Renamable (_, Type decl)
              when destructive && constrained decl.type_params ->
                unprintable
                  "type %s, which has a constraint, is hidden by %s%s but \
                   referred to after it, and no destructive substitution can \
                   rename it"
                  name path name
            | Renamable (_, kind) ->
                (match kind with
                | Type _ ->
                    Option.iter
                      (fun u ->
                        unprintable
                          "type %s is hidden by %s%s, but type %s re-exports \
                           it with its definition after it, which no source \
                           text can express"
                          name path name (Ident.name u))
                      (reexport prev renamed)
                | Module _ | Modtype _ -> ());
                let fresh find =
                  Ident.create_local
                    (fresh ~taken:(Lazy.force taken)
                       ~bound:(fun lid -> is_bound find lid env)
                       name)
                in
                let fresh, env, subst =
                  match kind with
                  | Type decl ->
                      let id = fresh Env.find_type_by_name in
                      ( id,
                        Env.add_type ~check:false id decl env,
                        Subst.add_type prev (Path.Pident id) Subst.identity )
                  | Module md ->
                      let id = fresh Env.find_module_by_name in
                      ( id,
                        Env.add_module id Mp_present md.md_type env,
                        Subst.add_module prev (Path.Pident id) Subst.identity )
                  | Modtype mtd ->
                      let id = fresh Env.find_modtype_by_name in
                      ( id,
                        Env.add_modtype id mtd env,
                        Subst.add_modtype prev (Path.Pident id) Subst.identity
                      )
                in
                let renamings = { prev; fresh; kind } :: renamings in
                (* Applied to the group and the rest together when both
                   change: [Subst.signature] renames the identifiers it binds,
                   and the rest refers to the group's. *)
                if in_group then
                  let both = Subst.signature Keep subst renamed in
                  let group, rest =
                    Misc.Stdlib.List.split_at (List.length group) both
                  in
                  (env, renamings, group, rest)
                else (env, renamings, group, Subst.signature Keep subst rest)))
      (env, [], group, rest) group
  in
  (env, List.rev renamings, group, rest)

let substitution r =
  let fresh = Ident.name r.fresh and name = Ident.name r.prev in
  match r.kind with
  | Type decl ->
      let params =
        match
          List.mapi (fun i _ -> Printf.sprintf "'a%d" i) decl.type_params
        with
        | [] -> ""
        | [ p ] -> p ^ " "
        | ps -> "(" ^ String.concat ", " ps ^ ") "
      in
      Printf.sprintf "type %s%s := %s%s\n" params fresh params name
  | Module _ -> Printf.sprintf "module %s := %s\n" fresh name
  | Modtype _ -> Printf.sprintf "module type %s := %s\n" fresh name

(* Whether [g] is printed as a recursive group, seeing itself. *)
let recursive path (g : Signature_group.rec_group) =
  match g.group with
  | Not_rec _ -> false
  | Rec_group _ -> (
      match type_group path g with
      | Some _ -> false
      | None | (exception Unprintable _) -> true)

let alias r : Types.signature_item =
  match r.kind with
  | Type decl ->
      let params = List.map (fun _ -> Btype.newgenvar ()) decl.type_params in
      Sig_type
        ( r.fresh,
          {
            decl with
            type_params = params;
            type_kind = Type_abstract Definition;
            type_manifest =
              Some
                (Btype.newgenty
                   (Tconstr (Pident r.prev, params, ref Types.Mnil)));
            type_private = Public;
            type_attributes = [];
          },
          Trec_not,
          Exported )
  | Module md ->
      Sig_module
        ( r.fresh,
          Mp_absent,
          { md with md_type = Mty_alias (Pident r.prev); md_attributes = [] },
          Trec_not,
          Exported )
  | Modtype mtd ->
      Sig_modtype
        ( r.fresh,
          {
            mtd with
            mtd_type = Some (Mty_ident (Pident r.prev));
            mtd_attributes = [];
          },
          Exported )

let rec aliases ?(path = "") env items =
  match Signature_group.next items with
  | None -> []
  | Some (g, rest) ->
      let env, renamings, items, rest =
        rename_hidden ~path ~destructive:false ~recursive:(recursive path g) env
          (group_items g) rest
      in
      let items = List.map alias renamings @ items in
      items @ aliases ~path (Env.add_signature items env) rest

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
     name but not to itself is printed [type nonrec] (see [type_group]);
   - an item hidden by a group but referred to after it (or by the group, if
     recursive) is renamed before the group (see [rename_hidden]).
   Nested signatures are printed by this same function, not by Printtyp,
   which would lose these rules one level down. Top-level module aliases are
   printed with their raw path: Printtyp would rewrite [Stdlib__Arg] as
   [Stdlib.Arg], which inside the unit [Stdlib] (or a dune alias module
   [Mylib]) refers to the unit itself. *)
let rec signature ?(path = "") env items =
  let buf = Buffer.create 4096 in
  let rec go env items =
    match Signature_group.next items with
    | None -> ()
    | Some (g, rest) ->
        let items = group_items g in
        let env, renamings, items', rest =
          rename_hidden ~path ~destructive:true ~recursive:(recursive path g)
            env items rest
        in
        List.iter (fun r -> Buffer.add_string buf (substitution r)) renamings;
        let g =
          if items' == items then g
          else
            match Signature_group.next items' with
            | Some (g, []) -> g
            | _ -> assert false
        in
        go (group ~path buf env g) rest
  in
  go env items;
  Buffer.contents buf

(* Prints [g] in [env], returns the environment after it. *)
and group ~path buf env (g : Signature_group.rec_group) =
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
        src = Sig_module (id, Mp_absent, { md_type = Mty_alias p; _ }, _, _);
        _;
      } ->
      Printf.bprintf buf "module %s = %s\n" (Ident.name id) (Path.name p)
  | Not_rec
      { src = Sig_module (id, Mp_present, md, Trec_not, _); post_ghosts = [] }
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
        (in_env env (fun () -> Format.asprintf "%a@." Printtyp.signature items)));
  after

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
