#!/bin/sh
# Mockerface on itself and on its dependencies.
#
# 1. Mock (with --stubs) the compiled interfaces of mockerface's own modules.
# 2. Mock (with --stubs), in one run, every unit of its dependencies:
#    compiler-libs.common, cmdliner and unix.
# 3. Type-check mockerface's own sources against those mocks only, with the
#    real libraries off the load path: the mocks must be faithful.
# 4. Link mockerface against the stubs of all its dependencies: it links,
#    and stops at startup on the first value with no dummy (values of
#    abstract types owned by another unit, such as Ident.Set.empty).
# 4b. Link it against the real compiler-libs and stubs of cmdliner and unix:
#    it starts, and stops at its first call to a stub.
#
# Run from the project root: opam exec -- test/self/run.sh [WORKDIR]
set -eu

root=$(pwd)
work=${1:-_build/selftest}
case $work in /*) ;; *) work=$root/$work ;; esac

dune build 2>&1
mockerface=$root/_build/default/bin/mockerface/main.exe
stdlib=$(ocamlc -where)
lib=$(dirname "$stdlib")

rm -rf "$work"
mkdir -p "$work"
cd "$work"

# The compilation units of a library archive, as .cmi files in its directory.
units() { # archive dir
  ocamlobjinfo "$1" | sed -n 's/^Unit name: //p' |
    while read -r unit; do
      cmi=$2/$(echo "$unit" | sed 's/^./\L&/').cmi
      if [ -f "$cmi" ]; then echo "$cmi"; fi
    done
}

echo "== 1. mockerface on its own interfaces"
own=$(ls "$root"/_build/default/lib/sig/.otterface_sig.objs/byte/*.cmi \
  "$root"/_build/default/lib/mock/.mockerface.objs/byte/*.cmi \
  "$root"/_build/default/bin/mockerface/.main.eobjs/byte/*.cmi)
echo "$(echo "$own" | wc -l) interfaces"
"$mockerface" --stubs -I "$stdlib/compiler-libs" -I "$lib/cmdliner" \
  -I "$stdlib/unix" $own -o own 2> own.warnings
echo "stubs compiled: $(ls own/*.cmo | wc -l)"
sed 's/; it raises.*//' own.warnings

echo "== 2. mockerface on its dependencies"
# The units of the archives, closed under the interfaces they import from
# the same directories (interface-only modules such as Parsetree have no
# unit in the archive).
dirs="$stdlib/compiler-libs $lib/cmdliner $stdlib/unix"
deps=$( (units "$stdlib/compiler-libs/ocamlcommon.cma" "$stdlib/compiler-libs"
  units "$lib/cmdliner/cmdliner.cma" "$lib/cmdliner"
  units "$stdlib/unix/unix.cma" "$stdlib/unix") | sort -u)
while :; do
  more=$(for cmi in $deps; do
    ocamlobjinfo "$cmi" | sed -n '/^Interfaces imported/,/^[A-Z]/s/^\t[0-9a-f-]*\t//p'
  done | sort -u | while read -r unit; do
    base=$(echo "$unit" | sed 's/^./\L&/')
    for d in $dirs; do if [ -f "$d/$base.cmi" ]; then echo "$d/$base.cmi"; fi; done
  done)
  next=$(printf '%s\n%s\n' "$deps" "$more" | sort -u)
  [ "$next" = "$deps" ] && break
  deps=$next
done
echo "$(echo "$deps" | wc -l) interfaces"
"$mockerface" --stubs $deps -o deps 2> deps.warnings
echo "stubs compiled: $(ls deps/*.cmo | wc -l)"
echo "values with no dummy: $(grep -c warning deps.warnings || true)"

echo "== 3. mockerface's sources type-check against the mocks only"
mkdir src
cp "$root"/lib/sig/*.ml "$root"/lib/sig/*.mli "$root"/lib/mock/*.ml \
  "$root"/lib/mock/*.mli "$root"/bin/mockerface/main.ml src/
# The alias modules dune generates for the two wrapped libraries.
printf 'module Deps = Deps\nmodule Ocamlc = Ocamlc\nmodule Printer = Printer\nmodule Source = Source\n' \
  > src/otterface_sig.ml
printf 'module Dummy = Dummy\nmodule Stubs = Stubs\n' > src/mockerface.ml
cd src
order=$(ocamldep -sort -I . *.mli *.ml)
for f in $order; do
  ocamlc -c -nocwd -I . -I ../deps -w -a "$f"
done
echo "type-checked: $(echo $order | wc -w) files"
cd ..

echo "== 4. mockerface linked against the stubs of all its dependencies"
deps_order=$(cd deps && ocamldep -sort -I . *.ml | tr ' ' '\n' | sed -n 's/\.ml$/.cmo/p')
src_order=$(echo $order | tr ' ' '\n' | sed -n 's/\.ml$/.cmo/p')
# An archive, so that only the units mockerface uses are linked.
(cd deps && ocamlc -a -o ../deps.cma $deps_order)
ocamlc -o all-stubs.byte deps.cma \
  $(for f in $src_order; do echo src/$f; done)
echo "linked; running it stops at the first value with no dummy:"
./all-stubs.byte --help 2>&1 | head -1 || true

echo "== 4b. mockerface on the real compiler-libs, stubs of cmdliner and unix"
cli=$(echo "$deps" | grep -e /cmdliner/ -e /unix/)
"$mockerface" --stubs $cli -o cli 2> cli.warnings
mkdir src-cli
cp src/*.ml src/*.mli src-cli/
cd src-cli
for f in $order; do
  ocamlc -c -nocwd -I . -I ../cli -I +compiler-libs -w -a "$f"
done
cli_order=$(cd ../cli && ocamldep -sort -I . *.ml | tr ' ' '\n' | sed -n 's/\.ml$/.cmo/p')
# An archive, so that only the units mockerface uses are linked.
(cd ../cli && ocamlc -a -o ../cli.cma $cli_order)
ocamlc -I +compiler-libs -o ../cli-stubs.byte ocamlcommon.cma ../cli.cma \
  $src_order
cd ..
echo "linked; running it starts and stops at its first call to a stub:"
./cli-stubs.byte --help 2>&1 | head -1 || true
