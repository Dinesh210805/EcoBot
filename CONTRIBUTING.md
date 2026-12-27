# Contributing to EcoBot

Issues and pull requests are welcome. The easiest way to help is with facts: a wrong bin, a missing item, a place that
has closed, or a guide that your city's rules contradict. Please link a source.

## Fix or add content (no Flutter needed)

1. Find the file in [data/README.md](data/README.md) and edit it.
2. Raise the number in `data/pack/pack_version.txt`.
3. Run `python scripts/build_pack.py`. It lists every problem it finds.
4. Run `python -m pytest scripts -q`, and commit the changed `ecobot_app/assets/pack/pack.json` too.

Once it is on `main`, phones get it from **Settings → Check for new content**.

## Change the app

1. Read [AGENTS.md](AGENTS.md): code style, safety rules, and the generated files you must not edit by hand.
2. For anything bigger than a small fix, write a short spec in `docs/specs/<area>/` first. [CLAUDE.md](CLAUDE.md) has the format.
3. Before you open a pull request, these must pass. CI runs them too:

```bash
cd ecobot_app && flutter analyze && flutter test
cd .. && python -m pytest scripts -q
bash scripts/check_generated.sh      # after committing
```

## Safety comes first

The safety guard may only make an answer more careful. A change that lets a battery, needle, medicine or chemical
reach the green or blue bin will not be merged, whatever it does for accuracy.
