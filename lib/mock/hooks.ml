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
let hidden_name env names tys =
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

(* Why the value [name] gets no hook, if it gets none. [reserved] are the
   fields of [call] besides the arguments; [hidden ~poly args result] gives
   the names the hook defines and the types that its source prints, which
   must not name them. *)
let no_hook ?(reserved = [ "seq" ])
    ?(hidden =
      fun ~poly args result ->
        ((if poly then [ "call"; "behaviour" ] else [ "call" ]), result :: args))
    env name ty =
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
                List.mem f reserved
                || List.length (List.filter (String.equal f) fields) > 1)
              fields
          with
          | Some f ->
              Some (Printf.sprintf "its argument %s clashes with a field" f)
          | None -> (
              let names, printed =
                hidden
                  ~poly:(Ctype.free_variables ty <> [])
                  (List.filter_map snd args) result
              in
              match hidden_name env names printed with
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

(* An item with no hook, in the companion, as [Stubs] implements it. [at]
   says when a value with no dummy raises. *)
let stub ?at ctx env ~path ~reason name ty =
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
      warn ctx "%s, and no value; it raises Assert_failure when %s"
        (heading ty_text reason)
        (match at with
        | Some at -> at
        | None -> ctx.companion ^ " is initialised"));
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

(* [fresh taken base]: [base], with [_] appended while it is in [taken]; the
   name is then taken. *)
let fresh taken base =
  let rec free n = if List.mem n !taken then free (n ^ "_") else n in
  let n = free base in
  taken := n :: !taken;
  n

(* Items handled alike in the unit and in a functor's result. *)

let check_name ~prefix = function
  | Sig_module (id, _, _, _, _) when Ident.name id = Runtime.name ->
      raise
        (Stubs.Unsupported
           (Printf.sprintf "%s%s: the name is mockerface's own" prefix
              Runtime.name))
  | Sig_class (id, _, _, _) ->
      raise
        (Stubs.Unsupported
           (Printf.sprintf "%s%s: classes are not supported" prefix
              (Ident.name id)))
  | _ -> ()

(* [let mock_t n : t = Mock_t n] for an abstract type [t], annotated: a later
   constructor [Mock_t] of another type would otherwise be taken. *)
let mock_function id decl =
  match (decl.type_kind, decl.type_manifest) with
  | Type_abstract _, None when is_lident (Ident.name id) ->
      (* Not for the [r#row] of a private row type [r]. *)
      let n = Ident.name id in
      let params =
        match decl.type_params with
        | [] -> ""
        | [ _ ] -> "_ "
        | ps -> "(" ^ String.concat ", " (List.map (fun _ -> "_") ps) ^ ") "
      in
      Some (Printf.sprintf "let mock_%s n : %s%s = Mock_%s n\n" n params n n)
  | _ -> None

let alias_text ~prefix id md =
  match md.md_type with
  | Mty_alias p ->
      Printf.sprintf "module %s = %s\n" (Ident.name id) (Path.name p)
  | _ ->
      raise
        (Stubs.Unsupported
           (Printf.sprintf "%s%s: absent module without an alias type" prefix
              (Ident.name id)))

(* A recursive group: [item], then the [Trec_next] modules of [rest]; each
   module is named in a warning. *)
let rec_group ctx ~prefix item rest =
  let rec group acc = function
    | (Sig_module (_, _, _, Trec_next, _) as next) :: rest ->
        group (next :: acc) rest
    | rest -> (List.rev acc, rest)
  in
  let items, rest = group [ item ] rest in
  List.iter
    (function
      | Sig_module (id, _, _, _, _) ->
          warn ctx
            "no hook for %s%s (a recursive module); it is stubbed as with \
             --stubs"
            prefix (Ident.name id)
      | _ -> ())
    items;
  (items, rest)

(* Functors.

   The hooks of a functor [Make] live outside its body, in a module [Make_],
   so that every application shares them; a behaviour is a first-class
   functor over [Make]'s parameters, applied at each call inside the body.
   The result's types live in an applicative functor [Make_types], so that
   [Make_types(X).t] is one type in the body, in a behaviour and in a test.
   The body starts with a module [K] holding its wrappers, bound before any
   item of the result can hide a parameter (a parameter cannot be aliased:
   [Make_types(XA).t] would differ from [Make_types(X).t]); the body then
   re-exports [K]'s types (a structure cannot define a module twice, so it
   cannot include [Make_types (X)]) and values. *)

(* The items of [sg] at any depth, through submodules but not functors. *)
let rec deep_items env sg =
  let _, items =
    List.fold_left
      (fun (env, acc) item ->
        let inner =
          match item with
          | Sig_module (_, _, md, _, _) -> (
              match Mtype.scrape env md.md_type with
              | Mty_signature sg -> deep_items env sg
              | _ -> [])
          | _ -> []
        in
        (Env.add_signature [ item ] env, inner @ (item :: acc)))
      (env, []) sg
  in
  items

(* The parameters of a functor type, each [`Named] one with the environment
   before it, and its result in the environment after them. *)
let rec peel env acc mty =
  match Mtype.scrape env mty with
  | Mty_functor (Unit, result) -> peel env (`Unit :: acc) result
  | Mty_functor (Named (id, arg), result) ->
      let env' =
        match id with
        | Some id -> Env.add_module id Mp_present arg env
        | None -> env
      in
      peel env' (`Named (id, arg, env) :: acc) result
  | Mty_signature sg -> Some (List.rev acc, env, sg)
  | Mty_ident _ | Mty_alias _ -> None

let functor_result env mty =
  Option.map (fun (_, env, sg) -> (env, sg)) (peel env [] mty)

(* Whether [sg] holds a value other than an external, at any depth, inside a
   functor too: a functor holding one gets hooks, or a warning. *)
let rec holds_values env sg =
  let _, found =
    List.fold_left
      (fun (env, found) item ->
        let found =
          found
          ||
          match item with
          | Sig_value (_, { val_kind = Val_prim _; _ }, _) -> false
          | Sig_value _ -> true
          | Sig_module (_, Mp_present, md, Trec_not, _) -> (
              match functor_result env md.md_type with
              | Some (env, sg) -> holds_values env sg
              | None -> false)
          | _ -> false
        in
        (Env.add_signature [ item ] env, found))
      (env, false) sg
  in
  found

(* Whether [ty] means the same outside the functor: no type variable, and
   no path from a parameter or from an item of the result ([locals]). *)
let closed locals ty =
  let local p =
    List.exists (fun id -> List.exists (Ident.same id) locals) (Path.heads p)
  in
  Ctype.free_variables ty = []
  &&
  let ok = ref true and seen = Hashtbl.create 16 in
  let rec walk ty =
    if !ok && not (Hashtbl.mem seen (get_id ty)) then begin
      Hashtbl.add seen (get_id ty) ();
      (match get_desc ty with
      | Tconstr (p, _, _) | Tpackage { pack_path = p; _ } ->
          if local p then ok := false
      | Tobject (_, { contents = Some (p, _) }) -> if local p then ok := false
      | _ -> ());
      Btype.iter_type_expr walk ty
    end
  in
  walk ty;
  !ok

(* The capitalised identifiers of [text]. *)
let capitalised text =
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
          scan !j (String.sub text i (!j - i) :: acc)
      | _ -> scan (i + 1) acc
  in
  scan 0 []

type param = Unit | Named of { name : string; mty : string }

type fctx = {
  ctx : ctx;
  display : string;  (** [Bar.Make(X)], for warnings and hook names. *)
  unit_path : string;  (** [Bar.Make], applied. *)
  hooks_path : string;  (** [Mockerface_hooks__Bar.Make_], for warnings. *)
  hooks : string;  (** [Make_], the hooks' module. *)
  types : string;  (** [Make_types], the types' functor. *)
  inst : string;  (** [K], the body's first module. *)
  tname : string;  (** [T], [K]'s application of the types' functor. *)
  header : string;  (** [functor (X : S) -> ], named parameters only. *)
  args : string;  (** [(X)], named parameters only. *)
  locals : Ident.t list;
  k : Buffer.t;  (** [K]'s wrappers. *)
  mutable n : int;
}

let opens f inner =
  String.concat " "
    (("open " ^ f.types ^ f.args) :: List.map (( ^ ) "open ") inner)

let behaviour_type f inner name ty_text =
  Printf.sprintf "  module type BEHAVIOUR = %ssig %s val %s : %s end\n" f.header
    (opens f inner) name ty_text

let apply_behaviour f hook =
  Printf.sprintf "let module B = (val %s.behaviour %s.hook : %s.BEHAVIOUR)%s in"
    rt hook hook f.args

let wrapper_name f =
  f.n <- f.n + 1;
  Printf.sprintf "h%d" f.n

(* Why the function or value [name] of a functor's result gets no hook, if
   it gets none; [full] is the environment of the whole result, where its
   behaviour's type is printed: a name the result also defines prints
   shadowed. The hook defines [call] only, whose arguments of a type that
   depends on the functor are existential. *)
let functor_no_hook f full name ty =
  if is_lident name && shadowed full [ ty ] then Some shadowed_reason
  else
    no_hook ~reserved:[ "seq"; "instance" ]
      ~hidden:(fun ~poly:_ args _ ->
        ([ "call" ], List.filter (closed f.locals) args))
      full name ty

(* The hook of a function of a functor's result, and its wrapper in [K]. *)
let functor_function f full ~inner ~path ~hook ~name ty =
  let args, result = arrows full ty in
  let args =
    List.map (fun (l, t) -> (l, Option.get (monomorphic_arg t))) args
  in
  let labels = List.map fst args in
  let fields = List.mapi field labels in
  let params = String.concat " " (List.mapi param labels) in
  let ignored_params = String.concat " " (List.map ignored labels) in
  let hpath = String.concat "." ((f.hooks :: inner) @ [ hook ]) in
  let existential = ref false in
  let field_types =
    String.concat ""
      (List.mapi
         (fun i (x, (_, t)) ->
           if closed f.locals t then
             Printf.sprintf "; %s : %s" x (Printer.type_expr full t)
           else begin
             existential := true;
             Printf.sprintf "; %s : 'a%d" x (i + 1)
           end)
         (List.combine fields args))
  in
  let record =
    Printf.sprintf "seq : %s.seq; instance : %s.instance%s" rt rt field_types
  in
  let call =
    if !existential then Printf.sprintf "Call : { %s } -> call" record
    else Printf.sprintf "{ %s }" record
  in
  let constant body =
    Printf.sprintf "(module %sstruct let %s %s = %s end : BEHAVIOUR)" f.header
      name ignored_params body
  in
  let hook_text =
    Printf.sprintf
      "module %s = struct\n\
       %s  type call = %s\n\
      \  let hook : (call, (module BEHAVIOUR)) %s.hook = %s.create %S\n\
      \  let set b = %s.set hook b\n\
      \  let raises e = set %s\n\
       %s  let calls () = %s.calls hook\n\
      \  let reset () = %s.reset hook\n\
       end\n"
      hook
      (behaviour_type f inner name (Printer.type_expr full ty))
      call rt rt path rt
      (constant (rt ^ ".raise e"))
      (if closed f.locals result then
         Printf.sprintf "  let returns v = set %s\n" (constant "v")
       else "")
      rt rt
  in
  let w = wrapper_name f in
  let record_value = String.concat "; " ("seq" :: "instance" :: fields) in
  Printf.bprintf f.k
    "let %s %s =\n\
    \  let seq = %s.next () in\n\
    \  %s.record %s.hook (%s);\n\
    \  %s\n\
    \  B.%s %s\n"
    w params rt rt hpath
    (if !existential then Printf.sprintf "%s.Call { %s }" hpath record_value
     else Printf.sprintf "{ %s.%s }" hpath record_value)
    (apply_behaviour f hpath) name params;
  (hook_text, Printf.sprintf "let %s = %s.%s\n" name f.inst w)

(* The hook of a value of a functor's result, read at each application, and
   its wrapper in [K]. *)
let functor_value f env full ~inner ~path ~hook ~name ty =
  let ty_text = Printer.type_expr full ty in
  let hpath = String.concat "." ((f.hooks :: inner) @ [ hook ]) in
  let default =
    match Dummy.value env ty with
    | Some { expr; _ } ->
        Some
          (Printf.sprintf
             "(module %sstruct %s let %s : %s = %s end : BEHAVIOUR)" f.header
             (opens f inner) name ty_text (expression expr))
    | None ->
        warn f.ctx
          "no value for %s : %s; it raises %s.Unconfigured when %s is applied, \
           unless %s.%s is set first"
          path ty_text rt f.unit_path f.hooks_path
          (String.concat "." (inner @ [ hook ]));
        None
  in
  let hook_text =
    Printf.sprintf
      "module %s = struct\n\
       %s  let hook : (%s.seq, (module BEHAVIOUR)) %s.hook = %s.create %S\n\
      \  let set b = %s.set hook b\n\
       %s%s  let reset () = %s.reset hook%s\n\
       %send\n"
      hook
      (behaviour_type f inner name ty_text)
      rt rt rt path rt
      (if closed f.locals ty then
         Printf.sprintf
           "  let returns v = set (module %sstruct let %s = v end : BEHAVIOUR)\n"
           f.header name
       else "")
      (match default with
      | Some d -> Printf.sprintf "  let default = %s\n" d
      | None -> "")
      rt
      (if default = None then "" else "; set default")
      (if default = None then "" else "  let () = set default\n")
  in
  let w = wrapper_name f in
  Printf.bprintf f.k "let %s =\n  %s\n  B.%s\n" w (apply_behaviour f hpath) name;
  (hook_text, Printf.sprintf "let %s = %s.%s\n" name f.inst w)

(* [functor_level f ~env ~full inner sg]: the text of [sg], the signature of
   the submodule [inner] of the functor's result, in the types' functor, in
   the hooks' module and in the body. [env] has the items before, [full] the
   whole result and [sg]. *)
let rec functor_level f ~env ~full inner sg =
  let ctx = f.ctx in
  let prefix =
    f.display ^ "." ^ String.concat "" (List.map (fun m -> m ^ ".") inner)
  in
  let sg = Printer.aliases ~path:prefix env sg in
  let k_text name =
    String.concat "." ((f.inst :: f.tname :: inner) @ [ name ])
  in
  let k_path name =
    List.fold_left
      (fun p m -> Path.Pdot (p, m))
      (Path.Pdot (Path.Pident (Ident.create_persistent f.inst), f.tname))
      (inner @ [ name ])
  in
  let tbuf = Buffer.create 1024
  and hbuf = Buffer.create 1024
  and bbuf = Buffer.create 1024 in
  let env = ref env in
  let tb = batch tbuf !env and bb = batch bbuf !env in
  let flush () =
    flush_batch ~path:prefix tb;
    flush_batch ~path:prefix bb
  in
  let add item = env := Env.add_signature [ item ] !env in
  let taken =
    ref ((module_names sg @ ctx.roots) @ [ f.types; f.hooks; f.inst ])
  in
  let rec loop = function
    | [] -> ()
    | item :: rest -> (
        check_name ~prefix item;
        match item with
        | Sig_type (id, decl, rs, vis) ->
            let item' = Stubs.transform ~repr:Int !env item in
            copy tb !env item';
            Option.iter
              (fun m -> tb.after <- m :: tb.after)
              (mock_function id decl);
            (match item' with
            | Sig_type (_, decl', _, _) ->
                let manifest =
                  Btype.newgenty
                    (Tconstr
                       (k_path (Ident.name id), decl'.type_params, ref Mnil))
                in
                let type_private =
                  match decl'.type_manifest with
                  | Some m when Stubs.is_row !env m -> Asttypes.Public
                  | _ -> decl'.type_private
                in
                copy bb !env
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
        | Sig_modtype _ | Sig_class_type _ ->
            copy tb !env item;
            copy bb !env item;
            add item;
            loop rest
        | Sig_value (_, { val_kind = Val_prim _; _ }, _) | Sig_typext _ ->
            copy bb !env item;
            add item;
            loop rest
        | Sig_value (id, vd, _) ->
            flush ();
            let name = Ident.name id in
            let path = prefix ^ display name in
            let ty = vd.val_type in
            (match functor_no_hook f full name ty with
            | Some reason ->
                Buffer.add_string bbuf
                  (stub
                     ~at:(f.unit_path ^ " is applied")
                     ctx !env ~path ~reason name ty)
            | None ->
                let hook = fresh taken (String.capitalize_ascii name) in
                let h, b =
                  match kind full ty with
                  | Function _ ->
                      functor_function f full ~inner ~path ~hook ~name ty
                  | Value ->
                      functor_value f !env full ~inner ~path ~hook ~name ty
                in
                Buffer.add_string hbuf h;
                Buffer.add_string bbuf b);
            add item;
            loop rest
        | Sig_module (id, Mp_absent, md, _, _) ->
            flush ();
            let text = alias_text ~prefix id md in
            Buffer.add_string tbuf text;
            Buffer.add_string bbuf text;
            add item;
            loop rest
        | Sig_module (_, Mp_present, _, (Trec_first | Trec_next), _) ->
            flush ();
            let items, rest = rec_group ctx ~prefix item rest in
            Buffer.add_string tbuf (Stubs.rec_modules !env ~prefix items);
            List.iter
              (function
                | Sig_module (id, _, _, _, _) ->
                    let n = Ident.name id in
                    Printf.bprintf bbuf "module %s = %s\n" n (k_text n)
                | _ -> ())
              items;
            List.iter add items;
            loop rest
        | Sig_module (id, Mp_present, md, Trec_not, vis) ->
            flush ();
            let name = Ident.name id in
            (match Mtype.scrape !env md.md_type with
            | Mty_signature sg ->
                let full = Env.add_signature sg full in
                let t, h, b =
                  functor_level f ~env:!env ~full (inner @ [ name ]) sg
                in
                Printf.bprintf tbuf "module %s = struct\n%send\n" name t;
                if h <> "" then
                  Printf.bprintf hbuf "module %s = struct\n%send\n" name h;
                (* Its own structure, even with no value: its exceptions and
                   externals are not in the types' functor. *)
                Printf.bprintf bbuf "module %s = struct\n%send\n" name b;
                add (Stubs.transform ~repr:Int !env item)
            | _ ->
                let text, mty, raising =
                  Stubs.module_ !env ~path:(prefix ^ name) md.md_type
                in
                warn ctx
                  "no hook for %s%s (a functor inside a functor); it is \
                   stubbed as with --stubs"
                  prefix name;
                List.iter
                  (fun v -> warn ctx "%s" (Stubs.message ~unit:ctx.companion v))
                  raising;
                Printf.bprintf tbuf "module %s = %s\n" name text;
                Printf.bprintf bbuf "module %s = %s\n" name (k_text name);
                add
                  (Sig_module
                     (id, Mp_present, { md with md_type = mty }, Trec_not, vis)));
            loop rest
        | Sig_class _ -> assert false (* check_name *))
  in
  loop sg;
  flush ();
  (Buffer.contents tbuf, Buffer.contents hbuf, Buffer.contents bbuf)

(* [functor_hooks ctx env ~taken ~modtypes ~inner ~prefix name mty]: the
   companion's text of the functor [name] (of type [mty]) with hooks, or why
   it has none. [taken] and [modtypes] are the names of the modules and of the
   module types of the companion's level. *)
let functor_hooks ctx env ~taken ~(modtypes : string list ref) ~inner ~prefix
    name mty =
  match peel env [] mty with
  | None -> Error None
  | Some (_, penv, sg) when not (holds_values penv sg) -> Error None
  | Some (ps, penv, sg) -> (
      let sg = Printer.aliases ~path:(prefix ^ name ^ ".") penv sg in
      let items = deep_items penv sg in
      let deep =
        List.filter_map
          (function
            | Sig_module (id, _, _, _, _) -> Some (Ident.name id) | _ -> None)
          items
      in
      let pnames =
        List.filter_map
          (function
            | `Named (Some id, _, _) -> Some (Ident.name id) | _ -> None)
          ps
      in
      (* A parameter's module type is declared once, before the functor,
         unless it names an earlier parameter: then it is printed where it is
         used, inside the hooks' module too, whose submodules are named after
         the result's. *)
      if not (List.mem "BEHAVIOUR" !modtypes) then
        modtypes := "BEHAVIOUR" :: !modtypes;
      let declared = Buffer.create 256 in
      let seen = ref [] in
      let inline_roots = ref [] in
      let ps =
        List.map
          (function
            | `Unit -> `Unit
            | `Named (id, arg, env) ->
                let text = Printer.modtype env arg in
                let words = capitalised text in
                let mty =
                  if List.exists (fun p -> List.mem p words) !seen then begin
                    inline_roots := words @ !inline_roots;
                    text
                  end
                  else
                    let m =
                      fresh modtypes
                        (Printf.sprintf "%s_param%d" name
                           (List.length !seen + 1))
                    in
                    Printf.bprintf declared "module type %s = %s\n" m text;
                    m
                in
                Option.iter (fun id -> seen := Ident.name id :: !seen) id;
                `Named (id, mty))
          ps
      in
      let own =
        List.filter
          (fun m -> List.mem m deep)
          (applied (Printer.signature penv sg))
      in
      match (own, List.filter (fun m -> List.mem m deep) !inline_roots) with
      | m :: _, _ ->
          Error
            (Some
               (Printf.sprintf
                  "its result applies its own submodule %s to a functor" m))
      | [], m :: _ ->
          Error
            (Some
               (Printf.sprintf
                  "a parameter's type names %s, which its result defines" m))
      | [], [] ->
          let avoid = ref (deep @ pnames @ ctx.roots @ !taken) in
          let params =
            List.map
              (function
                | `Unit -> Unit
                | `Named (Some id, mty) -> Named { name = Ident.name id; mty }
                | `Named (None, mty) -> Named { name = fresh avoid "Arg"; mty })
              ps
          in
          let named =
            List.filter_map
              (function
                | Named { name; mty } -> Some (name, mty) | Unit -> None)
              params
          in
          (* The hooks and the types sit at the unit's level, so their names
             are taken there; they must also avoid what would hide them
             inside the body and the behaviours, which the level's later
             names need not avoid. *)
          let level = ref (deep @ pnames @ !taken) in
          let hooks = fresh level name in
          let types = fresh level (name ^ "_types") in
          taken := hooks :: types :: !taken;
          avoid := hooks :: types :: !avoid;
          let inst = fresh avoid "K" in
          (* Inside K, before the wrappers that apply the parameters. *)
          let tname = fresh avoid "T" in
          let f =
            {
              ctx;
              display =
                prefix ^ name
                ^ String.concat ""
                    (List.map
                       (function
                         | `Unit -> "()"
                         | `Named (Some id, _) -> "(" ^ Ident.name id ^ ")"
                         | `Named (None, _) -> "(_)")
                       ps);
              unit_path = prefix ^ name;
              hooks_path =
                String.concat "." ((ctx.companion :: inner) @ [ hooks ]);
              hooks;
              types;
              inst;
              tname;
              header =
                String.concat ""
                  (List.map
                     (fun (n, m) -> Printf.sprintf "functor (%s : %s) -> " n m)
                     named);
              args =
                String.concat "" (List.map (fun (n, _) -> "(" ^ n ^ ")") named);
              locals =
                List.filter_map
                  (function `Named (Some id, _) -> Some id | _ -> None)
                  ps
                @ List.map Types.signature_item_id items;
              k = Buffer.create 4096;
              n = 0;
            }
          in
          let t, h, b =
            functor_level f ~env:penv ~full:(Env.add_signature sg penv) [] sg
          in
          let full_header =
            String.concat ""
              (List.map
                 (function
                   | Unit -> "functor () ->\n"
                   | Named { name; mty } ->
                       Printf.sprintf "functor (%s : %s) ->\n" name mty)
                 params)
          in
          Ok
            (Printf.sprintf
               "%smodule %s = %sstruct\n\
                %send\n\
                module %s = struct\n\
                let instances = %s.instances ()\n\
                %send\n\
                module %s = %sstruct\n\
                module %s = struct\n\
                module %s = %s%s\n\
                let instance = %s.new_instance %s.instances\n\
                %send\n\
                %send\n"
               (Buffer.contents declared) types f.header t hooks rt h name
               full_header inst tname types f.args rt hooks
               (Buffer.contents f.k) b))

(* [signature ctx env inner ~aliased sg]: the companion's text of [sg], the
   signature of the submodule [inner] of the unit, and the unit's. With
   [~aliased:(Some m)] the unit aliases the companion's module, which then
   evaluates the values too; [m] is the module that must be the companion's
   (applied to a functor), or that has no values. *)
let rec signature ctx env inner ~aliased sg =
  let prefix = String.concat "." ((ctx.unit :: inner) @ [ "" ]) in
  let sg = Printer.aliases ~path:prefix env sg in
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
  let modtypes =
    ref
      (List.filter_map
         (function Sig_modtype (id, _, _) -> Some (Ident.name id) | _ -> None)
         sg)
  in
  let values = value_names sg in
  let hook_name name = fresh taken (String.capitalize_ascii name) in
  let reexport name =
    Printf.bprintf ibuf "let %s = %s\n" (display name)
      (qualified (display name))
  in
  let rec loop = function
    | [] -> ()
    | item :: rest -> (
        check_name ~prefix item;
        match item with
        | Sig_type (id, decl, rs, vis) ->
            let item' = Stubs.transform ~repr:Int !env item in
            copy cb !env item';
            (* Unless the unit has a value of that name: the companion holds
               the unit's values too, unlike a types' functor. *)
            if not (List.mem ("mock_" ^ Ident.name id) values) then
              Option.iter
                (fun m -> cb.after <- m :: cb.after)
                (mock_function id decl);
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
            let text = alias_text ~prefix id md in
            Buffer.add_string cbuf text;
            Buffer.add_string ibuf text;
            add item;
            loop rest
        | Sig_module (_, Mp_present, _, (Trec_first | Trec_next), _) ->
            flush ();
            let items, rest = rec_group ctx ~prefix item rest in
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
            | _ -> (
                Printf.bprintf ibuf "module %s = %s\n" name (qualified name);
                match
                  functor_hooks ctx !env ~taken ~modtypes ~inner ~prefix name
                    md.md_type
                with
                | Ok text ->
                    Buffer.add_string cbuf text;
                    add item
                | Error reason ->
                    Option.iter
                      (warn ctx
                         "no hook for %s%s (%s); it is stubbed as with --stubs"
                         prefix name)
                      reason;
                    let text, mty, raising =
                      Stubs.module_ !env ~path:(prefix ^ name) md.md_type
                    in
                    List.iter
                      (fun v ->
                        warn ctx "%s" (Stubs.message ~unit:ctx.companion v))
                      raising;
                    Printf.bprintf cbuf "module %s = %s\n" name text;
                    add
                      (Sig_module
                         ( id,
                           Mp_present,
                           { md with md_type = mty },
                           Trec_not,
                           vis ))));
            loop rest
        | Sig_class _ -> assert false (* check_name *))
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
