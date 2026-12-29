open Types
open Parsetree

(* A type node an inferred signature shares between two places of a value's
   type, since typing unified them, makes a unit's types spell differently
   against the real interface and against its printed mock: in
   [val f : ?x:string -> string list -> bool], inferred from [List.mem x xs],
   a unit naming the list's elements [Import.String.t] names [?x] so too
   against the real interface, and only the list against a mock where the
   two [string]s share nothing. An alias in the text shares them again:
   [val f : ?x:(string as 'a) -> 'a list -> bool]. *)

(* Printtyp already names shared variables, and aliases repeated objects and
   variants; the other nodes it prints whole each time. *)
let candidate ty =
  match get_desc ty with
  | Tconstr _ | Ttuple _ | Tarrow _ | Tpackage _ -> true
  | _ -> false

(* The number of edges reaching each node of [ty], by id. *)
let counts ty =
  let counts = Hashtbl.create 16 in
  let rec visit ty =
    let id = get_id ty in
    let n = Option.value ~default:0 (Hashtbl.find_opt counts id) in
    Hashtbl.replace counts id (n + 1);
    if n = 0 then Btype.iter_type_expr visit ty
  in
  visit ty;
  counts

let variable_names ct =
  let names = ref [] in
  let typ self t =
    (match t.ptyp_desc with
    | Ptyp_var s -> names := s :: !names
    | Ptyp_alias (_, s) -> names := s.txt :: !names
    | Ptyp_poly (vs, _) ->
        names := List.map (fun v -> v.Location.txt) vs @ !names
    | _ -> ());
    Ast_iterator.default_iterator.typ self t
  in
  let it = { Ast_iterator.default_iterator with typ } in
  it.typ it ct;
  !names

let fresh used =
  let rec go k =
    let name =
      String.make 1 (Char.chr (Char.code 'a' + (k mod 26)))
      ^ if k < 26 then "" else string_of_int (k / 26)
    in
    if List.mem name !used then go (k + 1)
    else (
      used := name :: !used;
      name)
  in
  go 0

exception Mismatch

(* [annotate ty ct]: [ct], printed from [ty], with an alias at the first
   occurrence of each node [ty] shares and its variable at the others, in
   printing order. [ty] and [ct] are walked together; objects, variants,
   polymorphic types and the constraints of a package are not entered. If
   their shapes ever disagree, [ct] is returned as printed. *)
let annotate ty ct =
  let counts = counts ty in
  let shared ty = candidate ty && Hashtbl.find counts (get_id ty) >= 2 in
  let used = ref (variable_names ct) in
  let names = Hashtbl.create 8 in
  let rec walk ty ct =
    if shared ty then (
      match Hashtbl.find_opt names (get_id ty) with
      | Some name -> { ct with ptyp_desc = Ptyp_var name }
      | None ->
          let name = fresh used in
          Hashtbl.add names (get_id ty) name;
          let inner = descend ty ct in
          {
            ct with
            ptyp_desc = Ptyp_alias (inner, Location.mknoloc name);
            ptyp_attributes = [];
          })
    else descend ty ct
  and descend ty ct =
    let desc =
      match (get_desc ty, ct.ptyp_desc) with
      | Tconstr (_, args, _), Ptyp_constr (lid, cargs)
        when List.compare_lengths args cargs = 0 ->
          Ptyp_constr (lid, List.map2 walk args cargs)
      | Ttuple tys, Ptyp_tuple cts
        when List.compare_lengths tys cts = 0
             && List.for_all2 (fun (l, _) (l', _) -> l = l') tys cts ->
          Ptyp_tuple (List.map2 (fun (_, t) (l, c) -> (l, walk t c)) tys cts)
      | Tarrow (l, arg, res, _), Ptyp_arrow (l', carg, cres) when l = l' ->
          let arg =
            match l with
            | Optional _ -> (
                (* [?x:t] is printed for a [t option], which a [.cmi] may
                   hold in a [Tpoly] with no variable. *)
                let rec strip ty =
                  match get_desc ty with Tpoly (t, []) -> strip t | _ -> ty
                in
                match get_desc (strip arg) with
                | Tconstr (p, [ t ], _) when Path.same p Predef.path_option ->
                    walk t carg
                | _ -> raise Mismatch)
            | Nolabel | Labelled _ -> walk arg carg
          in
          Ptyp_arrow (l, arg, walk res cres)
      | Tpoly (t, []), _ -> (walk t ct).ptyp_desc
      | Tpackage _, Ptyp_package _
      | (Tvar _ | Tunivar _), (Ptyp_var _ | Ptyp_any)
      | (Tobject _ | Tvariant _ | Tpoly _ | Tfunctor _), _ ->
          ct.ptyp_desc
      | _ -> raise Mismatch
    in
    { ct with ptyp_desc = desc }
  in
  if Hashtbl.fold (fun _ n found -> found || n >= 2) counts false then
    try walk ty ct with Mismatch -> ct
  else ct

let rec signature (sg : Types.signature) (psg : Parsetree.signature) =
  (* The k-th printed value named [x] is the k-th of [sg]. *)
  let values =
    ref
      (List.filter_map
         (function
           | Sig_value (id, vd, _) -> Some (Ident.name id, vd.val_type)
           | _ -> None)
         sg)
  in
  let take name =
    let rec go = function
      | [] -> (None, [])
      | (n, ty) :: rest when n = name -> (Some ty, rest)
      | x :: rest ->
          let found, rest = go rest in
          (found, x :: rest)
    in
    let found, rest = go !values in
    values := rest;
    found
  in
  let modules =
    List.filter_map
      (function
        | Sig_module (id, _, md, _, _) -> Some (Ident.name id, md.md_type)
        | _ -> None)
      sg
  in
  let module_decl md =
    match md.pmd_name.txt with
    | Some n -> (
        match List.assoc_opt n modules with
        | Some mty -> { md with pmd_type = modtype mty md.pmd_type }
        | None -> md)
    | None -> md
  in
  List.map
    (fun item ->
      match item.psig_desc with
      | Psig_value vd -> (
          match take vd.pval_name.txt with
          | Some ty ->
              {
                item with
                psig_desc =
                  Psig_value { vd with pval_type = annotate ty vd.pval_type };
              }
          | None -> item)
      | Psig_module md -> { item with psig_desc = Psig_module (module_decl md) }
      | Psig_recmodule mds ->
          { item with psig_desc = Psig_recmodule (List.map module_decl mds) }
      | _ -> item)
    psg

and modtype (mty : Types.module_type) pmty =
  match (mty, pmty.pmty_desc) with
  | Mty_signature sg, Pmty_signature psg ->
      { pmty with pmty_desc = Pmty_signature (signature sg psg) }
  | Mty_functor (_, result), Pmty_functor (param, presult) ->
      { pmty with pmty_desc = Pmty_functor (param, modtype result presult) }
  | _ -> pmty
