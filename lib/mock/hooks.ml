open Types
module Printer = Otterface_sig.Printer

type t = { companion : string; impl : string; warnings : string list }

let companion_name name = "Mockerface_hooks__" ^ name
let rt = Runtime.name

type ctx = {
  unit : string;  (** [Bar] *)
  companion : string;  (** [Mockerface_hooks__Bar] *)
  roots : string list;
      (** The module names a path printed in the unit's signature starts with
          (or goes through): a hook named so would hide them. *)
  applied : string list;  (** See {!applied}. *)
  mutable warnings : string list;
}

let warn ctx fmt =
  Printf.ksprintf (fun s -> ctx.warnings <- s :: ctx.warnings) fmt

let is_id_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true
  | _ -> false

(* The capitalised identifiers followed by a dot in [text]: every module a
   printed path goes through. *)
let roots text =
  let n = String.length text in
  let rec scan i acc =
    if i >= n then acc
    else
      match text.[i] with
      | 'A' .. 'Z' when i = 0 || not (is_id_char text.[i - 1]) ->
          let j = ref i in
          while !j < n && is_id_char text.[!j] do
            incr j
          done;
          let acc =
            if !j < n && text.[!j] = '.' then String.sub text i (!j - i) :: acc
            else acc
          in
          scan !j acc
      | _ -> scan (i + 1) acc
  in
  List.sort_uniq String.compare (scan 0 [])

(* A lowercase identifier: not an operator, [let*] included. *)
let is_lident name =
  name <> ""
  && (match name.[0] with 'a' .. 'z' -> true | _ -> false)
  && String.for_all is_id_char name

(* A value name as source text: an operator in parentheses. *)
let display name =
  if String.for_all is_id_char name then name else "( " ^ name ^ " )"

(* Source helpers *)

let expression e = Format.asprintf "%a" Pprintast.expression e

(* Batches of items copied through [Printer], which keeps recursive groups
   and ghost items whole. *)
type batch = {
  buf : Buffer.t;
  mutable items : signature_item list;
  mutable env : Env.t;
  mutable after : string list;  (** Text to add after the batch. *)
}

let batch buf env = { buf; items = []; env; after = [] }

let flush_batch ~path b =
  if b.items <> [] then begin
    Buffer.add_string b.buf (Printer.signature ~path b.env (List.rev b.items));
    b.items <- []
  end;
  List.iter (Buffer.add_string b.buf) (List.rev b.after);
  b.after <- []

let copy b env item =
  if b.items = [] then b.env <- env;
  b.items <- item :: b.items

(* Functions *)

let rec arrows env ty =
  match get_desc (Ctype.expand_head env ty) with
  | Tarrow (label, arg, result, _) ->
      let args, result = arrows env result in
      ((label, arg) :: args, result)
  | _ -> ([], ty)

(* The argument type of an arrow is a [Tpoly]; it is empty unless the
   parameter is polymorphic. *)
let monomorphic_arg ty =
  match get_desc ty with
  | Tpoly (t, []) -> Some t
  | Tpoly _ -> None
  | _ -> Some ty

let field i (label : Asttypes.arg_label) =
  match label with
  | Nolabel -> Printf.sprintf "arg%d" (i + 1)
  | Labelled l | Optional l -> l

let param i (label : Asttypes.arg_label) =
  match label with
  | Nolabel -> field i label
  | Labelled l -> "~" ^ l
  | Optional l -> "?" ^ l

let ignored (label : Asttypes.arg_label) =
  match label with
  | Nolabel -> "_"
  | Labelled l -> Printf.sprintf "~%s:_" l
  | Optional l -> Printf.sprintf "?%s:_" l

(* The name among [names] that a type of [tys] prints unqualified, which
   the hook's own types would hide. *)
let hidden env names tys =
  let seen = Hashtbl.create 16 and found = ref None in
  let rec walk ty =
    if not (Hashtbl.mem seen (get_id ty)) then begin
      Hashtbl.add seen (get_id ty) ();
      (match get_desc ty with
      | Tconstr (p, _, _) ->
          let s = Printer.path env p in
          if List.mem s names then found := Some s
      | _ -> ());
      Btype.iter_type_expr walk ty
    end
  in
  List.iter walk tys;
  !found

type hook_kind =
  | Function of {
      args : (Asttypes.arg_label * type_expr) list;
      result : type_expr;
    }
  | Value

(* Whether a type of [tys] prints as a shadowed identifier ([bool option/2]
   when the unit defines its own [option]): the hook's source cannot name it. *)
let shadowed env tys =
  List.exists (fun t -> String.contains t '/') (Printer.type_exprs env tys)

let shadowed_reason = "its type names a shadowed identifier"

(* Why [vd] gets no hook, if it gets none. *)
let no_hook env name ty =
  if not (is_lident name) then
    Some
      (if String.for_all is_id_char name then "its name starts with _"
       else "an operator")
  else
    match arrows env ty with
    | [], _ ->
        if Ctype.free_variables ty <> [] then Some "its type is polymorphic"
        else if shadowed env [ ty ] then Some shadowed_reason
        else None
    | args, result -> (
        let args =
          List.map (fun (label, t) -> (label, monomorphic_arg t)) args
        in
        if List.exists (fun (_, t) -> t = None) args then
          Some "a parameter is polymorphic"
        else
          let fields = List.mapi (fun i (label, _) -> field i label) args in
          match
            List.find_opt
              (fun f ->
                f = "seq"
                || List.length (List.filter (String.equal f) fields) > 1)
              fields
          with
          | Some f ->
              Some (Printf.sprintf "its argument %s clashes with a field" f)
          | None -> (
              let tys = result :: List.filter_map snd args in
              let names =
                if Ctype.free_variables ty = [] then [ "call" ]
                else [ "call"; "behaviour" ]
              in
              match hidden env names tys with
              | Some n ->
                  Some
                    (Printf.sprintf "its type names %s, which the hook defines"
                       n)
              | None ->
                  if shadowed env (List.filter_map snd args @ [ result ]) then
                    Some shadowed_reason
                  else None))

let kind env ty =
  match arrows env ty with
  | [], _ -> Value
  | args, result -> Function { args; result }

(* The hook of a function and its wrapper, both in the companion. Its
   parameters are monomorphic ({!no_hook}). *)
let hook_function env ~path ~hook ~name ty args result =
  let args =
    List.map (fun (l, t) -> (l, Option.get (monomorphic_arg t))) args
  in
  let labels = List.map fst args in
  let fields = List.mapi field labels in
  let params = String.concat " " (List.mapi param labels) in
  let ignored_params = String.concat " " (List.map ignored labels) in
  let record = String.concat "; " fields in
  let polymorphic = Ctype.free_variables ty <> [] in
  let types = Printer.type_exprs env (List.map snd args @ [ result ]) in
  let field_types =
    String.concat ""
      (List.map2
         (Printf.sprintf "; %s : %s")
         fields
         (List.filteri (fun i _ -> i < List.length args) types))
  in
  let result_text = List.nth types (List.length args) in
  let common =
    Printf.sprintf
      "  let set b = %s.set hook b\n\
      \  let raises e = set %s\n\
      \  let calls () = %s.calls hook\n\
      \  let reset () = %s.reset hook\n"
      rt
      (if polymorphic then
         Printf.sprintf "{ run = (fun %s -> %s.raise e) }" ignored_params rt
       else Printf.sprintf "(fun _ -> %s.raise e)" rt)
      rt rt
  in
  if not polymorphic then
    Printf.sprintf
      "module %s = struct\n\
      \  type call = { seq : %s.seq%s }\n\
      \  let hook : (call, call -> (%s)) %s.hook = %s.create %S\n\
       %s  let returns v = set (fun _ -> v)\n\
      \  let run c = %s.record hook c; %s.behaviour hook c\n\
       end\n\
       let %s %s =\n\
      \  let seq = %s.next () in\n\
      \  %s.run { %s.seq; %s }\n"
      hook rt field_types result_text rt rt path common rt rt name params rt
      hook hook record
  else
    let behaviour =
      Printer.type_expr env
        (Btype.newgenty (Tpoly (ty, Ctype.free_variables ty)))
    in
    let returns =
      if Ctype.free_variables result = [] then
        Printf.sprintf "  let returns v = set { run = (fun %s -> v) }\n"
          ignored_params
      else ""
    in
    Printf.sprintf
      "module %s = struct\n\
      \  type call = Call : { seq : %s.seq%s } -> call\n\
      \  type behaviour = { run : %s }\n\
      \  let hook : (call, behaviour) %s.hook = %s.create %S\n\
       %s%s  let record c = %s.record hook c\n\
      \  let behaviour () = %s.behaviour hook\n\
       end\n\
       let %s %s =\n\
      \  let seq = %s.next () in\n\
      \  %s.record (%s.Call { seq; %s });\n\
      \  (%s.behaviour ()).%s.run %s\n"
      hook rt field_types behaviour rt rt path common returns rt rt name params
      rt hook hook record hook hook params

(* An item with no hook, in the companion, as [Stubs] implements it. *)
let stub ctx env ~path ~reason name ty =
  let heading = Printf.sprintf "no hook for %s : %s (%s)" path in
  let ty_text = Printer.type_expr env ty in
  let dummy = Dummy.value env ty in
  (match dummy with
  | Some _ ->
      warn ctx "%s; %s" (heading ty_text reason)
        (match kind env ty with
        | Function _ -> "it raises Assert_failure when called"
        | Value -> "it is a fixed dummy value")
  | None ->
      warn ctx
        "%s, and no value; it raises Assert_failure when %s is initialised"
        (heading ty_text reason) ctx.companion);
  Stubs.value_binding env name ty dummy

(* The hook of a value, in the companion, and the value, in the unit. *)
let hook_value ctx env ~path ~hpath ~hook ~name ty =
  let ty_text = Printer.type_expr env ty in
  let init =
    match Dummy.value env ty with
    | Some { expr; _ } -> Printf.sprintf "%s.value (%s)" rt (expression expr)
    | None ->
        warn ctx
          "no value for %s : %s; it raises Assert_failure when %s is \
           initialised, unless %s.value is set first"
          path ty_text ctx.unit hpath;
        rt ^ ".no_value ()"
  in
  ( Printf.sprintf "module %s = struct\n  let value : (%s) %s.value = %s\nend\n"
      hook ty_text rt init,
    Printf.sprintf "let %s = %s.get %s.value ~unset:(fun () -> assert false)\n"
      name rt hpath )

(* Signatures *)

let module_names sg =
  List.filter_map
    (function Sig_module (id, _, _, _, _) -> Some (Ident.name id) | _ -> None)
    sg

let value_names sg =
  List.filter_map
    (function Sig_value (id, _, _) -> Some (Ident.name id) | _ -> None)
    sg

(* Whether [sg] holds values other than functions, which the unit evaluates
   itself so that a fixture can set them. *)
let rec has_values env sg =
  let _, found =
    List.fold_left
      (fun (env, found) item ->
        let found =
          found
          ||
          match item with
          | Sig_value (_, { val_kind = Val_prim _; _ }, _) -> false
          | Sig_value (_, vd, _) -> (
              match kind env vd.val_type with
              | Value -> true
              | Function _ -> false)
          | Sig_module (_, Mp_present, md, Trec_not, _) -> (
              match Mtype.scrape env md.md_type with
              | Mty_signature sg -> has_values env sg
              | _ -> false)
          | _ -> false
        in
        (Env.add_signature [ item ] env, found))
      (env, false) sg
  in
  found

(* The module names that a printed path applies a functor to ([F(X).t]):
   the unit's submodules so named must be the companion's, or the type the
   companion and the unit give [F(X).t] would differ. *)
let applied text =
  let n = String.length text in
  let rec scan i acc =
    if i >= n - 1 then acc
    else if
      text.[i] = '(' && i > 0 && (is_id_char text.[i - 1] || text.[i - 1] = ')')
    then (
      let j = ref (i + 1) in
      while !j < n && is_id_char text.[!j] do
        incr j
      done;
      scan !j (String.sub text (i + 1) (!j - i - 1) :: acc))
    else scan (i + 1) acc
  in
  List.sort_uniq String.compare (scan 0 [])

let companion_path ctx inner name =
  List.fold_left
    (fun p m -> Path.Pdot (p, m))
    (Path.Pident (Ident.create_persistent ctx.companion))
    (inner @ [ name ])

(* [signature ctx env inner ~aliased sg]: the companion's text of [sg], the
   signature of the submodule [inner] of the unit, and the unit's. With
   [~aliased:(Some m)] the unit aliases the companion's module, which then
   evaluates the values too; [m] is the module that must be the companion's
   (applied to a functor), or that has no values. *)
let rec signature ctx env inner ~aliased sg =
  let prefix = String.concat "." ((ctx.unit :: inner) @ [ "" ]) in
  let qualified name =
    String.concat "." ((ctx.companion :: inner) @ [ name ])
  in
  let cbuf = Buffer.create 4096 and ibuf = Buffer.create 4096 in
  let env = ref env in
  let cb = batch cbuf !env and ib = batch ibuf !env in
  let flush () =
    flush_batch ~path:prefix cb;
    flush_batch ~path:prefix ib
  in
  let add item = env := Env.add_signature [ item ] !env in
  let taken = ref (module_names sg @ ctx.roots) in
  let values = value_names sg in
  let hook_name name =
    let rec free n = if List.mem n !taken then free (n ^ "_") else n in
    let n = free (String.capitalize_ascii name) in
    taken := n :: !taken;
    n
  in
  let reexport name =
    Printf.bprintf ibuf "let %s = %s\n" (display name)
      (qualified (display name))
  in
  let rec loop = function
    | [] -> ()
    | item :: rest -> (
        match item with
        | Sig_module (id, _, _, _, _) when Ident.name id = Runtime.name ->
            raise
              (Stubs.Unsupported
                 (Printf.sprintf "%s%s: the name is mockerface's own" prefix
                    Runtime.name))
        | Sig_type (id, decl, rs, vis) ->
            let item' = Stubs.transform ~repr:Int !env item in
            copy cb !env item';
            (match (decl.type_kind, decl.type_manifest) with
            | Type_abstract _, None ->
                let n = Ident.name id in
                (* Not for the [r#row] of a private row type [r]. *)
                if is_lident n && not (List.mem ("mock_" ^ n) values) then
                  (* Annotated: a later constructor [Mock_<n>] of another
                     type would otherwise be taken. *)
                  let params =
                    match decl.type_params with
                    | [] -> ""
                    | [ _ ] -> "_ "
                    | ps ->
                        "("
                        ^ String.concat ", " (List.map (fun _ -> "_") ps)
                        ^ ") "
                  in
                  cb.after <-
                    Printf.sprintf "let mock_%s n : %s%s = Mock_%s n\n" n params
                      n n
                    :: cb.after
            | _ -> ());
            (match item' with
            | Sig_type (_, decl', _, _) ->
                let manifest =
                  Btype.newgenty
                    (Tconstr
                       ( companion_path ctx inner (Ident.name id),
                         decl'.type_params,
                         ref Mnil ))
                in
                (* A private row type is the companion's own: Bar's is an
                   abbreviation of it, which a private row type matches. *)
                let type_private =
                  match decl'.type_manifest with
                  | Some m when Stubs.is_row !env m -> Asttypes.Public
                  | _ -> decl'.type_private
                in
                copy ib !env
                  (Sig_type
                     ( id,
                       {
                         decl' with
                         type_manifest = Some manifest;
                         type_private;
                       },
                       rs,
                       vis ))
            | _ -> assert false);
            add item';
            loop rest
        | Sig_modtype _ | Sig_class_type _
        | Sig_value (_, { val_kind = Val_prim _; _ }, _) ->
            copy cb !env item;
            copy ib !env item;
            add item;
            loop rest
        | Sig_typext (id, ext, _, _) ->
            copy cb !env item;
            let name = Ident.name id in
            flush_batch ~path:prefix ib;
            (if Path.same ext.ext_type_path Predef.path_exn then
               Printf.bprintf ibuf "exception %s = %s\n" name (qualified name)
             else
               let params =
                 match ext.ext_type_params with
                 | [] -> ""
                 | [ _ ] -> "'p1 "
                 | ps ->
                     "("
                     ^ String.concat ", "
                         (List.mapi
                            (fun i _ -> Printf.sprintf "'p%d" (i + 1))
                            ps)
                     ^ ") "
               in
               Printf.bprintf ibuf "type %s%s += %s%s = %s\n" params
                 (Printer.path !env ext.ext_type_path)
                 (match ext.ext_private with
                 | Asttypes.Private -> "private "
                 | Public -> "")
                 name (qualified name));
            add item;
            loop rest
        | Sig_value (id, vd, _) ->
            flush ();
            let name = Ident.name id in
            let path = prefix ^ display name in
            let ty = vd.val_type in
            let reason =
              match no_hook !env name ty with
              | Some _ as reason -> reason
              | None -> (
                  match (aliased, kind !env ty) with
                  | None, _ | _, Function _ -> None
                  | Some m, Value ->
                      Some
                        (Printf.sprintf
                           "%s is applied to a functor, so its values are the \
                            companion's"
                           m))
            in
            (match reason with
            | Some reason ->
                Buffer.add_string cbuf (stub ctx !env ~path ~reason name ty);
                reexport name
            | None -> (
                let hook = hook_name name in
                match kind !env ty with
                | Value ->
                    let c, i =
                      hook_value ctx !env ~path ~hpath:(qualified hook) ~hook
                        ~name ty
                    in
                    Buffer.add_string cbuf c;
                    Buffer.add_string ibuf i
                | Function { args; result } ->
                    Buffer.add_string cbuf
                      (hook_function !env ~path ~hook ~name ty args result);
                    reexport name));
            add item;
            loop rest
        | Sig_module (id, Mp_absent, md, _, _) ->
            flush ();
            let target =
              match md.md_type with
              | Mty_alias p -> Path.name p
              | _ ->
                  raise
                    (Stubs.Unsupported
                       (Printf.sprintf
                          "%s%s: absent module without an alias type" prefix
                          (Ident.name id)))
            in
            let text =
              Printf.sprintf "module %s = %s\n" (Ident.name id) target
            in
            Buffer.add_string cbuf text;
            Buffer.add_string ibuf text;
            add item;
            loop rest
        | Sig_module (_, Mp_present, _, (Trec_first | Trec_next), _) ->
            flush ();
            let rec group acc = function
              | (Sig_module (_, _, _, Trec_next, _) as next) :: rest ->
                  group (next :: acc) rest
              | rest -> (List.rev acc, rest)
            in
            let items, rest = group [ item ] rest in
            Buffer.add_string cbuf (Stubs.rec_modules !env ~prefix items);
            List.iter
              (function
                | Sig_module (id, _, _, _, _) ->
                    let n = Ident.name id in
                    Printf.bprintf ibuf "module %s = %s\n" n (qualified n)
                | _ -> ())
              items;
            List.iter add items;
            loop rest
        | Sig_module (id, Mp_present, md, Trec_not, vis) ->
            flush ();
            let name = Ident.name id in
            (match Mtype.scrape !env md.md_type with
            | Mty_signature sg ->
                let aliased =
                  match aliased with
                  | Some _ -> aliased
                  | None ->
                      if List.mem name ctx.applied || not (has_values !env sg)
                      then Some (prefix ^ name)
                      else None
                in
                let c, i = signature ctx !env (inner @ [ name ]) ~aliased sg in
                Printf.bprintf cbuf "module %s = struct\n%send\n" name c;
                if aliased = None then
                  Printf.bprintf ibuf "module %s = struct\n%send\n" name i
                else
                  Printf.bprintf ibuf "module %s = %s\n" name (qualified name);
                add (Stubs.transform ~repr:Int !env item)
            | _ ->
                let text, mty, raising =
                  Stubs.module_ !env ~path:(prefix ^ name) md.md_type
                in
                List.iter
                  (fun v -> warn ctx "%s" (Stubs.message ~unit:ctx.companion v))
                  raising;
                Printf.bprintf cbuf "module %s = %s\n" name text;
                Printf.bprintf ibuf "module %s = %s\n" name (qualified name);
                add
                  (Sig_module
                     (id, Mp_present, { md with md_type = mty }, Trec_not, vis)));
            loop rest
        | Sig_class (id, _, _, _) ->
            raise
              (Stubs.Unsupported
                 (Printf.sprintf "%s%s: classes are not supported" prefix
                    (Ident.name id))))
  in
  loop sg;
  flush ();
  (Buffer.contents cbuf, Buffer.contents ibuf)

let generate env ~name sg =
  let text = Printer.signature env sg in
  let ctx =
    {
      unit = name;
      companion = companion_name name;
      (* A hook named [Mockerface_runtime] would hide the runtime. *)
      roots = Runtime.name :: roots text;
      applied = applied text;
      warnings = [];
    }
  in
  let companion, impl = signature ctx env [] ~aliased:None sg in
  { companion; impl; warnings = List.rev ctx.warnings }
