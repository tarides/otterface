module M = Bar.Make (Int)
let m = M.empty
let () = print_endline "started"
let try_ name f =
  match f () with
  | () -> Printf.printf "%s: returned\n" name
  | exception e -> Printf.printf "%s: raised %s\n" name (Printexc.to_string e)
let () =
  try_ "Bar.f" (fun () -> ignore (Bar.f ~name:"x" 1));
  try_ "Bar.g" (fun () -> Bar.g 1);
  try_ "Bar.Safe.make" (fun () -> ignore (Bar.Safe.make ()));
  try_ "M.add" (fun () -> ignore (M.add 2 "two" m));
  try_ "Bar.Tree.size" (fun () -> ignore (Bar.Tree.size (Bar.Tree.Node [])));
  print_endline (Bar.ident "ident works");
  Printf.printf "zero = %d, names = %d, color is Red: %b\n" Bar.zero
    (List.length Bar.names) (Bar.color = Bar.Red);
  (try raise (Bar.Failed "x") with Bar.Failed s -> Printf.printf "Failed %s caught\n" s);
  Printf.printf "L.length = %d\n" (Bar.L.length [ 1; 2 ]);
  try_ "Bar.fork" (fun () -> ignore (Bar.fork ()));
  try_ "Bar.RA.f" (fun () -> ignore (Bar.RA.f ()));
  Printf.printf "v = %s, gi is GI: %b, uv is U 0: %b\n"
    (match Bar.v with `A -> "`A" | `B n -> Printf.sprintf "`B %d" n)
    (match Bar.gi with Bar.GI -> true) (Bar.uv = Bar.U 0)
