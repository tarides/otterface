# otterface

Otterface infers the *outerface* of an OCaml compilation unit, or of a
library: a cut-down signature of everything it uses from other modules,
written to a `.mlo` file. It is the counterpart of `ocamlc -i`, which
infers what a unit provides.

This repository holds two tools sharing one library:

- **otterface** infers outerfaces ([manual](doc/otterface.md));
- **mockerface** turns signatures (`.mlo`, `.mli`, `.cmi`) into mock
  modules: type-check-only, failing stubs, or hooks that a test configures
  and that record their calls ([manual](doc/mockerface.md)).

## Install

Not yet on opam. It needs OCaml 5.5:

```sh
opam pin add otterface git+https://github.com/tarides/otterface.git
```

## Quick start

```sh
otterface -o foo.mlo -- ocamlc -c -I lib foo.ml   # what foo.ml uses
mockerface foo.mlo -o mocks                        # mocks of it
mkdir real                                         # only Stdlib real
cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml # compiles: it is sound
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

ISC, copyright Tarides; see [LICENSE.md](LICENSE.md).
