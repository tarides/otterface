module H = Mockerface_hooks__Bar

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
  Printf.printf "Make().v = %d\n" M.v
