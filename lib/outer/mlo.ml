open Parsetree

let unused = Ast_helper.Attr.mk (Location.mknoloc "otterface.unused") (PStr [])

let supplied =
  Ast_helper.Attr.mk (Location.mknoloc "otterface.supplied") (PStr [])

(* [used] names a type by its path in the unit ([Bar.Sub.t]). A path that
   does not name a mock's type in so many words (through a functor
   application, or a module of the unit) is matched by the type's last name
   only: a constructor is marked only when no use could be its own. *)
let mark ~used ~units name sg =
  let exact p =
    (not (String.contains p '('))
    &&
    match String.index_opt p '.' with
    | Some i -> List.mem (String.sub p 0 i) units
    | None -> false
  in
  let last p =
    match String.rindex_opt p '.' with
    | Some i -> String.sub p (i + 1) (String.length p - i - 1)
    | None -> p
  in
  let decl path d =
    let ty = String.concat "." ((name :: path) @ [ d.ptype_name.txt ]) in
    let is_used c =
      List.exists
        (fun (p, c') ->
          c' = c && if exact p then p = ty else last p = d.ptype_name.txt)
        used
    in
    let attrs c attrs = if is_used c then attrs else attrs @ [ unused ] in
    match d.ptype_kind with
    | Ptype_variant cds ->
        {
          d with
          ptype_kind =
            Ptype_variant
              (List.map
                 (fun cd ->
                   {
                     cd with
                     pcd_attributes = attrs cd.pcd_name.txt cd.pcd_attributes;
                   })
                 cds);
        }
    | Ptype_record lds ->
        {
          d with
          ptype_kind =
            Ptype_record
              (List.map
                 (fun ld ->
                   {
                     ld with
                     pld_attributes = attrs ld.pld_name.txt ld.pld_attributes;
                   })
                 lds);
        }
    | _ -> d
  in
  Mock.map_signature
    (fun path sg ->
      List.map
        (fun item ->
          match item.psig_desc with
          | Psig_type (rf, ds) ->
              { item with psig_desc = Psig_type (rf, List.map (decl path) ds) }
          | _ -> item)
        sg)
    sg

let print ?source_names ~used mocks =
  let units = List.map (fun (m : Mock.t) -> m.name) mocks in
  let marked =
    List.map
      (fun (m : Mock.t) ->
        let sg = mark ~used ~units m.name m.signature in
        (* A floating attribute, which [Names.sources] moves with the
           signature wherever it prints the unit. *)
        ( m.name,
          if m.supplied = None then sg
          else Ast_helper.Sig.attribute supplied :: sg ))
      mocks
  in
  let modules =
    match source_names with
    | None -> marked
    | Some opened -> Names.sources ~opened marked
  in
  let items =
    List.map
      (fun (name, sg) ->
        Ast_helper.Sig.module_
          (Ast_helper.Md.mk
             (Location.mknoloc (Some name))
             (Ast_helper.Mty.signature sg)))
      modules
  in
  if items = [] then ""
  else Format.asprintf "%a@." Otterface_sig.Source.print_signature items
