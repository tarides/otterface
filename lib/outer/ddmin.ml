(* Split [xs] into [n] chunks of nearly equal lengths, in order. *)
let chunks n xs =
  let len = List.length xs in
  let rec go i xs =
    if i = n then []
    else
      let size = (len * (i + 1) / n) - (len * i / n) in
      let chunk = List.filteri (fun j _ -> j < size) xs in
      let rest = List.filteri (fun j _ -> j >= size) xs in
      chunk :: go (i + 1) rest
  in
  go 0 xs

let run ~test xs =
  let all = List.mapi (fun i x -> (i, x)) xs in
  let test kept = test (List.map snd kept) in
  let minus xs c = List.filter (fun x -> not (List.memq x c)) xs in
  (* The configuration is always the current [xs]; [test []] is known to
     fail, so a single element cannot be removed. *)
  let rec dd xs n =
    let len = List.length xs in
    if len < 2 then xs
    else
      let cs = chunks n xs in
      match List.find_opt test cs with
      | Some c -> dd c 2
      | None -> (
          let complements =
            if n = 2 then [] else List.map (fun c -> minus xs c) cs
          in
          match List.find_opt test complements with
          | Some c -> dd c (max (n - 1) 2)
          | None -> if n < len then dd xs (min len (2 * n)) else xs)
  in
  if all = [] || test [] then [] else List.map snd (dd all 2)
