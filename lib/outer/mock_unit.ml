open Parsetree

let name = "Otterface_mocks"

(* Every module name a signature declares, at any depth, functor parameters
   included: a path in it whose head is one of them may not be global. *)
let declared sg =
  let names = ref [] in
  let add = function Some n -> names := n :: !names | None -> () in
  let open Ast_iterator in
  let it =
    {
      default_iterator with
      module_declaration =
        (fun it md ->
          add md.pmd_name.txt;
          default_iterator.module_declaration it md);
      module_substitution =
        (fun it ms ->
          add (Some ms.pms_name.txt);
          default_iterator.module_substitution it ms);
      module_type =
        (fun it mty ->
          (match mty.pmty_desc with
          | Pmty_functor (Named (n, _), _) -> add n.txt
          | _ -> ());
          default_iterator.module_type it mty);
    }
  in
  it.signature it sg;
  !names

let head lid = List.hd (Longident.flatten lid)

(* The top-level aliases of a member whose target's head is a member, and not
   a module the member declared before. *)
let aliases members sg =
  let _, acc =
    List.fold_left
      (fun (seen, acc) item ->
        match item.psig_desc with
        | Psig_module { pmd_name = { txt = Some x; _ }; pmd_type; _ } -> (
            let seen = x :: seen in
            match pmd_type.pmty_desc with
            | Pmty_alias { txt; _ }
              when List.mem (head txt) members && not (List.mem (head txt) seen)
              ->
                (seen, (x, txt) :: acc)
            | _ -> (seen, acc))
        | Psig_recmodule mds ->
            (List.filter_map (fun md -> md.pmd_name.txt) mds @ seen, acc)
        | _ -> (seen, acc))
      ([], []) sg
  in
  acc

(* A mapper applying [f] to every path in scope that a signature names: not
   the first path of a [with] constraint, which names an item of the
   constrained signature. *)
let mapper f =
  let open Ast_mapper in
  let lid (l : Longident.t Location.loc) = { l with txt = f l.txt } in
  {
    default_mapper with
    typ =
      (fun m t ->
        let t =
          match t.ptyp_desc with
          | Ptyp_constr (l, a) -> { t with ptyp_desc = Ptyp_constr (lid l, a) }
          | Ptyp_class (l, a) -> { t with ptyp_desc = Ptyp_class (lid l, a) }
          | _ -> t
        in
        default_mapper.typ m t);
    package_type =
      (fun m p ->
        default_mapper.package_type m { p with ppt_path = lid p.ppt_path });
    module_type =
      (fun m t ->
        let t =
          match t.pmty_desc with
          | Pmty_ident l -> { t with pmty_desc = Pmty_ident (lid l) }
          | Pmty_alias l -> { t with pmty_desc = Pmty_alias (lid l) }
          | _ -> t
        in
        default_mapper.module_type m t);
    module_expr =
      (fun m e ->
        let e =
          match e.pmod_desc with
          | Pmod_ident l -> { e with pmod_desc = Pmod_ident (lid l) }
          | _ -> e
        in
        default_mapper.module_expr m e);
    with_constraint =
      (fun m c ->
        let c =
          match c with
          | Pwith_module (a, b) -> Pwith_module (a, lid b)
          | Pwith_modsubst (a, b) -> Pwith_modsubst (a, lid b)
          | c -> c
        in
        default_mapper.with_constraint m c);
    type_extension =
      (fun m te ->
        default_mapper.type_extension m
          { te with ptyext_path = lid te.ptyext_path });
    extension_constructor =
      (fun m ec ->
        let ec =
          match ec.pext_kind with
          | Pext_rebind l -> { ec with pext_kind = Pext_rebind (lid l) }
          | _ -> ec
        in
        default_mapper.extension_constructor m ec);
    class_type =
      (fun m ct ->
        let ct =
          match ct.pcty_desc with
          | Pcty_constr (l, a) -> { ct with pcty_desc = Pcty_constr (lid l, a) }
          | _ -> ct
        in
        default_mapper.class_type m ct);
    open_description =
      (fun m od ->
        default_mapper.open_description m
          { od with popen_expr = lid od.popen_expr });
    module_substitution =
      (fun m ms ->
        default_mapper.module_substitution m
          { ms with pms_manifest = lid ms.pms_manifest });
  }

let rewrite members =
  let names = List.map fst members in
  let table = List.map (fun (n, sg) -> (n, aliases names sg)) members in
  List.map
    (fun (q, sg) ->
      let local = declared sg in
      let rec path (lid : Longident.t) : Longident.t =
        match lid with
        | Lident _ -> lid
        | Lapply (a, b) ->
            Lapply ({ a with txt = path a.txt }, { b with txt = path b.txt })
        | Ldot (p, x) -> (
            let p' = path p.txt in
            let keep () = Longident.Ldot ({ p with txt = p' }, x) in
            match p' with
            | Lident pn when pn <> q && not (List.mem pn local) -> (
                match List.assoc_opt pn table with
                | Some aliases -> (
                    match List.assoc_opt x.txt aliases with
                    | Some target when not (List.mem (head target) local) ->
                        path target
                    | _ -> keep ())
                | None -> keep ())
            | _ -> keep ())
      in
      let m = mapper path in
      (q, m.signature m sg))
    members

let text members =
  let b = Buffer.create 4096 in
  let starts, _ =
    List.fold_left
      (fun (starts, line) (n, sg) ->
        let s =
          Format.asprintf "module %s : sig@.%a@.end@." n Pprintast.signature sg
        in
        Buffer.add_string b s;
        let lines =
          String.fold_left (fun k c -> if c = '\n' then k + 1 else k) 0 s
        in
        ((line, n) :: starts, line + lines))
      ([], 1) members
  in
  ( Buffer.contents b,
    fun l ->
      List.find_map
        (fun (start, n) -> if l >= start then Some n else None)
        starts )

let member sg name =
  let subst =
    List.fold_left
      (fun s -> function
        | Types.Sig_module (id, _, _, _, _) ->
            Subst.add_module id
              (Path.Pident (Ident.create_persistent (Ident.name id)))
              s
        | _ -> s)
      Subst.identity sg
  in
  match
    List.find_map
      (function
        | Types.Sig_module (id, _, { md_type = Mty_signature s; _ }, _, _)
          when Ident.name id = name ->
            Some s
        | _ -> None)
      sg
  with
  | Some s -> Subst.signature Keep subst s
  | None -> raise Not_found
