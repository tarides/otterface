open Typedtree

type space =
  | Value
  | Type
  | Module_type
  | Class
  | Class_type
  | Constructor of string
  | Field of string

type t = {
  fingerprint : string list;
  used : (string * string) list;
  values : string list;
  types : string list;
  module_uses : string list;
  imports : string list;
  aliases : string list;
  resolved : (space * string list) list;
}

(* Two spellings that name the same thing are made one:
   - weak type variables are numbered by a counter global to the process, so
     the same build printed twice may differ only by those numbers;
   - [Printtyp] prints the alias path [Stdlib.Digest.t] as [Digest.t], while
     the mock of a unit that shadows [Stdlib] with a submodule of its own
     (compiler-libs' [Misc]) must name the unit, [Stdlib__Digest.t]. *)
let normalize s =
  let b = Buffer.create (String.length s) in
  let n = String.length s in
  let at i w =
    i + String.length w <= n && String.sub s i (String.length w) = w
  in
  let rec go i =
    if i < n then
      if at i "_weak" then begin
        Buffer.add_string b "_weak";
        let j = ref (i + 5) in
        while !j < n && s.[!j] >= '0' && s.[!j] <= '9' do
          incr j
        done;
        go !j
      end
      else if
        at i "Stdlib__"
        && (i = 0
           ||
           match s.[i - 1] with
           | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '\'' -> false
           | _ -> true)
      then go (i + 8)
      else begin
        Buffer.add_char b s.[i];
        go (i + 1)
      end
  in
  go 0;
  Buffer.contents b

(* Printed without an environment: paths come out as they are, so the result
   does not depend on what the mocks make visible. On one line, with spaces
   collapsed: where Format breaks a line depends on the length of what it
   prints, so two spellings of the same path would break differently. *)
let print pp x =
  Printtyp.wrap_printing_env ~error:false Env.empty (fun () ->
      let b = Buffer.create 256 in
      let ppf = Format.formatter_of_buffer b in
      Format.pp_set_margin ppf 1_000_000;
      Format.pp_set_max_indent ppf 999_999;
      Format.fprintf ppf "%a@?" pp x;
      let text = normalize (Buffer.contents b) in
      String.split_on_char '\n' text
      |> List.concat_map (String.split_on_char ' ')
      |> List.filter (( <> ) "")
      |> String.concat " ")

(* [Path.name] without escaping keywords. *)
let rec plain_name : Path.t -> string = function
  | Pident id -> Ident.name id
  | Pdot (p, s) | Pextra_ty (p, Pcstr_ty s) -> plain_name p ^ "." ^ s
  | Papply (p1, p2) -> plain_name p1 ^ "(" ^ plain_name p2 ^ ")"
  | Pextra_ty (p, Pext_ty) -> plain_name p

let global_head p =
  let id = Path.head p in
  if Ident.global id then Some (Ident.name id) else None

(* A path into another compilation unit, as its unit and components, through
   the unit's own module aliases ([aliases], [module S = Lib.Set], whose
   components are the target's); [None] through a functor application or an
   inline record, or for a predefined name. *)
let unit_path aliases p =
  let rec go depth acc : Path.t -> _ = function
    | Pident id -> (
        match Ident.Tbl.find_opt aliases id with
        | Some p when depth < 32 -> go (depth + 1) acc p
        | _ ->
            if Ident.global id && not (Ident.is_predef id) then
              Some (Ident.name id :: acc)
            else None)
    | Pdot (p, s) -> go depth (s :: acc) p
    | Papply _ | Pextra_ty _ -> None
  in
  match go 0 [] p with Some (_ :: _ :: _ as path) -> Some path | _ -> None

type acc = {
  mutable facts : string list;
  mutable used : (string * string) list;
  mutable values : string list;
  mutable types : string list;
  mutable module_uses : string list;
  mutable resolved : (space * string list) list;
}

(* The iterator over a typed tree: every path that resolves a name, as a
   fact. *)
let iterator acc =
  let add s = acc.facts <- s :: acc.facts in
  (* The modules bound to a path, met before their uses. *)
  let aliases = Ident.Tbl.create 16 in
  let resolve space p =
    Option.iter
      (fun path -> acc.resolved <- (space, path) :: acc.resolved)
      (unit_path aliases p)
  in
  let path ?space tag p =
    add (tag ^ Path.name p);
    Option.iter (fun space -> resolve space p) space
  in
  let value p ty =
    add ("v:" ^ Path.name p ^ " : " ^ print Printtyp.type_expr ty);
    acc.values <- Path.last p :: acc.values;
    resolve Value p
  in
  (* [used] keys a constructor or field by its type's path, through module
     aliases, so that it can be told apart from a namesake elsewhere. The
     path is not escaped: [Mlo] compares it with the names of the
     Parsetree ([match], not [\#match]). *)
  let owner env ty = plain_name (Env.normalize_type_path None env ty) in
  let cstr env (c : Data_types.constructor_description) =
    let ty = Data_types.cstr_res_type_path c in
    add ("c:" ^ c.cstr_name ^ "/" ^ Path.name ty);
    (match c.cstr_tag with
    | Cstr_extension _ -> ()
    | Cstr_constant _ | Cstr_block _ | Cstr_unboxed ->
        resolve (Constructor c.cstr_name) ty);
    acc.types <- Path.last ty :: acc.types;
    acc.used <- (owner env ty, c.cstr_name) :: acc.used
  in
  let label env ~use (l : Data_types.label_description) =
    let ty = Data_types.lbl_res_type_path l in
    add ("l:" ^ l.lbl_name ^ "/" ^ Path.name ty);
    resolve (Field l.lbl_name) ty;
    acc.types <- Path.last ty :: acc.types;
    if use then acc.used <- (owner env ty, l.lbl_name) :: acc.used
  in
  let super = Tast_iterator.default_iterator in
  let expr it (e : expression) =
    let env = e.exp_env in
    (match e.exp_desc with
    | Texp_ident (p, _, _) -> value p e.exp_type
    | Texp_construct (_, c, _) -> cstr env c
    | Texp_field (_, _, l) | Texp_setfield (_, _, l, _) -> label env ~use:true l
    | Texp_record { fields; _ } ->
        Array.iter
          (fun (l, def) ->
            label env l
              ~use:(match def with Overridden _ -> true | Kept _ -> false))
          fields
    | Texp_new (p, _, _) -> path ~space:Class "k:" p
    | Texp_letop { let_; ands; _ } ->
        List.iter
          (fun (b : binding_op) -> value b.bop_op_path b.bop_op_type)
          (let_ :: ands)
    | _ -> ());
    super.expr it e
  in
  let pat : type k. Tast_iterator.iterator -> k general_pattern -> unit =
   fun it p ->
    let env = p.pat_env in
    (match p.pat_desc with
    | Tpat_construct (_, c, _, _) -> cstr env c
    | Tpat_record (fields, _) ->
        List.iter (fun (_, l, _) -> label env ~use:true l) fields
    | _ -> ());
    List.iter
      (fun (extra, _, _) ->
        match extra with
        | Tpat_type (p, _) -> path ~space:Type "t:" p
        | Tpat_open (p, _, _) -> path "o:" p
        | _ -> ())
      p.pat_extra;
    super.pat it p
  in
  let typ it (t : core_type) =
    (match t.ctyp_desc with
    | Ttyp_constr (p, _, _) ->
        path ~space:Type "t:" p;
        acc.types <- Path.last p :: acc.types
    | Ttyp_class (p, _, _) -> path ~space:Class_type "k:" p
    | _ -> ());
    super.typ it t
  in
  let module_binding it (mb : module_binding) =
    (match (mb.mb_id, mb.mb_expr.mod_desc) with
    | Some id, Tmod_ident (p, _) -> Ident.Tbl.replace aliases id p
    | _ -> ());
    super.module_binding it mb
  in
  let module_declaration it (md : module_declaration) =
    (match (md.md_id, md.md_type.mty_desc) with
    | Some id, Tmty_alias (p, _) -> Ident.Tbl.replace aliases id p
    | _ -> ());
    super.module_declaration it md
  in
  let module_expr it (m : module_expr) =
    (match m.mod_desc with
    | Tmod_ident (p, _) ->
        path "m:" p;
        Option.iter
          (fun n -> acc.module_uses <- n :: acc.module_uses)
          (global_head p)
    | _ -> ());
    super.module_expr it m
  in
  let module_type it (m : module_type) =
    (match m.mty_desc with
    | Tmty_ident (p, _) -> path ~space:Module_type "s:" p
    | Tmty_alias (p, _) -> path "m:" p
    | _ -> ());
    super.module_type it m
  in
  let with_constraint it (c : with_constraint) =
    (match c with
    | Twith_module (p, _) | Twith_modsubst (p, _) -> path "m:" p
    | _ -> ());
    super.with_constraint it c
  in
  let class_expr it (c : class_expr) =
    (match c.cl_desc with
    | Tcl_ident (p, _, _) -> path ~space:Class "k:" p
    | _ -> ());
    super.class_expr it c
  in
  let extension_constructor it (e : extension_constructor) =
    (match e.ext_kind with
    | Text_rebind (p, _) ->
        path "x:" p;
        acc.used <- ("exn", Path.last p) :: acc.used
    | _ -> ());
    super.extension_constructor it e
  in
  let open_declaration it (o : open_declaration) =
    match o.open_expr.mod_desc with
    | Tmod_ident (p, _) -> path "o:" p
    | _ -> super.open_declaration it o
  in
  {
    super with
    expr;
    pat;
    typ;
    module_binding;
    module_declaration;
    module_expr;
    module_type;
    with_constraint;
    class_expr;
    extension_constructor;
    open_declaration;
  }

(* Item by item, each without an environment like any other fact, at every
   depth: printing a signature extends the environment after its first item,
   and the compiler then rewrites [Mylib__B] as [Mylib.B] when the load path
   of this process holds a [Mylib] (the alias module of a dune library,
   compiled before), and [Stdlib__Set] as [Stdlib.Set], printed [Set] unless
   a module [Set] came before: both differ between the reference and a
   check. So a submodule, a module type and a functor are printed here, down
   to their items. A class is printed with its ghost items. *)
let rec print_signature sg =
  List.of_seq (Signature_group.seq sg)
  |> List.concat_map (fun (g : Signature_group.rec_group) ->
      let items = Signature_group.rec_items g.group in
      if
        g.pre_ghosts = []
        && List.for_all
             (fun (i : Signature_group.sig_item) -> i.post_ghosts = [])
             items
      then
        match items with
        | { src = Sig_module (_, _, _, (Trec_first | Trec_next), _); _ } :: _ ->
            [
              String.concat " "
                (List.map
                   (fun (i : Signature_group.sig_item) -> print_item i.src)
                   items);
            ]
        | _ ->
            List.map
              (fun (i : Signature_group.sig_item) -> print_item i.src)
              items
      else
        [
          print Printtyp.signature
            (g.pre_ghosts @ List.concat_map Signature_group.flatten items);
        ])
  |> String.concat " "

and print_item (item : Types.signature_item) =
  match item with
  | Sig_module (id, _, md, rs, _) when has_signature md.md_type ->
      let keyword =
        match rs with
        | Trec_not -> "module"
        | Trec_first -> "module rec"
        | Trec_next -> "and"
      in
      Printf.sprintf "%s %s : %s" keyword (Ident.name id)
        (print_modtype md.md_type)
  | Sig_modtype (id, { mtd_type = Some mty; _ }, _) when has_signature mty ->
      Printf.sprintf "module type %s = %s" (Ident.name id) (print_modtype mty)
  | item -> print Printtyp.signature [ item ]

and has_signature : Types.module_type -> bool = function
  | Mty_signature _ -> true
  | Mty_functor (Named (_, arg), result) ->
      has_signature arg || has_signature result
  | Mty_functor (Unit, result) -> has_signature result
  | Mty_ident _ | Mty_alias _ -> false

and print_modtype : Types.module_type -> string = function
  | Mty_signature sg -> "sig " ^ print_signature sg ^ " end"
  | Mty_functor (Unit, result) -> "functor () -> " ^ print_modtype result
  | Mty_functor (Named (id, arg), result) ->
      Printf.sprintf "functor (%s : %s) -> %s"
        (match id with Some id -> Ident.name id | None -> "_")
        (print_modtype arg) (print_modtype result)
  | (Mty_ident _ | Mty_alias _) as mty -> print Printtyp.modtype mty

let read file =
  (* [Path.name] and [Printtyp] escape a keyword name ([\#lsl]) only once the
     lexer's keyword table is filled, which only parsing and
     [Compmisc.initial_env] do: the facts would depend on whether the process
     did either before. *)
  Lexer.init ();
  let cmt = Cmt_format.read_cmt file in
  let acc =
    {
      facts = [];
      used = [];
      values = [];
      types = [];
      module_uses = [];
      resolved = [];
    }
  in
  let it = iterator acc in
  let tag, sg =
    match cmt.cmt_annots with
    | Implementation str ->
        it.structure it str;
        ("sig:", str.str_type)
    | Interface sg ->
        it.signature it sg;
        ("mli-sig:", sg.sig_type)
    | _ -> failwith (file ^ ": not the .cmt or .cmti of a unit")
  in
  acc.facts <- (tag ^ print_signature sg) :: acc.facts;
  {
    fingerprint = List.sort compare acc.facts;
    used = List.sort_uniq compare acc.used;
    values = List.sort_uniq compare acc.values;
    types = List.sort_uniq compare acc.types;
    module_uses = List.sort_uniq compare acc.module_uses;
    imports =
      List.filter_map
        (fun (name, _) -> if name = cmt.cmt_modname then None else Some name)
        cmt.cmt_imports
      |> List.sort_uniq compare;
    aliases =
      (* An import without a CRC: [-no-alias-deps] did not load it. *)
      List.filter_map
        (fun (name, crc) ->
          if name = cmt.cmt_modname || crc <> None then None else Some name)
        cmt.cmt_imports
      |> List.sort_uniq compare;
    resolved = List.sort_uniq compare acc.resolved;
  }

let union a b =
  let merge x y = List.sort_uniq compare (x @ y) in
  {
    fingerprint =
      List.sort compare (a.fingerprint @ List.map (( ^ ) "mli:") b.fingerprint);
    used = merge a.used b.used;
    values = merge a.values b.values;
    types = merge a.types b.types;
    module_uses = merge a.module_uses b.module_uses;
    imports = merge a.imports b.imports;
    aliases =
      (* Loaded by one of the two is not only aliased. *)
      List.filter
        (fun n ->
          not
            ((List.mem n a.imports && not (List.mem n a.aliases))
            || (List.mem n b.imports && not (List.mem n b.aliases))))
        (merge a.aliases b.aliases);
    resolved = merge a.resolved b.resolved;
  }
