open Parsetree

let start ?(log = ignore) check =
  (* Seeding and outlining are guesses: a mock that no longer compiles is
     taken whole, one at a time; if the unit itself fails, all are. *)
  let rec go relaxed all =
    let strict n = (not all) && not (List.mem n relaxed) in
    let mocks = Check.mocks check ~seed:strict ~outline:strict in
    match Check.diagnose check mocks with
    | Passes ->
        log
          (Printf.sprintf "starting from %d mocks (%s)" (List.length mocks)
             (if all then "unpruned"
              else if relaxed = [] then "seeded, outlined"
              else "seeded, outlined, except " ^ String.concat ", " relaxed));
        mocks
    | Mock_fails n when strict n ->
        log ("taking " ^ n ^ " whole: its seeded or outlined mock fails");
        go (n :: relaxed) all
    | _ when not all ->
        log "taking every mock whole: the seeded or outlined ones fail";
        go relaxed true
    | _ ->
        raise
          (Check.Error
             "the unit does not type-check the same way against mocks of its \
              unpruned dependencies; please report it")
  in
  go [] false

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
      | _ -> item)
    sg

let replace mocks (mock : Mock.t) path sg =
  List.map
    (fun (m : Mock.t) ->
      if m.name = mock.name then
        { m with signature = Mock.set path sg m.signature }
      else m)
    mocks

let find mocks name = List.find (fun (m : Mock.t) -> m.name = name) mocks

let key mocks =
  String.concat "\000"
    (List.map
       (fun (m : Mock.t) ->
         m.name ^ "\001" ^ Otterface_sig.Mockdir.text (Mock.source m))
       mocks)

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
    let mock = find mocks name in
    let sg = Mock.get path mock.signature in
    if path = [] then
      log
        (Printf.sprintf "%s: %d items (%d checks so far)" name
           (List.length (elements sg))
           (Check.checks check));
    let kept =
      Ddmin.run
        ~test:(fun kept ->
          Check.check check (replace mocks mock path (rebuild sg kept)))
        (elements sg)
    in
    let mocks = replace mocks mock path (rebuild sg kept) in
    let mock = find mocks name in
    let sg = Mock.get path mock.signature in
    let kept =
      Ddmin.run
        ~test:(fun kept ->
          Check.check check (replace mocks mock path (apply mock path sg kept)))
        (features sg)
    in
    let mocks = replace mocks mock path (apply mock path sg kept) in
    let sg = Mock.get path (find mocks name).signature in
    List.fold_left
      (fun mocks sub -> node mocks name (path @ [ sub ]))
      mocks (Mock.submodule_names sg)
  in
  List.fold_left (fun mocks name -> node mocks name []) mocks names

let rec run ?(log = ignore) check mocks =
  let mocks' = pass ~log check mocks in
  if key mocks' = key mocks then mocks' else run ~log check mocks'
