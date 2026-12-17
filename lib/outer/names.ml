open Parsetree
module S = Set.Make (String)

(* Where a unit is printed: at the top level under a name, or in place of
   the alias [module X = U] of another unit ([In (w, x)]). *)
type place = Top of string | In of string * string

(* A top-level module alias to a unit: [module X = U] is [Some (X, U)]. *)
let alias item =
  match item.psig_desc with
  | Psig_module
      {
        pmd_name = { txt = Some x; _ };
        pmd_type = { pmty_desc = Pmty_alias { txt = Longident.Lident u; _ }; _ };
        _;
      } ->
      Some (x, u)
  | _ -> None

(* The places of [units], the units of [demoted] printed as they are. *)
let placement ~opened ~demoted units =
  let names = List.map fst units in
  let parent = Hashtbl.create 16 in
  (* [above u w]: [u] is [w] or a unit [w] is printed in. *)
  let rec above u w =
    u = w
    ||
    match Hashtbl.find_opt parent w with
    | Some (p, _) -> above u p
    | None -> false
  in
  List.iter
    (fun (w, sg) ->
      List.iter
        (fun item ->
          match alias item with
          | Some (x, u)
            when List.mem u names
                 && (not (S.mem u demoted))
                 && (not (Hashtbl.mem parent u))
                 && not (above u w) ->
              Hashtbl.replace parent u (w, x)
          | _ -> ())
        sg)
    units;
  let top = List.filter (fun u -> not (Hashtbl.mem parent u)) names in
  let opened_name u =
    if S.mem u demoted then None
    else List.find_map (fun (x, v) -> if v = u then Some x else None) opened
  in
  let fixed = List.filter (fun u -> opened_name u = None) top |> S.of_list in
  let place = Hashtbl.create 16 in
  ignore
    (List.fold_left
       (fun taken u ->
         match opened_name u with
         | Some x when not (S.mem x taken) ->
             Hashtbl.replace place u (Top x);
             S.add x taken
         | _ ->
             Hashtbl.replace place u (Top u);
             taken)
       fixed top);
  Hashtbl.iter (fun u (w, x) -> Hashtbl.replace place u (In (w, x))) parent;
  place

let rec root : Longident.t -> string = function
  | Lident r -> r
  | Ldot (l, _) | Lapply (l, _) -> root l.txt

(* [lid] with its root replaced by the path [p]. *)
let rec replace p : Longident.t -> Longident.t = function
  | Lident _ -> (
      let mk = Location.mknoloc in
      match p with
      | [] -> assert false
      | r :: rest ->
          List.fold_left
            (fun l s -> Longident.Ldot (mk l, mk s))
            (Longident.Lident r) rest)
  | Ldot (l, s) -> Ldot ({ l with txt = replace p l.txt }, s)
  | Lapply (l, a) -> Lapply ({ l with txt = replace p l.txt }, a)

let bound_by item =
  match item.psig_desc with
  | Psig_module { pmd_name = { txt = Some x; _ }; _ } -> [ x ]
  | Psig_recmodule mds -> List.filter_map (fun md -> md.pmd_name.txt) mds
  | _ -> []

(* What a rendering found: the top-level modules with the top-level names
   each mentions, and the units to print as they are. *)
type rendering = { modules : (string * signature * S.t) list; demote : S.t }

let render ~opened ~place units =
  let sigs = Hashtbl.of_seq (List.to_seq units) in
  let place_of u = Hashtbl.find_opt place u in
  let rec path u =
    match Hashtbl.find place u with
    | Top n -> [ n ]
    | In (w, x) -> path w @ [ x ]
  in
  (* The Stdlib modules, which a free root not naming a unit can be. *)
  let stdlib =
    S.of_list (List.map fst opened)
    |> S.union
         (match Hashtbl.find_opt sigs "Stdlib" with
         | Some sg -> S.of_list (List.concat_map bound_by sg)
         | None -> S.empty)
  in
  let demote = ref S.empty in
  (* The unit being printed; the modules bound where the printing is, and
     those bound since the start of that unit. *)
  let current = ref "" in
  let all = ref S.empty in
  let local = ref S.empty in
  let mentions = ref S.empty in
  let bind names =
    all := S.union !all (S.of_list names);
    local := S.union !local (S.of_list names)
  in
  let scoped f =
    let a = !all and l = !local in
    Fun.protect
      ~finally:(fun () ->
        all := a;
        local := l)
      f
  in
  let rec module_path (lid : Longident.t) =
    let lid = args lid in
    let r = root lid in
    if S.mem r !local then lid
    else
      let target, qualified =
        match place_of r with
        | Some (Top n) when n <> r -> ([ n ], Some [ "Stdlib"; n ])
        | Some _ -> (path r, None)
        | None -> ([ r ], if S.mem r stdlib then Some [ "Stdlib"; r ] else None)
      in
      let p =
        if not (S.mem (List.hd target) !all) then target
        else
          match qualified with
          | Some q when not (S.mem "Stdlib" !all) -> q
          | _ ->
              (match place_of !current with
              | Some (In _) -> demote := S.add !current !demote
              | _ -> demote := S.add r !demote);
              target
      in
      if not (S.mem (List.hd p) !all) then
        mentions := S.add (List.hd p) !mentions;
      if p = [ r ] then lid else replace p lid
  and args : Longident.t -> Longident.t = function
    | Lident _ as l -> l
    | Ldot (l, s) -> Ldot ({ l with txt = args l.txt }, s)
    | Lapply (f, a) ->
        Lapply ({ f with txt = args f.txt }, { a with txt = module_path a.txt })
  in
  (* A path whose root is a module only when it is qualified: a type, class,
     module type or constructor. *)
  let qualified (lid : Longident.t Location.loc) =
    match lid.txt with
    | Lident _ -> lid
    | _ -> { lid with txt = module_path lid.txt }
  in
  let open Ast_mapper in
  let super = default_mapper in
  let rec items m sg =
    List.map
      (fun item ->
        (match item.psig_desc with
        | Psig_recmodule _ -> bind (bound_by item)
        | _ -> ());
        let item = super.signature_item m item in
        bind (bound_by item);
        item)
      sg
  (* A unit's own signature: its aliases to the units printed in their place
     are replaced by those units. *)
  and unit_signature m u sg =
    List.map
      (fun item ->
        match alias item with
        | Some (x, v) when place_of v = Some (In (u, x)) ->
            let inner =
              let c = !current in
              Fun.protect
                ~finally:(fun () -> current := c)
                (fun () ->
                  current := v;
                  scoped (fun () ->
                      local := S.empty;
                      unit_signature m v (Hashtbl.find sigs v)))
            in
            let md =
              match item.psig_desc with
              | Psig_module md -> md
              | _ -> assert false
            in
            bind [ x ];
            {
              item with
              psig_desc =
                Psig_module
                  { md with pmd_type = Ast_helper.Mty.signature inner };
            }
        | _ -> List.hd (items m [ item ]))
      sg
  in
  let mapper =
    {
      super with
      signature = (fun m sg -> scoped (fun () -> items m sg));
      module_type =
        (fun m mty ->
          match mty.pmty_desc with
          | Pmty_functor ((Named ({ txt = Some x; _ }, _) as param), res) ->
              let param =
                match param with
                | Named (n, mt) -> Named (n, m.module_type m mt)
                | Unit -> Unit
              in
              let res =
                scoped (fun () ->
                    bind [ x ];
                    m.module_type m res)
              in
              { mty with pmty_desc = Pmty_functor (param, res) }
          | Pmty_alias lid ->
              {
                mty with
                pmty_desc = Pmty_alias { lid with txt = module_path lid.txt };
              }
          | Pmty_ident lid ->
              { mty with pmty_desc = Pmty_ident (qualified lid) }
          | _ -> super.module_type m mty);
      module_expr =
        (fun m me ->
          match me.pmod_desc with
          | Pmod_ident lid ->
              {
                me with
                pmod_desc = Pmod_ident { lid with txt = module_path lid.txt };
              }
          | _ -> super.module_expr m me);
      typ =
        (fun m t ->
          let t =
            match t.ptyp_desc with
            | Ptyp_constr (lid, a) ->
                { t with ptyp_desc = Ptyp_constr (qualified lid, a) }
            | Ptyp_class (lid, a) ->
                { t with ptyp_desc = Ptyp_class (qualified lid, a) }
            | Ptyp_package p ->
                {
                  t with
                  ptyp_desc =
                    Ptyp_package { p with ppt_path = qualified p.ppt_path };
                }
            | _ -> t
          in
          super.typ m t);
      with_constraint =
        (fun m c ->
          match c with
          | Pwith_module (l, r) ->
              Pwith_module (l, { r with txt = module_path r.txt })
          | Pwith_modsubst (l, r) ->
              Pwith_modsubst (l, { r with txt = module_path r.txt })
          | _ -> super.with_constraint m c);
      type_extension =
        (fun m te ->
          super.type_extension m
            { te with ptyext_path = qualified te.ptyext_path });
      extension_constructor =
        (fun m ec ->
          let ec =
            match ec.pext_kind with
            | Pext_rebind lid ->
                { ec with pext_kind = Pext_rebind (qualified lid) }
            | Pext_decl _ -> ec
          in
          super.extension_constructor m ec);
      class_type =
        (fun m ct ->
          let ct =
            match ct.pcty_desc with
            | Pcty_constr (lid, a) ->
                { ct with pcty_desc = Pcty_constr (qualified lid, a) }
            | _ -> ct
          in
          super.class_type m ct);
    }
  in
  let modules =
    List.filter_map
      (fun (u, sg) ->
        match place_of u with
        | Some (Top n) ->
            current := u;
            all := S.empty;
            local := S.empty;
            mentions := S.empty;
            let sg = unit_signature mapper u sg in
            Some (n, sg, S.remove n !mentions)
        | _ -> None)
      units
  in
  { modules; demote = !demote }

let sources ~opened units =
  let rec go demoted =
    let place = placement ~opened ~demoted units in
    let r = render ~opened ~place units in
    if S.is_empty r.demote then r.modules
    else (
      (* Each demotion prints one more unit as it is, and with every unit
         printed as it is nothing is captured. *)
      assert (not (S.subset r.demote demoted));
      go (S.union demoted r.demote))
  in
  let modules = go S.empty in
  let names = List.map (fun (n, _, _) -> n) modules in
  let order =
    try
      Otterface_sig.Deps.sort
        (List.map
           (fun (n, _, m) -> (n, List.filter (fun d -> S.mem d m) names))
           modules)
    with Otterface_sig.Deps.Cycle _ -> names
  in
  List.map
    (fun n ->
      let _, sg, _ = List.find (fun (n', _, _) -> n' = n) modules in
      (n, sg))
    order
