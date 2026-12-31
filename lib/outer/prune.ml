open Parsetree

(* [made] and [made_or] say how [initial] makes the mocks, for the log:
   "seeded, outlined" and "seeded or outlined". *)
let relax ?(log = ignore) check initial ~made ~made_or =
  (* The initial mocks are guesses: a mock that no longer compiles is taken
     whole, one at a time; if the units themselves fail, all are. *)
  let rec go relaxed all =
    let strict n = (not all) && not (List.mem n relaxed) in
    let mocks = initial strict in
    match Check.diagnose ~log check mocks with
    | Passes ->
        log
          (Printf.sprintf "starting from %d mock%s (%s)" (List.length mocks)
             (if List.length mocks = 1 then "" else "s")
             (if all then "unpruned"
              else if relaxed = [] then made
              else made ^ ", except " ^ String.concat ", " relaxed));
        mocks
    | Mock_fails (n, _) when strict n ->
        log ("taking " ^ n ^ " whole: its " ^ made_or ^ " mock fails");
        go (n :: relaxed) all
    | _ when not all ->
        log ("taking every mock whole: the " ^ made_or ^ " ones fail");
        go relaxed true
    | Mock_fails (n, why) -> (
        let why = String.trim why in
        match Check.interface check n with
        | Some file ->
            raise
              (Check.Error
                 (Printf.sprintf
                    "--interface %s=%s: this interface does not stand in for \
                     the real one:\n\
                     %s"
                    n file why))
        | None ->
            raise
              (Check.Error
                 (Printf.sprintf
                    "the mock of %s, printed from its .cmi, does not stand in \
                     for the real interface:\n\
                     %s\n\
                     %s\n\
                     This is a bug of otterface: please report it."
                    n why (Check.by_hand n))))
    | Unit_fails (why, involved) ->
        let name n =
          match Check.interface check n with
          | Some _ -> n ^ " (given with --interface)"
          | None -> n
        in
        raise
          (Check.Error
             ((match Check.units check with
                | [ _ ] ->
                    "the unit does not compile the same way against mocks of \
                     its"
                | _ ->
                    "the library's units do not compile the same way against \
                     mocks of their")
             ^ " unpruned dependencies:\n" ^ String.trim why ^ "\n"
             ^ (match involved with
               | [] -> ""
               | ns ->
                   "The names that differ come from "
                   ^ String.concat ", " (List.map name ns)
                   ^ ". ")
             ^ "If otterface cannot reproduce a dependency's interface, write \
                it by hand and give it with --interface UNIT=FILE (see \
                otterface --help). Unless an interface given that way is the \
                cause, this is a bug of otterface: please report it."))
  in
  go [] false

let start ?log check =
  relax ?log check ~made:"seeded, outlined" ~made_or:"seeded or outlined"
    (fun strict -> Check.mocks check ~seed:strict ~outline:strict)

let start_merged ?log check mocks =
  relax ?log check ~made:"merged" ~made_or:"merged" (fun strict ->
      (* A mock taken whole can mention units no merged mock does. *)
      Check.complete check ~outline:strict
        (List.map
           (fun (m : Mock.t) ->
             if strict m.name then m else Check.whole check m)
           mocks))

(* Items: a whole item, or one declaration of a group. *)
type element = Item of int | Decl of int * int

let group_size item =
  match item.psig_desc with
  | Psig_type (_, ds) | Psig_typesubst ds -> List.length ds
  | Psig_recmodule mds -> List.length mds
  | _ -> 1

let elements sg =
  List.concat
    (List.mapi
       (fun i item ->
         match item.psig_desc with
         | Psig_attribute _ -> []
         | _ ->
             let n = group_size item in
             if n = 1 then [ Item i ] else List.init n (fun j -> Decl (i, j)))
       sg)

let rebuild sg kept =
  let keep_decls i ds =
    List.filteri (fun j _ -> List.mem (Decl (i, j)) kept) ds
  in
  List.concat
    (List.mapi
       (fun i item ->
         match item.psig_desc with
         | Psig_attribute _ -> [ item ]
         | _ when group_size item = 1 ->
             if List.mem (Item i) kept then [ item ] else []
         | Psig_type (rf, ds) -> (
             match keep_decls i ds with
             | [] -> []
             | ds -> [ { item with psig_desc = Psig_type (rf, ds) } ])
         | Psig_typesubst ds -> (
             match keep_decls i ds with
             | [] -> []
             | ds -> [ { item with psig_desc = Psig_typesubst ds } ])
         | Psig_recmodule mds -> (
             match keep_decls i mds with
             | [] -> []
             | mds -> [ { item with psig_desc = Psig_recmodule mds } ])
         | _ -> [ item ])
       sg)

(* Features: parts of a definition that can be dropped. *)
type feature =
  | Definition of int * int
  | Manifest of int * int
  | Variance of int * int
  | Injectivity of int * int
  | Modtype of int
  | Sharing of int * string  (** An alias of a value's type. *)

let features sg =
  List.concat
    (List.mapi
       (fun i item ->
         match item.psig_desc with
         | Psig_type (_, ds) ->
             List.concat
               (List.mapi
                  (fun j d ->
                    (if d.ptype_kind <> Ptype_abstract then
                       [ Definition (i, j) ]
                     else [])
                    @ (if d.ptype_manifest <> None then [ Manifest (i, j) ]
                       else [])
                    @
                    (* Only an abstract type's annotations can be dropped: on
                       a concrete type they are inferred anyway, and dropping
                       them first would leave no variance for abstracting. *)
                    let abstract =
                      d.ptype_kind = Ptype_abstract && d.ptype_manifest = None
                    in
                    let has p = abstract && List.exists p d.ptype_params in
                    (if has (fun (_, (v, _)) -> v <> Asttypes.NoVariance) then
                       [ Variance (i, j) ]
                     else [])
                    @
                    if has (fun (_, (_, i)) -> i = Asttypes.Injective) then
                      [ Injectivity (i, j) ]
                    else [])
                  ds)
         | Psig_modtype { pmtd_type = Some _; _ } -> [ Modtype i ]
         | Psig_value vd ->
             List.map (fun n -> Sharing (i, n)) (Mock.sharing_aliases vd)
         | _ -> [])
       sg)

let apply mock path sg kept =
  let keep f = List.mem f kept in
  List.mapi
    (fun i item ->
      match item.psig_desc with
      | Psig_type (rf, ds) ->
          let ds =
            List.mapi
              (fun j d ->
                let def = keep (Definition (i, j)) in
                let man = keep (Manifest (i, j)) in
                let abstract =
                  d.ptype_kind = Ptype_abstract && d.ptype_manifest = None
                in
                let d =
                  let kind = if def then d.ptype_kind else Ptype_abstract in
                  let manifest = if man then d.ptype_manifest else None in
                  if abstract then d
                  else if kind = Ptype_abstract && manifest = None then
                    Mock.abstract mock path d
                  else { d with ptype_kind = kind; ptype_manifest = manifest }
                in
                if abstract then
                  Mock.strip_variance
                    ~variance:(not (keep (Variance (i, j))))
                    ~injectivity:(not (keep (Injectivity (i, j))))
                    d
                else d)
              ds
          in
          { item with psig_desc = Psig_type (rf, ds) }
      | Psig_modtype mtd when not (keep (Modtype i)) ->
          { item with psig_desc = Psig_modtype { mtd with pmtd_type = None } }
      | Psig_value vd ->
          let keep =
            List.filter
              (fun n -> keep (Sharing (i, n)))
              (Mock.sharing_aliases vd)
          in
          { item with psig_desc = Psig_value (Mock.drop_aliases ~keep vd) }
      | _ -> item)
    sg

let replace mocks (mock : Mock.t) path sg =
  List.map
    (fun (m : Mock.t) ->
      if m.name = mock.name then
        Mock.with_signature m (Mock.set path sg m.signature)
      else m)
    mocks

let find mocks name = List.find (fun (m : Mock.t) -> m.name = name) mocks

let key mocks =
  String.concat "\000"
    (List.map (fun (m : Mock.t) -> m.name ^ "\001" ^ Mock.text m) mocks)

(* One pass. Whole modules first, then each module left, after the modules
   that use it, so that an item only a user named is already free when its
   own module comes. In a module: its items; the module itself, at once, if
   none is left; its features, and its items again whenever the features
   changed, since a definition made abstract frees the items only it named;
   then its submodules. *)
let pass ~log check mocks =
  let names =
    Ddmin.run
      ~test:(fun names ->
        Check.check check
          (List.filter (fun (m : Mock.t) -> List.mem m.name names) mocks))
      (List.map (fun (m : Mock.t) -> m.name) mocks)
  in
  let mocks = List.filter (fun (m : Mock.t) -> List.mem m.name names) mocks in
  let rec node mocks name path =
    (if path = [] then
       let n = List.length (elements (find mocks name).signature) in
       log
         (Printf.sprintf "%s: %d item%s (%d checks so far)" name n
            (if n = 1 then "" else "s")
            (Check.checks check)));
    let rec shrink mocks =
      let mock = find mocks name in
      let sg = Mock.get path mock.signature in
      let kept =
        Ddmin.run
          ~test:(fun kept ->
            Check.check check (replace mocks mock path (rebuild sg kept)))
          (elements sg)
      in
      let mocks = replace mocks mock path (rebuild sg kept) in
      let mock = find mocks name in
      let sg = Mock.get path mock.signature in
      let without = List.filter (fun (m : Mock.t) -> m.name <> name) mocks in
      if path = [] && kept = [] && Check.check check without then None
      else
        let all = features sg in
        let kept =
          Ddmin.run
            ~test:(fun kept ->
              Check.check check
                (replace mocks mock path (apply mock path sg kept)))
            all
        in
        let mocks = replace mocks mock path (apply mock path sg kept) in
        if List.length kept < List.length all then shrink mocks else Some mocks
    in
    match shrink mocks with
    | None -> List.filter (fun (m : Mock.t) -> m.name <> name) mocks
    | Some mocks ->
        let sg = Mock.get path (find mocks name).signature in
        List.fold_left
          (fun mocks sub -> node mocks name (path @ [ sub ]))
          mocks (Mock.submodule_names sg)
  in
  (* [Check.order] puts each module after the modules it uses. *)
  List.fold_left
    (fun mocks name -> node mocks name [])
    mocks
    (List.rev_map (fun (m : Mock.t) -> m.name) (Check.order check mocks))

let rec run ?(log = ignore) check mocks =
  let mocks' = pass ~log check mocks in
  if key mocks' = key mocks then mocks' else run ~log check mocks'
