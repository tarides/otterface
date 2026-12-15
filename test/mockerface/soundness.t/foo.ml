let v = Bar.make 3
let n = match Baz.kind with Baz.A -> 0 | _ -> 1
let w = Lib__Module.twice (Bar.size v)
let l = List.map succ [ n; w ]
