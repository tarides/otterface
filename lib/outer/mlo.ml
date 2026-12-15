open Parsetree

let unused = Ast_helper.Attr.mk (Location.mknoloc "otterface.unused") (PStr [])

let mark ~used sg =
  let is_used ty name = List.mem (ty, name) used in
  let attrs ty name attrs =
    if is_used ty name then attrs else attrs @ [ unused ]
  in
  let decl d =
    let ty = d.ptype_name.txt in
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
                     pcd_attributes = attrs ty cd.pcd_name.txt cd.pcd_attributes;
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
                     pld_attributes = attrs ty ld.pld_name.txt ld.pld_attributes;
                   })
                 lds);
        }
    | _ -> d
  in
  Mock.map_signature
    (fun _ sg ->
      List.map
        (fun item ->
          match item.psig_desc with
          | Psig_type (rf, ds) ->
              { item with psig_desc = Psig_type (rf, List.map decl ds) }
          | _ -> item)
        sg)
    sg

let print ~used mocks =
  let items =
    List.map
      (fun (m : Mock.t) ->
        Ast_helper.Sig.module_
          (Ast_helper.Md.mk
             (Location.mknoloc (Some m.name))
             (Ast_helper.Mty.signature (mark ~used m.signature))))
      mocks
  in
  Format.asprintf "%a@." Pprintast.signature items
