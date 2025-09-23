# Contributing


Thanks for your interest in improving **robust-ewma-ad-f90**!


## Development setup
- Requirements: `gfortran >= 9`, `cmake >= 3.18`.
- Build: `cmake -S . -B build && cmake --build build`.
- Tests: `ctest --test-dir build`.


## Code style
- Use **Fortran 2008**, `implicit none`, explicit kinds (`real64`).
- Prefer pure/procedures where appropriate; keep interfaces minimal.
- Add **inline comments** explaining numerics and edge cases.


## Pull requests
- Include a short description and motivation.
- Add/adjust tests for new behavior.
- Update README if the API or CLI changes.


## Commit messages
- Imperative mood: e.g., "Add Huber clipping to scale update".
- Reference issues when applicable.


## Reporting bugs
Open an issue with a minimal reproducible example and compiler info.
