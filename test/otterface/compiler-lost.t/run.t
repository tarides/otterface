A compiler that is lost during pruning, killed or no longer there to start,
said nothing of the candidate: otterface stops, rather than keep the items
whose removal it was checking. The script counts its calls.

  $ printf 'val x : int\nval unused : int\n' > bar.mli
  $ ocamlc -c bar.mli
  $ printf 'let y = Bar.x\nlet z = List.length []\n' > foo.ml
  $ cat > fake <<'EOF'
  > #!/bin/sh
  > echo call >> calls
  > if [ $(wc -l < calls) -eq "$LOST_AT" ]; then
  >   case $HOW in
  >   (kill) kill -9 $$ ;;
  >   (gone) chmod -x fake ;;
  >   esac
  > fi
  > exec ocamlc "$@"
  > EOF
  $ chmod +x fake
  $ lost() { rm -f calls; HOW=$1 LOST_AT=$2 otterface -- ./fake -c -I . foo.ml; echo "exit $?"; }
  $ lost never 0
  module Bar : sig val x : int end
  module Stdlib__List : sig val length : 'a list -> int end
  exit 0

Two calls before the last, pruning has started.

  $ n=$(($(wc -l < calls) - 2))
  $ lost kill $n
  otterface: error: $TESTCASE_ROOT/fake was killed by a signal
  exit 1
  $ lost gone $n
  otterface: error: cannot run $TESTCASE_ROOT/fake: Permission denied
  exit 1
