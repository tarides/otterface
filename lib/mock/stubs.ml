open Types
module Printer = Otterface_sig.Printer

exception Unsupported of string

type raising = { path : string; ty : string; functor_ : string option }
type t = { text : string; raising : raising list }

let unsupported fmt = Printf.ksprintf (fun s -> raise (Unsupported s)) fmt

let message ~unit v =
  Printf.sprintf "no value for %s : %s; it raises Assert_failure when %s" v.path
    v.ty
    (match v.functor_ with
    | Some f -> f ^ " is applied"
    | None -> unit ^ " is initialised")

(* Representations for abstract types, so that values of them exist. *)

type repr = Constant | Int

let mock_constructor repr id =
  {
    cd_id = Ident.create_local ("Mock_" ^ Ident.name id);
    cd_args =
      Cstr_tuple (match repr with Constant -> [] | Int -> [ Predef.type_int ]);
    cd_res = None;
    cd_loc = Location.none;
    cd_attributes = [];
    cd_uid = Shape.Uid.internal_not_actually_unique;
  }

let is_row env ty =
  match get_desc (Ctype.expand_head env ty) with
  | Tvariant _ | Tobject _ -> true
  | _ -> false

let with_repr ~repr env id decl =
  match (decl.type_kind, decl.type_manifest) with
  | Type_abstract _, None ->
      {
        decl with
        type_kind =
          Type_variant
            ( [ mock_constructor repr id ],
              match repr with
              | Constant -> Variant_regular
              | Int -> Variant_unboxed );
        type_private = Asttypes.Public;
      }
  | Type_abstract _, Some m when is_row env m -> decl
  (* A re-export of another type's private definition must stay private:
     only a type defined here can reveal its constructors. *)
  | (Type_variant _ | Type_record _ | Type_open), Some _ -> decl
  | (Type_abstract _ | Type_variant _ | Type_record _ | Type_open), _ ->
      { decl with type_private = Asttypes.Public }
  | Type_external _, _ -> decl

(* The signature a generated structure actually has: the outer environment
   must see the representations given inside submodules. *)
let rec transform ?(repr = Constant) env item =
  match item with
  | Sig_type (id, decl, rs, vis) ->
      Sig_type (id, with_repr ~repr env id decl, rs, vis)
  | Sig_module (id, Mp_present, md, Trec_not, vis) -> (
      match Mtype.scrape env md.md_type with
      | Mty_signature sg ->
          let md =
            {
              md with
              md_type = Mty_signature (transform_signature ~repr env sg);
            }
          in
          Sig_module (id, Mp_present, md, Trec_not, vis)
      | _ -> item)
  | _ -> item

and transform_signature ~repr env sg =
  let _, items =
    List.fold_left
      (fun (env, acc) item ->
        let item = transform ~repr env item in
        (Env.add_signature [ item ] env, item :: acc))
      (env, []) sg
  in
  List.rev items

(* Recursive modules are the one place where [module rec M : S = M] is used:
   the runtime fills their functions in when they hold nothing else
   (translmod.ml, init_shape). *)

let rec only_functions env mty =
  match Mtype.scrape env mty with
  | Mty_signature sg ->
      let rec go env = function
        | [] -> true
        | item :: rest ->
            (match item with
              | Sig_value (_, { val_kind = Val_prim _; _ }, _) -> true
              | Sig_value (_, vd, _) -> (
                  match get_desc (Ctype.expand_head env vd.val_type) with
                  | Tarrow _ -> true
                  | Tconstr (p, _, _) -> Path.same p Predef.path_lazy_t
                  | _ -> false)
              | Sig_type _ | Sig_modtype _ | Sig_class_type _ -> true
              | Sig_typext _ | Sig_class _ -> false
              | Sig_module (_, Mp_absent, _, _, _) -> true
              | Sig_module (_, Mp_present, md, _, _) ->
                  only_functions env md.md_type)
            && go (Env.add_signature [ item ] env) rest
      in
      go env sg
  | Mty_functor _ | Mty_ident _ | Mty_alias _ -> false

(* Generation *)

type ctx = { mutable raising : raising list }

let let_value ?annotation name expr =
  let open Ast_helper in
  let pat = Pat.var (Location.mknoloc name) in
  let pat =
    match annotation with
    | None -> pat
    | Some ty -> Pat.constraint_ pat (Parse.core_type (Lexing.from_string ty))
  in
  let m = Otterface_sig.Source.parenthesize_aliases in
  Format.asprintf "%a@." Pprintast.structure_item
    (m.structure_item m (Str.value Asttypes.Nonrecursive [ Vb.mk pat expr ]))

let value_binding env name ty (dummy : Dummy.value option) =
  match dummy with
  | Some { expr; mutable_state } ->
      if mutable_state || Dummy.polymorphic_parameter env ty then
        let_value ~annotation:(Printer.type_expr env ty) name expr
      else let_value name expr
  | None -> let_value name Dummy.assert_false

let module_name = function
  | Sig_module (id, _, _, _, _) -> Ident.name id
  | _ -> "?"

let rec_modules env ~prefix items =
  let group_env = Env.add_signature items env in
  String.concat ""
    (List.mapi
       (fun i item ->
         match item with
         | Sig_module (_, _, md, _, _) when only_functions group_env md.md_type
           ->
             let name = module_name item in
             Printf.sprintf "%s %s : %s = %s\n"
               (if i = 0 then "module rec" else "and")
               name
               (Printer.modtype group_env md.md_type)
               name
         | _ ->
             unsupported
               "%s%s: recursive modules with items other than functions are \
                not supported"
               prefix (module_name item))
       items)

let rec signature ?functor_ ctx env prefix sg =
  let sg = Printer.aliases ~path:prefix env sg in
  let buf = Buffer.create 4096 in
  let env = ref env in
  (* Items whose declaration is also their implementation (types, module
     types, class types, extensions, externals) are printed together, so
     that the printer keeps recursive groups and ghost items whole. *)
  let copied = ref [] and copied_env = ref !env in
  let flush () =
    if !copied <> [] then begin
      Buffer.add_string buf
        (Printer.signature ~path:prefix !copied_env (List.rev !copied));
      copied := []
    end
  in
  let add item = env := Env.add_signature [ item ] !env in
  let copy item =
    if !copied = [] then copied_env := !env;
    copied := item :: !copied;
    add item
  in
  let rec loop = function
    | [] -> ()
    | item :: rest -> (
        match item with
        | Sig_type _ ->
            copy (transform !env item);
            loop rest
        | Sig_modtype _ | Sig_class_type _ | Sig_typext _
        | Sig_value (_, { val_kind = Val_prim _; _ }, _) ->
            copy item;
            loop rest
        | Sig_value (id, vd, _) ->
            flush ();
            let name = Ident.name id in
            let dummy = Dummy.value !env vd.val_type in
            if Option.is_none dummy then
              ctx.raising <-
                {
                  path = prefix ^ name;
                  ty = Printer.type_expr !env vd.val_type;
                  functor_;
                }
                :: ctx.raising;
            let text = value_binding !env name vd.val_type dummy in
            Buffer.add_string buf text;
            add item;
            loop rest
        | Sig_module (id, Mp_absent, md, _, _) ->
            flush ();
            let target =
              match md.md_type with
              | Mty_alias p -> Path.name p
              | _ ->
                  unsupported "%s%s: absent module without an alias type" prefix
                    (Ident.name id)
            in
            Printf.bprintf buf "module %s = %s\n" (Ident.name id) target;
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
            Buffer.add_string buf (rec_modules !env ~prefix items);
            List.iter add items;
            loop rest
        | Sig_module (id, Mp_present, md, Trec_not, vis) ->
            flush ();
            let name = Ident.name id in
            let text, mty =
              module_type ?functor_ ctx !env (prefix ^ name) md.md_type
            in
            Printf.bprintf buf "module %s = %s\n" name text;
            add
              (Sig_module
                 (id, Mp_present, { md with md_type = mty }, Trec_not, vis));
            loop rest
        | Sig_class (id, _, _, _) ->
            unsupported "%s%s: classes are not supported" prefix (Ident.name id)
        )
  in
  loop sg;
  flush ();
  Buffer.contents buf

and module_type ?functor_ ctx env path mty =
  match Mtype.scrape env mty with
  | Mty_signature sg ->
      let text = signature ?functor_ ctx env (path ^ ".") sg in
      ( Printf.sprintf "struct\n%send" text,
        Mty_signature (transform_signature ~repr:Constant env sg) )
  | Mty_functor (Unit, result) ->
      let text, _ = module_type ~functor_:path ctx env (path ^ "()") result in
      (Printf.sprintf "functor () ->\n%s" text, mty)
  | Mty_functor (Named (id, arg), result) ->
      let name, env' =
        match id with
        | Some id -> (Ident.name id, Env.add_module id Mp_present arg env)
        | None -> ("_", env)
      in
      let text, _ =
        module_type ~functor_:path ctx env' (path ^ "(" ^ name ^ ")") result
      in
      ( Printf.sprintf "functor (%s : %s) ->\n%s" name (Printer.modtype env arg)
          text,
        mty )
  | Mty_ident p | Mty_alias p ->
      unsupported "%s: module type %s cannot be expanded" path
        (Printer.path env p)

let module_ env ~path mty =
  let ctx = { raising = [] } in
  let text, mty = module_type ctx env path mty in
  (text, mty, List.rev ctx.raising)

let structure env ~name sg =
  let ctx = { raising = [] } in
  let text = signature ctx env (name ^ ".") sg in
  { text; raising = List.rev ctx.raising }
