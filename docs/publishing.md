# Publishing TinyRV32 to GitHub

These steps assume you have a GitHub account and `git` installed. Replace `<your-username>` with your GitHub user name.

## 1. Check the project locally first

```bash
cd TinyRV32
make test            # must end with: ALL 7 TESTBENCHES PASSED
```

## 2. Put your name in the license

Open `LICENSE` and replace `TinyRV32 contributors` with your name (or keep it as is).

## 3. Create the repository

On GitHub: **New repository** -> name it `TinyRV32` -> leave it empty (do **not** add a README, .gitignore or license there; the project already has them) -> **Create repository**.

## 4. Push

```bash
cd TinyRV32
git init -b main
git add .
git status                      # build/ and *.vvp must NOT appear (they are in .gitignore)
git commit -m "Initial commit: TinyRV32 single-cycle RV32I-subset CPU"
git remote add origin https://github.com/<your-username>/TinyRV32.git
git push -u origin main
```

(With SSH: `git remote add origin git@github.com:<your-username>/TinyRV32.git`.)

## 5. Confirm that CI runs

Open the repository's **Actions** tab. The `CI` workflow starts automatically on the push and has three jobs:

| Job | What it does | Fails when |
|---|---|---|
| `test` | installs Icarus Verilog, `make compile`, `make test` | any testbench fails, crashes, warns, or runs zero checks, or the RTL does not compile cleanly |
| `lint` | installs Verilator, `make lint` | Verilator `-Wall` reports anything on the RTL |
| `programs` | installs RISC-V binutils, `make check-programs` | `programs/*.hex` no longer match `programs/src/*.S` |

The workflow was written and its commands were run locally, but it has not been run on GitHub's servers by the author of this repository. If the first run is red, open the failing step's log; the commands are the same ones you can run locally.

## 6. Optional: add a status badge to the README

Add this line under the title in `README.md` (after replacing `<your-username>`):

```markdown
[![CI](https://github.com/<your-username>/TinyRV32/actions/workflows/ci.yml/badge.svg)](https://github.com/<your-username>/TinyRV32/actions/workflows/ci.yml)
```

## 7. Optional: make it look good as a portfolio piece

* Add a repository description and topics (`risc-v`, `systemverilog`, `cpu`, `computer-architecture`, `icarus-verilog`).
* Pin the repository on your profile.
* Keep the claims accurate: it is an RV32I **subset**, single-cycle, simulation-verified. The README already says so.
