(* Linked between the companion and Bar: sets values before Bar reads them.
   A Baz.handle comes from Baz itself, configured to return one. *)
let () =
  Mockerface_hooks__Baz.Open_.returns (Mockerface_hooks__Baz.mock_handle 9);
  Mockerface_hooks__Bar.Handle.value := Some (Baz.open_ "fixture");
  Mockerface_hooks__Bar.Opt.Level.value := Some 3
