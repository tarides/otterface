open Parsetree
module Source = Otterface_sig.Source

type t = {
  name : string;
  cmi : string;
  real : Types.signature;
  signature : Parsetree.signature;
  text : string Lazy.t;
}

let source m = { Source.name = m.name; file = m.cmi; signature = m.signature }

let with_signature m signature =
  let m = { m with signature; text = lazy "" } in
  { m with text = lazy (Otterface_sig.Mockdir.text (source m)) }

let text m = Lazy.force m.text

let load cmi =
  let real = (Cmi_format.read_cmi cmi).cmi_sign in
  match Source.load cmi with
  | [ s ] ->
      with_signature
        { name = s.name; cmi; real; signature = []; text = lazy "" }
        s.signature
  | _ -> assert false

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
