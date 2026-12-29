open Parsetree
module Source = Otterface_sig.Source

type t = {
  name : string;
  cmi : string;
  supplied : string option;
  real : Types.signature;
  signature : Parsetree.signature;
  text : string Lazy.t;
}

let source m = { Source.name = m.name; file = m.cmi; signature = m.signature }

let with_signature m signature =
  let m = { m with signature; text = lazy "" } in
  { m with text = lazy (Otterface_sig.Mockdir.text (source m)) }

let text m = Lazy.force m.text

let load ?interface cmi =
  let { Cmi_format.cmi_name; cmi_sign = real; _ } = Cmi_format.read_cmi cmi in
  (* Checks stop after translation and never link: a C external stays one,
     as [include] and [module type of] copy it into the unit's signature. *)
  let signature =
    match
      match interface with
      | None -> Source.load ~keep_externals:true ~sharing:true cmi
      | Some file -> Source.load ~keep_externals:true file
    with
    | [ s ] -> s.signature
    | _ -> assert false
  in
  with_signature
    {
      name = cmi_name;
      cmi;
      supplied = interface;
      real;
      signature = [];
      text = lazy "";
    }
    signature

(* The real declaration of type [name] in submodules [path] of [sg]. *)
let rec real_decl sg path name =
  let rec signature_of (mty : Types.module_type) =
    match mty with
    | Mty_signature sg -> Some sg
    | Mty_functor (_, res) -> signature_of res
    | _ -> None
  in
  match path with
  | [] ->
      List.find_map
        (function
          | Types.Sig_type (id, decl, _, _) when Ident.name id = name ->
              Some decl
          | _ -> None)
        sg
  | m :: rest ->
      List.find_map
        (function
          | Types.Sig_module (id, _, md, _, _) when Ident.name id = m -> (
              match signature_of md.md_type with
              | Some sg -> real_decl sg rest name
              | None -> None)
          | _ -> None)
        sg

let annotation v =
  let open Asttypes in
  let co, cn = Types.Variance.get_upper v in
  let _, _, inj = Types.Variance.get_lower v in
  ( (if co && not cn then Covariant
     else if cn && not co then Contravariant
     else NoVariance),
    if inj then Injective else NoInjectivity )

let abstract m path decl =
  let params =
    match real_decl m.real path decl.ptype_name.txt with
    | Some real
      when List.length real.type_variance = List.length decl.ptype_params ->
        List.map2
          (fun (ty, _) v -> (ty, annotation v))
          decl.ptype_params real.type_variance
    | _ -> decl.ptype_params
  in
  {
    decl with
    ptype_kind = Ptype_abstract;
    ptype_manifest = None;
    ptype_private = Public;
    ptype_params = params;
  }

let strip_variance ~variance ~injectivity decl =
  {
    decl with
    ptype_params =
      List.map
        (fun (ty, (v, i)) ->
          ( ty,
            ( (if variance then Asttypes.NoVariance else v),
              if injectivity then Asttypes.NoInjectivity else i ) ))
        decl.ptype_params;
  }

let occurs name ct =
  let found = ref false in
  let typ self t =
    (match t.ptyp_desc with
    | Ptyp_var n when n = name -> found := true
    | _ -> ());
    Ast_iterator.default_iterator.typ self t
  in
  let it = { Ast_iterator.default_iterator with typ } in
  it.typ it ct;
  !found

(* The aliases [Sharing] inserts are on a constructor, a tuple, an arrow or a
   package, and their variable does not occur inside: Printtyp's own aliases
   are on an object or a variant, or close a cycle, and cannot be dropped. *)
let sharing_aliases vd =
  let found = ref [] in
  let typ self t =
    (match t.ptyp_desc with
    | Ptyp_alias
        ( ({
             ptyp_desc =
               Ptyp_constr _ | Ptyp_tuple _ | Ptyp_arrow _ | Ptyp_package _;
             _;
           } as inner),
          name )
      when not (occurs name.txt inner) ->
        found := name.txt :: !found
    | _ -> ());
    Ast_iterator.default_iterator.typ self t
  in
  let it = { Ast_iterator.default_iterator with typ } in
  it.typ it vd.pval_type;
  List.rev !found

let drop_aliases ~keep vd =
  let dropped =
    List.filter (fun n -> not (List.mem n keep)) (sharing_aliases vd)
  in
  if dropped = [] then vd
  else
    let inners = Hashtbl.create 4 in
    let collect self t =
      (match t.ptyp_desc with
      | Ptyp_alias (inner, n) when List.mem n.txt dropped ->
          Hashtbl.replace inners n.txt inner
      | _ -> ());
      Ast_iterator.default_iterator.typ self t
    in
    let it = { Ast_iterator.default_iterator with typ = collect } in
    it.typ it vd.pval_type;
    (* In a copy of an alias's type, an alias inside refers to its binder,
       which stays where it was. *)
    let unbind =
      let typ m t =
        match t.ptyp_desc with
        | Ptyp_alias (_, n) -> { t with ptyp_desc = Ptyp_var n.txt }
        | _ -> Ast_mapper.default_mapper.typ m t
      in
      { Ast_mapper.default_mapper with typ }
    in
    let typ m t =
      match t.ptyp_desc with
      | Ptyp_alias (inner, n) when List.mem n.txt dropped ->
          m.Ast_mapper.typ m inner
      | Ptyp_var n when List.mem n dropped ->
          let copy = m.typ m (Hashtbl.find inners n) in
          unbind.typ unbind copy
      | _ -> Ast_mapper.default_mapper.typ m t
    in
    let m = { Ast_mapper.default_mapper with typ } in
    { vd with pval_type = m.typ m vd.pval_type }

let rec functor_result f (mty : module_type) =
  match mty.pmty_desc with
  | Pmty_signature sg -> { mty with pmty_desc = Pmty_signature (f sg) }
  | Pmty_functor (param, res) ->
      { mty with pmty_desc = Pmty_functor (param, functor_result f res) }
  | _ -> mty

let rec descends (mty : module_type) =
  match mty.pmty_desc with
  | Pmty_signature _ -> true
  | Pmty_functor (_, res) -> descends res
  | _ -> false

let map_signature f sg =
  let rec go path sg =
    let sg =
      List.map
        (fun item ->
          match item.psig_desc with
          | Psig_module ({ pmd_name = { txt = Some n; _ }; _ } as md)
            when descends md.pmd_type ->
              {
                item with
                psig_desc =
                  Psig_module
                    {
                      md with
                      pmd_type = functor_result (go (path @ [ n ])) md.pmd_type;
                    };
              }
          | _ -> item)
        sg
    in
    f path sg
  in
  go [] sg

let submodule_names sg =
  List.filter_map
    (fun item ->
      match item.psig_desc with
      | Psig_module ({ pmd_name = { txt = Some n; _ }; _ } as md)
        when descends md.pmd_type ->
          Some n
      | _ -> None)
    sg

let rec signature_in (mty : module_type) =
  match mty.pmty_desc with
  | Pmty_signature sg -> sg
  | Pmty_functor (_, res) -> signature_in res
  | _ -> raise Not_found

let rec get path sg =
  match path with
  | [] -> sg
  | m :: rest ->
      let sub =
        List.find_map
          (fun item ->
            match item.psig_desc with
            | Psig_module { pmd_name = { txt = Some n; _ }; pmd_type; _ }
              when n = m && descends pmd_type ->
                Some (signature_in pmd_type)
            | _ -> None)
          sg
      in
      get rest (match sub with Some s -> s | None -> raise Not_found)

let rec set path sub sg =
  match path with
  | [] -> sub
  | m :: rest ->
      List.map
        (fun item ->
          match item.psig_desc with
          | Psig_module ({ pmd_name = { txt = Some n; _ }; _ } as md)
            when n = m && descends md.pmd_type ->
              {
                item with
                psig_desc =
                  Psig_module
                    {
                      md with
                      pmd_type = functor_result (set rest sub) md.pmd_type;
                    };
              }
          | _ -> item)
        sg

let outline m =
  let f path sg =
    List.filter_map
      (fun item ->
        match item.psig_desc with
        | Psig_value _ | Psig_exception _ | Psig_typext _ -> None
        | Psig_type (rf, decls) ->
            Some
              {
                item with
                psig_desc = Psig_type (rf, List.map (abstract m path) decls);
              }
        | _ -> Some item)
      sg
  in
  with_signature m (map_signature f m.signature)

let seed ~values ~exceptions ~types m =
  let f _ sg =
    List.filter_map
      (fun item ->
        match item.psig_desc with
        | Psig_value vd ->
            if List.mem vd.pval_name.txt values then Some item else None
        | Psig_exception te ->
            if List.mem te.ptyexn_constructor.pext_name.txt exceptions then
              Some item
            else None
        | Psig_type (rf, decls) -> (
            match
              List.filter (fun d -> List.mem d.ptype_name.txt types) decls
            with
            | [] -> None
            | decls -> Some { item with psig_desc = Psig_type (rf, decls) })
        | _ -> Some item)
      sg
  in
  with_signature m (map_signature f m.signature)

let type_names m =
  let names = ref [] in
  let add (lid : Longident.t) = names := Longident.last lid :: !names in
  let super = Ast_iterator.default_iterator in
  let typ it (t : core_type) =
    (match t.ptyp_desc with
    | Ptyp_constr (lid, _) | Ptyp_class (lid, _) -> add lid.txt
    | _ -> ());
    super.typ it t
  in
  let with_constraint it (c : with_constraint) =
    (match c with
    | Pwith_type (lid, _) | Pwith_typesubst (lid, _) -> add lid.txt
    | _ -> ());
    super.with_constraint it c
  in
  let it = { super with typ; with_constraint } in
  it.signature it m.signature;
  List.sort_uniq compare !names

(* Merging two mocks of one unit. A .cmi holds at most one item of each kind
   and name in a signature (a shadowed value is dropped), so an item is known
   by its kind and name; a declaration of a group by its own name. *)
type key =
  | Value of string
  | Type of string
  | Exception of string
  | Extension of string list
  | Module of string
  | Modtype of string
  | Class of string
  | Class_type of string

let keys item =
  match item.psig_desc with
  | Psig_value vd -> [ Value vd.pval_name.txt ]
  | Psig_type (_, ds) | Psig_typesubst ds ->
      List.map (fun d -> Type d.ptype_name.txt) ds
  | Psig_exception te -> [ Exception te.ptyexn_constructor.pext_name.txt ]
  | Psig_typext te ->
      [ Extension (List.map (fun c -> c.pext_name.txt) te.ptyext_constructors) ]
  | Psig_module { pmd_name = { txt = Some n; _ }; _ }
  | Psig_modsubst { pms_name = { txt = n; _ }; _ } ->
      [ Module n ]
  | Psig_recmodule mds ->
      List.filter_map
        (fun md -> Option.map (fun n -> Module n) md.pmd_name.txt)
        mds
  | Psig_modtype mtd | Psig_modtypesubst mtd -> [ Modtype mtd.pmtd_name.txt ]
  | Psig_class cds -> List.map (fun cd -> Class cd.pci_name.txt) cds
  | Psig_class_type cds -> List.map (fun cd -> Class_type cd.pci_name.txt) cds
  | Psig_module { pmd_name = { txt = None; _ }; _ }
  | Psig_open _ | Psig_include _ | Psig_attribute _ | Psig_extension _ ->
      []

let merge_decl a b =
  let abstract d = d.ptype_kind = Ptype_abstract && d.ptype_manifest = None in
  match (abstract a, abstract b) with
  | true, true ->
      (* Both abstract: an annotation kept by either is needed. *)
      let params =
        List.map2
          (fun (ty, (va, ia)) (_, (vb, ib)) ->
            ( ty,
              ( (if va <> Asttypes.NoVariance then va else vb),
                if ia <> Asttypes.NoInjectivity then ia else ib ) ))
          a.ptype_params b.ptype_params
      in
      { a with ptype_params = params }
  | false, true -> a
  | true, false -> b
  | false, false ->
      (* Both concrete: the definition of one, the manifest of the other
         ([type t = X.u = A] pruned two ways). *)
      let base = if a.ptype_kind <> Ptype_abstract then a else b in
      let manifest =
        match a.ptype_manifest with
        | Some _ as m -> m
        | None -> b.ptype_manifest
      in
      { base with ptype_manifest = manifest }

let rec merge_signature skeleton a b =
  let index sg =
    List.concat_map (fun item -> List.map (fun k -> (k, item)) (keys item)) sg
  in
  let ia = index a and ib = index b and is = index skeleton in
  List.iter
    (fun (k, _) ->
      if not (List.mem_assoc k is) then
        invalid_arg "Mock.merge: an item is not in the real interface")
    (ia @ ib);
  let find k = (List.assoc_opt k ia, List.assoc_opt k ib) in
  List.filter_map
    (fun item ->
      match item.psig_desc with
      | Psig_attribute _ -> Some item
      | Psig_type (rf, ds) -> (
          let decl d =
            let k = Type d.ptype_name.txt in
            let get = function
              | Some { psig_desc = Psig_type (_, ds); _ } ->
                  List.find_opt
                    (fun d' -> d'.ptype_name.txt = d.ptype_name.txt)
                    ds
              | _ -> None
            in
            let a, b = find k in
            match (get a, get b) with
            | Some a, Some b -> Some (merge_decl a b)
            | (Some _ as d), None | None, (Some _ as d) -> d
            | None, None -> None
          in
          match List.filter_map decl ds with
          | [] -> None
          | ds -> Some { item with psig_desc = Psig_type (rf, ds) })
      | Psig_recmodule mds -> (
          let decl md =
            match md.pmd_name.txt with
            | None -> None
            | Some n -> (
                let get = function
                  | Some { psig_desc = Psig_recmodule mds; _ } ->
                      List.find_opt (fun md' -> md'.pmd_name.txt = Some n) mds
                  | _ -> None
                in
                let a, b = find (Module n) in
                match get a with Some _ as md -> md | None -> get b)
          in
          match List.filter_map decl mds with
          | [] -> None
          | mds -> Some { item with psig_desc = Psig_recmodule mds })
      | _ -> (
          match keys item with
          | [] ->
              (* An [include], an [open], an extension or a [module _], in an
                 interface written by hand: pruning keeps or drops it whole,
                 so either mock holds it as the skeleton does. *)
              if List.mem item a || List.mem item b then Some item else None
          | k :: _ -> (
              match find k with
              | None, None -> None
              | Some a, None -> Some a
              | None, Some b -> Some b
              | Some a, Some b -> Some (merge_item item a b))))
    skeleton

and merge_item skeleton a b =
  match (skeleton.psig_desc, a.psig_desc, b.psig_desc) with
  | Psig_module s, Psig_module ma, Psig_module mb
    when descends s.pmd_type && descends ma.pmd_type && descends mb.pmd_type ->
      let sg =
        merge_signature (signature_in s.pmd_type) (signature_in ma.pmd_type)
          (signature_in mb.pmd_type)
      in
      {
        a with
        psig_desc =
          Psig_module
            { ma with pmd_type = functor_result (fun _ -> sg) ma.pmd_type };
      }
  | Psig_value s, Psig_value va, Psig_value vb ->
      (* Pruning only drops a value's aliases: the real one has them all, and
         names them the same way in every mock. *)
      let keep = sharing_aliases va @ sharing_aliases vb in
      { a with psig_desc = Psig_value (drop_aliases ~keep s) }
  | ( _,
      Psig_modtype { pmtd_type = None; _ },
      Psig_modtype { pmtd_type = Some _; _ } ) ->
      b
  | _ -> a

let merge a b =
  if a.name <> b.name then invalid_arg "Mock.merge: two different units";
  let skeleton = (load ?interface:a.supplied a.cmi).signature in
  with_signature a (merge_signature skeleton a.signature b.signature)
