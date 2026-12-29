type t = { name : string; file : string; signature : Parsetree.signature }

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

let parse_interface ~file text =
  let lexbuf = Lexing.from_string text in
  Location.init lexbuf file;
  Parse.interface lexbuf

let read_file file = In_channel.with_open_bin file In_channel.input_all

(* An external whose primitive is a C function would need that function at
   link time; only [%] builtins are kept as externals, the others become
   [val] and get a failing stub. The attributes that only mean something on
   an external ([@@noalloc], [@unboxed], ...) go with it. *)
let external_only =
  [
    "unboxed";
    "untagged";
    "noalloc";
    "builtin";
    "no_effects";
    "no_coeffects";
    "only_generative_effects";
    "poll";
  ]

let is_external_only (a : Parsetree.attribute) =
  let name = a.attr_name.txt in
  let name =
    if String.starts_with ~prefix:"ocaml." name then
      String.sub name 6 (String.length name - 6)
    else name
  in
  List.mem name external_only

let demote_externals signature =
  let open Ast_mapper in
  let strip attrs = List.filter (fun a -> not (is_external_only a)) attrs in
  let type_mapper =
    {
      default_mapper with
      typ =
        (fun m (t : Parsetree.core_type) ->
          default_mapper.typ m
            { t with ptyp_attributes = strip t.ptyp_attributes });
    }
  in
  let value_description mapper (vd : Parsetree.value_description) =
    let vd = default_mapper.value_description mapper vd in
    match vd.pval_prim with
    | prim :: _ when not (String.starts_with ~prefix:"%" prim) ->
        {
          vd with
          pval_prim = [];
          pval_attributes = strip vd.pval_attributes;
          pval_type = type_mapper.typ type_mapper vd.pval_type;
        }
    | _ -> vd
  in
  let mapper = { default_mapper with value_description } in
  mapper.signature mapper signature

(* Pprintast prints an alias that is the result of an arrow without
   parentheses: [val f : 'a -> (< m : 'b > as 'b)] comes out as [val f : 'a
   -> < m: 'b > as 'b], which reads back as [('a -> < m : 'b >) as 'b]. It
   prints a tuple's components in parentheses, so such an alias goes into a
   tuple of one component, which prints as [((< m: 'b > as 'b))]. The
   Parsetree has no node for parentheses, and the compiler rejects a tuple
   of one component (Ast_invariants): the result is only ever printed. *)
let parenthesize_aliases =
  let open Ast_mapper in
  let wrap (t : Parsetree.core_type) =
    match t.ptyp_desc with
    | Ptyp_alias _ when t.ptyp_attributes = [] ->
        { t with ptyp_desc = Ptyp_tuple [ (None, t) ] }
    | _ -> t
  in
  let typ mapper t =
    let t = default_mapper.typ mapper t in
    match t.ptyp_desc with
    | Ptyp_arrow (l, arg, res) ->
        { t with ptyp_desc = Ptyp_arrow (l, arg, wrap res) }
    | Ptyp_functor (l, name, pack, res) ->
        { t with ptyp_desc = Ptyp_functor (l, name, pack, wrap res) }
    | _ -> t
  in
  { default_mapper with typ }

let print_signature ppf signature =
  Pprintast.signature ppf
    (parenthesize_aliases.signature parenthesize_aliases signature)

let module_name file =
  String.capitalize_ascii Filename.(remove_extension (basename file))

let file_name name = String.uncapitalize_ascii name

let item_line (item : Parsetree.signature_item) =
  item.psig_loc.loc_start.pos_lnum

let of_mlo file =
  let items = parse_interface ~file (read_file file) in
  List.filter_map
    (fun (item : Parsetree.signature_item) ->
      match item.psig_desc with
      | Psig_module
          {
            pmd_name = { txt = Some name; _ };
            pmd_type = { pmty_desc = Pmty_signature signature; _ };
            _;
          } ->
          Some { name; file; signature }
      | Psig_attribute _ -> None
      | _ ->
          error
            "%s:%d: only `module X : sig ... end` items are allowed at the top \
             level of a .mlo"
            file (item_line item))
    items

let parse_mli file = parse_interface ~file (read_file file)

let of_mli file =
  let name = module_name file in
  if not (Unit_info.is_unit_name name) then
    error "%s: %S is not a valid module name" file name;
  [ { name; file; signature = parse_interface ~file (read_file file) } ]

(* A ppx or -pp hands the compiler an AST whose names need not be
   identifiers: ppx_deriving_yojson binds a variable named [_]
   ([Ppat_var "_"], not [Ppat_any]), so the inferred signature holds a value
   [_]. No source can name such a value, so no unit uses it, and the real
   interface still satisfies a mock without it. A name is nameable when the
   value, printed alone, parses back. *)
let nameable id (vd : Types.value_description) =
  let vd = { vd with val_type = Predef.type_unit; val_kind = Val_reg } in
  let text =
    Format.asprintf "%a" Printtyp.signature [ Sig_value (id, vd, Exported) ]
  in
  match parse_interface ~file:"" text with
  | _ -> true
  | exception (Syntaxerr.Error _ | Lexer.Error _) -> false

let rec drop_unnameable (sg : Types.signature) =
  let rec modtype (mty : Types.module_type) : Types.module_type =
    match mty with
    | Mty_signature sg -> Mty_signature (drop_unnameable sg)
    | Mty_functor (param, result) -> Mty_functor (param, modtype result)
    | Mty_ident _ | Mty_alias _ -> mty
  in
  List.filter_map
    (fun (item : Types.signature_item) ->
      match item with
      | Sig_value (id, vd, _) -> if nameable id vd then Some item else None
      | Sig_module (id, pres, md, rs, vis) ->
          Some
            (Sig_module
               (id, pres, { md with md_type = modtype md.md_type }, rs, vis))
      | _ -> Some item)
    sg

(* Printtyp writes [Foo__bar] as [Foo.Bar] whenever [Foo.Bar] is an alias of
   [Foo__bar] in the printing environment
   (Out_type.rewrite_double_underscore_paths), and [Compmisc.initial_env]
   finds every [Foo] on the load path. [Foo] may be the unit itself (a path
   to the unit being defined), or a unit its interface does not import: the
   mock would then depend on a unit the real interface does not, a cycle when
   [Foo] depends on the unit (a main module written by hand that applies a
   functor of its library). Such a [Foo] is hidden by a local module with an
   empty signature, so that the rewrite keeps [Foo__bar]. *)
let hide_unimported env (cmi : Cmi_format.cmi_infos) =
  let imported = List.map fst cmi.cmi_crcs in
  (* What comes before the first [__] of [name], if that is not empty. *)
  let prefix name =
    let rec go i =
      match String.index_from_opt name i '_' with
      | Some j when j + 1 < String.length name && name.[j + 1] = '_' ->
          if j > 0 then Some (String.sub name 0 j) else None
      | Some j -> go (j + 1)
      | None -> None
    in
    go 0
  in
  let hidden =
    cmi.cmi_name
    :: List.filter
         (fun p -> not (List.mem p imported))
         (List.filter_map prefix imported)
  in
  List.fold_left
    (fun env n ->
      Env.add_module (Ident.create_local n) Mp_present (Mty_signature []) env)
    env
    (List.sort_uniq String.compare hidden)

let of_cmi ~sharing file =
  let cmi = Cmi_format.read_cmi file in
  let env = hide_unimported (Compmisc.initial_env ()) cmi in
  (* [Printtyp] escapes a keyword name ([\#match]) only once the lexer's
     keyword table is filled: whether a name is nameable must not depend on
     what the process parsed before. *)
  Lexer.init ();
  let sign = drop_unnameable cmi.cmi_sign in
  let text = Printer.signature env (Printer.unshadow env sign) in
  let signature =
    try parse_interface ~file:(file ^ " (printed)") text
    with (Syntaxerr.Error _ | Lexer.Error _) as exn ->
      let line =
        match Location.error_of_exn exn with
        | Some (`Ok { main = { loc; _ }; _ }) -> loc.loc_start.pos_lnum
        | _ -> 0
      in
      let text_line =
        match List.nth_opt (String.split_on_char '\n' text) (line - 1) with
        | Some l -> String.trim l
        | None -> "?"
      in
      error
        "%s: this interface printed as source that does not parse (line %d: \
         %s): a name in it may have no source form (made by a ppx or -pp), or \
         this is a bug; please report it"
        file line text_line
  in
  (* [Printer.unshadow] only changes paths: [sign] has the shape of the
     printed text. *)
  let signature =
    if sharing then Sharing.signature sign signature else signature
  in
  [ { name = cmi.cmi_name; file; signature } ]

let load ?(keep_externals = false) ?(sharing = false) file =
  let sources =
    match Filename.extension file with
    | ".mlo" -> of_mlo file
    | ".mli" -> of_mli file
    | ".cmi" -> of_cmi ~sharing file
    | ext ->
        error "%s: unsupported input %S (expected .mlo, .mli or .cmi)" file ext
  in
  if keep_externals then sources
  else
    List.map
      (fun s -> { s with signature = demote_externals s.signature })
      sources
