module H = Mockerface_hooks__Bar

module Int0 = struct
  type t = int

  let compare = compare
  let zero = 0
end

module Str0 = struct
  type t = string

  let compare = compare
  let zero = ""
end

let try_ name f =
  match f () with
  | () -> ()
  | exception e -> Printf.printf "%s: raised %s\n" name (Printexc.to_string e)

let () =
  (* A function no test configured. *)
  try_ "f" (fun () -> ignore (Bar.f ~name:"a" 1));
  (* returns, set (computed from the call), raises. *)
  H.F.returns 3;
  Printf.printf "f returns %d\n" (Bar.f ~verbose:true ~name:"b" 2);
  H.F.set (fun c -> c.arg3 * 10);
  Printf.printf "f computes %d\n" (Bar.f ~name:"c" 4);
  H.F.raises Exit;
  try_ "f" (fun () -> ignore (Bar.f ~name:"d" 5));
  (* Every call is recorded, configured or not; seq counts calls to every
     function, the fixture's call to Baz.open_ being the first. *)
  List.iter
    (fun (c : H.F.call) ->
      Printf.printf "f #%d verbose=%s name=%s arg3=%d\n" c.seq
        (match c.verbose with Some b -> string_of_bool b | None -> "-")
        c.name c.arg3)
    (H.F.calls ());
  H.F.reset ();
  Printf.printf "after reset: %d calls\n" (List.length (H.F.calls ()));
  try_ "f" (fun () -> ignore (Bar.f ~name:"e" 6));
  (* Polymorphic functions: a polymorphic behaviour, existential calls. *)
  H.Id.set { run = (fun x -> x) };
  Printf.printf "id: %s %d\n" (Bar.id "x") (Bar.id 7);
  List.iter (fun (H.Id.Call c) -> Printf.printf "id #%d\n" c.seq) (H.Id.calls ());
  H.Length.returns 42;
  Printf.printf "length = %d\n" (Bar.length [ 1; 2 ]);
  H.First.set { run = (fun l -> match l with x :: _ -> Some x | [] -> None) };
  Printf.printf "first = %s\n" (Option.get (Bar.first [ "x" ]));
  H.Tag.set { run = (fun x -> x) };
  Printf.printf "tag: %b\n" (Bar.tag `A = `A);
  (* Values of an abstract type: distinct, and recognised in calls. *)
  Printf.printf "mock_t 1 = mock_t 2: %b\n" (H.mock_t 1 = H.mock_t 2);
  H.Make_t.returns (H.mock_t 5);
  H.G.set (fun c -> c.arg1 = c.arg2);
  Printf.printf "g: %b\n" (Bar.g (Bar.make_t ()) Bar.default);
  List.iter
    (fun (c : H.G.call) ->
      Printf.printf "g got mock_t 5: %b, mock_t 0: %b\n" (c.arg1 = H.mock_t 5)
        (c.arg2 = H.mock_t 0))
    (H.G.calls ());
  (* Exceptions are the companion's. *)
  H.Make_t.raises (Bar.Failed "boom");
  (match Bar.make_t () with
  | _ -> ()
  | exception H.Failed s -> Printf.printf "H.Failed %s\n" s);
  (* Values: a dummy, or the fixture's. *)
  Printf.printf "zero = %d, handle from the fixture: %b, Opt.level = %d\n"
    Bar.zero
    (Bar.handle = Baz.open_ "test")
    Bar.Opt.level;
  (* Hook names: Safe_ (module Safe exists), Format_ (Format.formatter). *)
  H.Safe.Make.returns (H.Safe.mock_t 1);
  H.Safe_.returns ();
  Bar.safe (Bar.Safe.make ());
  H.Format_.returns ();
  Bar.format Format.std_formatter;
  let make = List.map (fun (c : H.Safe.Make.call) -> c.seq) (H.Safe.Make.calls ())
  and safe = List.map (fun (c : H.Safe_.call) -> c.seq) (H.Safe_.calls ()) in
  Printf.printf "Safe.make before safe: %b\n" (List.hd make < List.hd safe);
  (* No hook: stubbed as with --stubs. *)
  try_ "( +! )" (fun () -> ignore (Bar.( +! ) 1 2));
  try_ "dial" (fun () -> Bar.dial 1);
  try_ "Tree.size" (fun () -> ignore (Bar.Tree.size Leaf));
  Printf.printf "Key.zero = %d\n" Bar.Key.zero;
  let module M = Bar.Make (struct end) in
  Printf.printf "Make().v = %d\n" M.v;
  (* Functors: the hooks are shared by every application, a behaviour is a
     functor over the parameters. A value with no dummy is read from its
     hook when the functor is applied. *)
  try_ "Store (Int0)" (fun () ->
      let module S = Bar.Store (Int0) in
      ());
  H.Store_.Zero.set
    (module functor (X : Bar.ORD) -> struct
      let zero = X.zero
    end : H.Store_.Zero.BEHAVIOUR);
  let module S1 = Bar.Store (Int0) in
  let module S2 = Bar.Store (Str0) in
  Printf.printf "S1.zero = %d, S2.zero = %S\n" S1.zero S2.zero;
  try_ "S1.add" (fun () -> ignore (S1.add 1 S1.empty));
  (* A behaviour uses the parameter and makes values of the result's types. *)
  H.Store_.Add.set
    (module functor (X : Bar.ORD) -> struct
      module T = H.Store_types (X)

      let add x (T.Mock_t n) = T.mock_t (if X.compare x X.zero = 0 then n else n + 1)
    end : H.Store_.Add.BEHAVIOUR);
  H.Store_.Size.set
    (module functor (X : Bar.ORD) -> struct
      module T = H.Store_types (X)

      let size (T.Mock_t n) = n
    end : H.Store_.Size.BEHAVIOUR);
  let n1 = S1.size (S1.add 0 (S1.add 5 S1.empty)) in
  let n2 = S2.size (S2.add "a" (S2.add "b" S2.empty)) in
  Printf.printf "S1.size = %d, S2.size = %d\n" n1 n2;
  (* Calls are existential in the arguments of the parameter's types; seq
     and instance say which call and which application. *)
  List.iter
    (fun (H.Store_.Add.Call c) ->
      Printf.printf "add #%d instance %d\n" c.seq c.instance)
    (H.Store_.Add.calls ());
  H.Store_.Size.returns 42;
  Printf.printf "size returns %d\n" (S2.size S2.empty);
  H.Store_.Add.raises Exit;
  try_ "S2.add" (fun () -> ignore (S2.add "c" S2.empty));
  H.Store_.Add.reset ();
  Printf.printf "after reset: %d calls\n" (List.length (H.Store_.Add.calls ()));
  (* A polymorphic function, a submodule with a closed argument. *)
  H.Store_.Map.set
    (module functor (X : Bar.ORD) -> struct
      let map f l = List.rev (List.map f l)
    end : H.Store_.Map.BEHAVIOUR);
  Printf.printf "map: %s\n"
    (String.concat " " (List.map string_of_int (S1.map succ [ 1; 2 ])));
  H.Store_.Sub.F.returns 7;
  Printf.printf "Sub.f = %d\n" (S2.Sub.f ~verbose:true "x");
  List.iter
    (fun (H.Store_.Sub.F.Call c) ->
      Printf.printf "Sub.f instance %d verbose=%b\n" c.instance
        (c.verbose = Some true))
    (H.Store_.Sub.F.calls ())
