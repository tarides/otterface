open Parsetree

type scope = {
  mocks : (string * signature) list;
  real : (string * signature option) list;
  opaque_units : string list;
  stdlib : bool;
}

(* Where a name is looked up, innermost first. Any item of a signature is in
   scope, before or after the name: a name the compiler finds is found here
   too, the converse need not hold. *)
type frame =
  | Top of string  (** The initial environment of this unit's mock. *)
  | In of signature * frame
  | Param of string * module_type * frame  (** A functor's parameter. *)
  | Opaque of frame  (** Inside a local open or a functor type. *)

(* What a module path can lead to: a signature, with the frame in which the
   names of its items resolve, or something not modelled. Several when the
   path has several readings; none when it leads nowhere. *)
type view = Items of signature * frame | Unknown_module

(* [Missing] only when no binding the compiler could use declares the name;
   [Unknown] when something not modelled might. *)
type verdict = Found | Unknown | Missing

(* Items whose names cannot be listed. *)
let opaque items =
  List.exists
    (fun item ->
      match item.psig_desc with
      | Psig_include _ | Psig_open _ | Psig_extension _ -> true
      | _ -> false)
    items

let declares_type name item =
  match item.psig_desc with
  | Psig_type (_, ds) | Psig_typesubst ds ->
      List.exists (fun d -> d.ptype_name.txt = name) ds
  | Psig_class cs -> List.exists (fun c -> c.pci_name.txt = name) cs
  | Psig_class_type cs -> List.exists (fun c -> c.pci_name.txt = name) cs
  | _ -> false

let declares_class name item =
  match item.psig_desc with
  | Psig_class cs -> List.exists (fun c -> c.pci_name.txt = name) cs
  | _ -> false

let declares_class_type name item =
  declares_class name item
  ||
  match item.psig_desc with
  | Psig_class_type cs -> List.exists (fun c -> c.pci_name.txt = name) cs
  | _ -> false

let declares_value name item =
  match item.psig_desc with
  | Psig_value vd -> vd.pval_name.txt = name
  | _ -> false

let declares_modtype name item =
  match item.psig_desc with
  | Psig_modtype d | Psig_modtypesubst d -> d.pmtd_name.txt = name
  | _ -> false

(* A type [name] whose definition satisfies [has] (it has a constructor, or a
   field). *)
let defines name has item =
  match item.psig_desc with
  | Psig_type (_, ds) ->
      List.exists (fun d -> d.ptype_name.txt = name && has d.ptype_kind) ds
  | _ -> false

let module_decls name items =
  List.concat_map
    (fun item ->
      match item.psig_desc with
      | Psig_module { pmd_name = { txt = Some n; _ }; pmd_type; _ }
        when n = name ->
          [ pmd_type ]
      | Psig_recmodule mds ->
          List.filter_map
            (fun md ->
              if md.pmd_name.txt = Some name then Some md.pmd_type else None)
            mds
      | Psig_modsubst { pms_name; pms_manifest; _ } when pms_name.txt = name ->
          [ Ast_helper.Mty.alias pms_manifest ]
      | _ -> [])
    items

let modtype_decls name items =
  List.filter_map
    (fun item ->
      match item.psig_desc with
      | (Psig_modtype d | Psig_modtypesubst d) when d.pmtd_name.txt = name ->
          Some d.pmtd_type
      | _ -> None)
    items

let opens_stdlib s unit =
  s.stdlib && not (Otterface_sig.Ocamlc.nopervasives unit)

(* The views of compilation unit [name], seen from the mock of [from]. *)
let unit_views s ~from name =
  if name = from then [ Unknown_module ]
  else
    match List.assoc_opt name s.mocks with
    | Some items -> [ Items (items, In (items, Top name)) ]
    | None -> (
        match List.assoc_opt name s.real with
        | Some (Some items) -> [ Items (items, In (items, Top name)) ]
        | Some None -> [ Unknown_module ]
        | None ->
            if List.mem name s.opaque_units then [ Unknown_module ] else [])

let stdlib_view s =
  match unit_views s ~from:"" "Stdlib" with [ v ] -> v | _ -> Unknown_module

(* Aliases may form cycles ([module List = List] reads itself, since every
   item is in scope): past this depth, a module is not modelled. *)
let max_depth = 32

let rec views_of_mt s depth frame mt =
  if depth > max_depth then [ Unknown_module ]
  else
    match mt.pmty_desc with
    | Pmty_signature items -> [ Items (items, In (items, frame)) ]
    | Pmty_ident lid ->
        List.concat_map
          (function
            | Some (Some mt, f) -> views_of_mt s (depth + 1) f mt
            | Some (None, _) | None -> [ Unknown_module ])
          (modtypes s depth frame lid.txt)
    | Pmty_alias lid -> modules s (depth + 1) frame lid.txt
    | Pmty_with (mt, cs) ->
        (* [with module N = P] gives [N] the components of [P], which the
           constrained module type does not list. *)
        if List.exists (function Pwith_module _ -> true | _ -> false) cs then
          [ Unknown_module ]
        else views_of_mt s (depth + 1) frame mt
    | Pmty_functor _ | Pmty_typeof _ | Pmty_extension _ -> [ Unknown_module ]

and component_modules s depth view name =
  match view with
  | Unknown_module -> [ Unknown_module ]
  | Items (items, inner) ->
      List.concat_map
        (views_of_mt s (depth + 1) inner)
        (module_decls name items)
      @ if opaque items then [ Unknown_module ] else []

and modules s depth frame : Longident.t -> view list = function
  | Longident.Lident n -> modules_named s depth frame n
  | Ldot (p, n) ->
      List.concat_map
        (fun v -> component_modules s depth v n.txt)
        (modules s depth frame p.txt)
  | Lapply _ -> [ Unknown_module ]

and modules_named s depth frame n =
  match frame with
  | In (items, parent) ->
      component_modules s depth (Items (items, frame)) n
      @ modules_named s depth parent n
  | Param (p, mt, parent) ->
      (if p = n then views_of_mt s (depth + 1) parent mt else [])
      @ modules_named s depth parent n
  | Opaque _ -> [ Unknown_module ]
  | Top u ->
      (if opens_stdlib s u then component_modules s depth (stdlib_view s) n
       else [])
      @ unit_views s ~from:u n

(* The declarations of module type [lid]: [Some (definition, frame)], or
   [None] where it cannot be told. *)
and modtypes s depth frame :
    Longident.t -> (module_type option * frame) option list = function
  | Longident.Lident n -> modtypes_named s depth frame n
  | Ldot (p, n) ->
      List.concat_map
        (fun v -> modtypes_in v n.txt)
        (modules s depth frame p.txt)
  | Lapply _ -> [ None ]

and modtypes_in view n =
  match view with
  | Unknown_module -> [ None ]
  | Items (items, inner) ->
      List.map (fun d -> Some (d, inner)) (modtype_decls n items)
      @ if opaque items then [ None ] else []

and modtypes_named s depth frame n =
  match frame with
  | In (items, parent) ->
      modtypes_in (Items (items, frame)) n @ modtypes_named s depth parent n
  | Param (_, _, parent) -> modtypes_named s depth parent n
  | Opaque _ -> [ None ]
  | Top u -> if opens_stdlib s u then modtypes_in (stdlib_view s) n else []

let best views found =
  if
    List.exists
      (function Items (items, _) -> List.exists found items | _ -> false)
      views
  then Found
  else if
    List.exists
      (function Unknown_module -> true | Items (items, _) -> opaque items)
      views
  then Unknown
  else Missing

let predefined name =
  match Env.find_type_by_name (Longident.Lident name) Env.initial with
  | _ -> true
  | exception Not_found -> false

(* A type or class type: [found] tells a declaration of [name]. *)
let rec named s frame ~predef found name =
  match frame with
  | In (items, parent) ->
      if List.exists (found name) items then Found
      else if opaque items then Unknown
      else named s parent ~predef found name
  | Param (_, _, parent) -> named s parent ~predef found name
  | Opaque _ -> Unknown
  | Top u ->
      if predef && predefined name then Found
      else if opens_stdlib s u then best [ stdlib_view s ] (found name)
      else Missing

let type_like s frame ~predef found = function
  | Longident.Lident n -> named s frame ~predef found n
  | Ldot (p, n) -> best (modules s 0 frame p.txt) (found n.txt)
  | Lapply _ -> Unknown

let modtype s frame lid =
  let ds = modtypes s 0 frame lid in
  if List.exists Option.is_some ds then Found
  else if ds <> [] then Unknown
  else Missing

exception Unbound of string

let name lid = String.concat "." (Longident.flatten lid)

(* Every name a mock uses must resolve. *)
let check_mock s (unit, items) =
  let frame = ref (In (items, Top unit)) in
  let use what verdict lid =
    if verdict = Missing then
      raise (Unbound (Printf.sprintf "%s: unbound %s %s" unit what (name lid)))
  in
  let within f k =
    let saved = !frame in
    frame := f;
    Fun.protect ~finally:(fun () -> frame := saved) k
  in
  let super = Ast_iterator.default_iterator in
  let typ (it : Ast_iterator.iterator) t =
    match t.ptyp_desc with
    | Ptyp_constr (lid, _) ->
        use "type"
          (type_like s !frame ~predef:true declares_type lid.txt)
          lid.txt;
        super.typ it t
    | Ptyp_class (lid, _) ->
        use "class type"
          (type_like s !frame ~predef:false declares_class_type lid.txt)
          lid.txt;
        super.typ it t
    | Ptyp_package { ppt_path; _ } ->
        use "module type" (modtype s !frame ppt_path.txt) ppt_path.txt;
        super.typ it t
    | Ptyp_open _ | Ptyp_functor _ ->
        within (Opaque !frame) (fun () -> super.typ it t)
    | _ -> super.typ it t
  in
  let module_type (it : Ast_iterator.iterator) mt =
    match mt.pmty_desc with
    | Pmty_ident lid -> use "module type" (modtype s !frame lid.txt) lid.txt
    | Pmty_signature items ->
        within
          (In (items, !frame))
          (fun () -> List.iter (it.signature_item it) items)
    | Pmty_functor (Named (n, arg), body) ->
        it.module_type it arg;
        let f =
          match n.txt with Some n -> Param (n, arg, !frame) | None -> !frame
        in
        within f (fun () -> it.module_type it body)
    | Pmty_functor (Unit, body) -> it.module_type it body
    | Pmty_with (mt, cs) ->
        it.module_type it mt;
        List.iter
          (function
            | Pwith_type (_, d) | Pwith_typesubst (_, d) ->
                it.type_declaration it d
            | Pwith_modtype (_, mt) | Pwith_modtypesubst (_, mt) ->
                it.module_type it mt
            | Pwith_module _ | Pwith_modsubst _ -> ())
          cs
    | Pmty_alias _ | Pmty_typeof _ | Pmty_extension _ -> ()
  in
  let signature_item (it : Ast_iterator.iterator) item =
    match item.psig_desc with
    | Psig_typext te ->
        use "type"
          (type_like s !frame ~predef:true declares_type te.ptyext_path.txt)
          te.ptyext_path.txt;
        super.signature_item it item
    | Psig_include incl -> it.module_type it incl.pincl_mod
    | Psig_open _ | Psig_modsubst _ | Psig_attribute _ | Psig_extension _ -> ()
    | _ -> super.signature_item it item
  in
  let class_type (it : Ast_iterator.iterator) ct =
    match ct.pcty_desc with
    | Pcty_constr (lid, _) ->
        use "class type"
          (type_like s !frame ~predef:false declares_class_type lid.txt)
          lid.txt;
        super.class_type it ct
    | Pcty_open _ -> within (Opaque !frame) (fun () -> super.class_type it ct)
    | _ -> super.class_type it ct
  in
  let it =
    {
      super with
      typ;
      module_type;
      signature_item;
      class_type;
      attribute = (fun _ _ -> ());
      extension = (fun _ _ -> ());
    }
  in
  List.iter (it.signature_item it) items

(* A name the unit resolves into another unit. *)
let check_use s (space, path) =
  match path with
  | unit :: (_ :: _ as rest) -> (
      let rec go views = function
        | [ last ] -> (views, last)
        | m :: rest ->
            go (List.concat_map (fun v -> component_modules s 0 v m) views) rest
        | [] -> assert false
      in
      let views, last = go (unit_views s ~from:"" unit) rest in
      let found, what =
        match space with
        | Walk.Value -> (declares_value last, "value")
        | Walk.Type -> (declares_type last, "type")
        | Walk.Module_type -> (declares_modtype last, "module type")
        | Walk.Class -> (declares_class last, "class")
        | Walk.Class_type -> (declares_class_type last, "class type")
        | Walk.Constructor c ->
            ( defines last (function
                | Ptype_variant cs ->
                    List.exists (fun cd -> cd.pcd_name.txt = c) cs
                | _ -> false),
              "constructor " ^ c ^ " of type" )
        | Walk.Field f ->
            ( defines last (function
                | Ptype_record ls ->
                    List.exists (fun ld -> ld.pld_name.txt = f) ls
                | _ -> false),
              "field " ^ f ^ " of type" )
      in
      match best views found with
      | Missing ->
          raise
            (Unbound
               (Printf.sprintf "the unit: unbound %s %s" what
                  (String.concat "." path)))
      | Found | Unknown -> ())
  | _ -> ()

let find s ~uses =
  match
    List.iter (check_mock s) s.mocks;
    List.iter (check_use s) uses
  with
  | () -> None
  | exception Unbound what -> Some what
