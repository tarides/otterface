(* A mock that fails to compile stops Mockdir.compile; the mocks after it
   whose dependencies were recompiled in that call must not be taken as up
   to date by the next call. *)

open Otterface_sig

let dir = Filename.concat (Sys.getcwd ()) "mocks"

let ocamlc =
  {
    Ocamlc.exe = "ocamlc";
    includes = [];
    opens = [];
    nostdlib = false;
    nopervasives = false;
  }

let () =
  let t = Mockdir.create ocamlc ~place:(fun _ -> dir) in
  let run mocks =
    match Mockdir.compile ~quiet:true t mocks with
    | _ -> Ok ()
    | exception Mockdir.Failed (name, _) -> Error name
  in
  let a0 = ("A", "type t = int\n", [])
  and a1 = ("A", "type t = string\n", [])
  and b_ok = ("B", "val x : int\n", [])
  and b_bad = ("B", "val x : Missing.t\n", [])
  and c = ("C", "val v : A.t\n", [ "A" ]) in
  assert (run [ a0; b_ok; c ] = Ok ());
  assert (run [ a1; b_bad; c ] = Error "B");
  assert (run [ a1; b_ok; c ] = Ok ());
  (* C must have been recompiled against the new A. *)
  Mockdir.write "user.ml" "let s : string = C.v\n";
  let status =
    Ocamlc.run ~quiet:true "ocamlc"
      [ "-c"; "-nocwd"; "-I"; dir; "-o"; "user.cmo"; "user.ml" ]
  in
  if status <> 0 then begin
    prerr_endline "C.cmi is stale: the user does not compile against the mocks";
    exit 1
  end
