(* Ddmin returns a 1-minimal sublist, in order, and tries removing
   everything first. *)

open Otterface_outer

let check name ~test xs expected =
  let got = Ddmin.run ~test xs in
  if got <> expected then begin
    Printf.eprintf "%s: expected [%s], got [%s]\n" name
      (String.concat "; " (List.map string_of_int expected))
      (String.concat "; " (List.map string_of_int got));
    exit 1
  end

let contains_all needed kept = List.for_all (fun x -> List.mem x kept) needed

let () =
  let xs = List.init 20 Fun.id in
  check "needs nothing" ~test:(fun _ -> true) xs [];
  check "needs one" ~test:(contains_all [ 7 ]) xs [ 7 ];
  check "needs scattered" ~test:(contains_all [ 2; 11; 19 ]) xs [ 2; 11; 19 ];
  check "needs all" ~test:(contains_all xs) xs xs;
  check "empty input" ~test:(fun _ -> true) [] [];
  (* Either 3 or 4 suffices: the result must still be 1-minimal. *)
  let got = Ddmin.run ~test:(fun k -> List.mem 3 k || List.mem 4 k) xs in
  if not (got = [ 3 ] || got = [ 4 ]) then begin
    prerr_endline "alternatives: result is not 1-minimal";
    exit 1
  end;
  (* An order constraint the test does not see is kept by sublists. *)
  check "keeps order" ~test:(contains_all [ 15; 3 ]) xs [ 3; 15 ]
