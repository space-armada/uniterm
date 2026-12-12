# A failed move aside past the read bound loses a carried host

**Status:** open
**Validation:** traced, not reproduced, on 2026-12-11
**Estimate:** small to medium. One of two rules in the HSTS file's save path, after a design call

## Observed

Traced in `HSTSFile.update`, not run. A file past the 4 MiB read bound that must go aside, such as one with no version,
meets a save that records host A. The move aside fails, for example on a permissions error in the folder. The save
writes nothing and carries A. The list in memory still holds A.

The next save records host B. Its move aside succeeds, and it writes a fresh file that holds only B. A was dropped
from what the save carried. When that save lands, the list in memory becomes what the file holds, plus the changes
still on their way, so A leaves the list at once. A returns only at its next header.

## Cause

A save carries a failed change only while the file is still in the state the failed save saw. See `HSTSFile.Pending`.
A file past the bound has no remembered state: `read` returns nil for it, and nil never matches. So the failed save
records nil as the state it saw, and the next save forgives everything carried, even though nobody else wrote the
file in between.

## Repro

1. Write a file past the read bound with no `version`, in a folder whose permissions refuse the move aside.
2. Record host A, and wait for the save.
3. Restore the folder's permissions. Record host B, and wait for the save.
   Expected: the fresh file holds A and B, and both stay in use. Actual: it holds only B, and A leaves the list.

## Fix

Two options. They differ in what counts as proof that nobody else wrote:

- Remember a state for a file past the bound, its identity and size, so a carried change lands when the next save
  finds the same file. This keeps the one rule every save follows.
- Keep carried changes across a successful move aside. The fresh file has no other writer's entries to protect, so a
  carried change cannot overwrite one.

Found on 2026-12-11, in the final review of the UTERM-072 work.
