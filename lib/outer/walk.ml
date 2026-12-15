open Typedtree

type t = {
  fingerprint : string list;
  used : (string * string) list;
  values : string list;
  types : string list;
  module_uses : string list;
  imports : string list;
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

let global_head p =
  let id = Path.head p in
  if Ident.global id then Some (Ident.name id) else None

let read file =
  let cmt = Cmt_format.read_cmt file in
  let str =
    match cmt.cmt_annots with
    | Implementation str -> str
    | _ -> failwith (file ^ ": not the .cmt of an implementation")
  in
  let facts = ref [] and used = ref [] and values = ref [] in
  let types = ref [] in
  let module_uses = ref [] in
  let add s = facts := s :: !facts in
  let path tag p = add (tag ^ Path.name p) in
  let cstr (c : Data_types.constructor_description) =
    let ty = Data_types.cstr_res_type_path c in
    add ("c:" ^ c.cstr_name ^ "/" ^ Path.name ty);
    types := Path.last ty :: !types;
    used := (Path.last ty, c.cstr_name) :: !used
  in
  let label ~use (l : Data_types.label_description) =
    let ty = Data_types.lbl_res_type_path l in
    add ("l:" ^ l.lbl_name ^ "/" ^ Path.name ty);
    types := Path.last ty :: !types;
    if use then used := (Path.last ty, l.lbl_name) :: !used
  in
  let super = Tast_iterator.default_iterator in
  let expr it (e : expression) =
    (match e.exp_desc with
    | Texp_ident (p, _, _) ->
        add ("v:" ^ Path.name p ^ " : " ^ print Printtyp.type_expr e.exp_type);
        values := Path.last p :: !values
    | Texp_construct (_, c, _) -> cstr c
    | Texp_field (_, _, l) | Texp_setfield (_, _, l, _) -> label ~use:true l
    | Texp_record { fields; _ } ->
        Array.iter
          (fun (l, def) ->
            label l
              ~use:(match def with Overridden _ -> true | Kept _ -> false))
          fields
    | Texp_new (p, _, _) -> path "k:" p
    | _ -> ());
    super.expr it e
  in
  let pat : type k. Tast_iterator.iterator -> k general_pattern -> unit =
   fun it p ->
    (match p.pat_desc with
    | Tpat_construct (_, c, _, _) -> cstr c
    | Tpat_record (fields, _) ->
        List.iter (fun (_, l, _) -> label ~use:true l) fields
    | _ -> ());
    super.pat it p
  in
  let typ it (t : core_type) =
    (match t.ctyp_desc with
    | Ttyp_constr (p, _, _) ->
        path "t:" p;
        types := Path.last p :: !types
    | _ -> ());
    super.typ it t
  in
  let module_expr it (m : module_expr) =
    (match m.mod_desc with
    | Tmod_ident (p, _) ->
        path "m:" p;
        Option.iter (fun n -> module_uses := n :: !module_uses) (global_head p)
    | _ -> ());
    super.module_expr it m
  in
  let module_type it (m : module_type) =
    (match m.mty_desc with
    | Tmty_ident (p, _) -> path "s:" p
    | Tmty_alias (p, _) -> path "m:" p
    | _ -> ());
    super.module_type it m
  in
  let open_declaration it (o : open_declaration) =
    match o.open_expr.mod_desc with
    | Tmod_ident (p, _) -> path "o:" p
    | _ -> super.open_declaration it o
  in
  let it =
    { super with expr; pat; typ; module_expr; module_type; open_declaration }
  in
  it.structure it str;
  add ("sig:" ^ print Printtyp.signature str.str_type);
  {
    fingerprint = List.sort compare !facts;
    used = List.sort_uniq compare !used;
    values = List.sort_uniq compare !values;
    types = List.sort_uniq compare !types;
    module_uses = List.sort_uniq compare !module_uses;
    imports =
      List.filter_map
        (fun (name, _) -> if name = cmt.cmt_modname then None else Some name)
        cmt.cmt_imports
      |> List.sort_uniq compare;
  }
