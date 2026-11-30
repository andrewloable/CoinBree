# Phase 2 results

What the Phase 2 device check found with the owner's own PocketMoney library. Only counts of rows,
timings and "equal" or "not equal" are recorded here: no names, amounts, dates or account names.
Devices are named by kind only.

Recorded on 2026-11-29. The library stays in the git-ignored `data/` folder; for the phone run a
script copied it into the app's own Documents folder, and the test deleted it again at the end.

## Real library test

`test/importing/real_library_test.dart`, run on a Mac with `COINBREE_PMDB` set to the library:
passed. The file holds 15,324 PocketMoney transactions; the import made 14,056 rows, that is one
row fewer for each of the 1,268 transfer pairs. 23 accounts, 0 broken transfers, 0 amounts
rounded. Importing the same file again changed nothing.

The import summary on the phone listed one kind of row in "Left out or changed": 1 part that
belongs to no transaction. Nothing else was left out or changed.

## Balances

All 23 accounts: equal.

PocketMoney's own JSON export of the same library lists every account with its transactions and
their amounts. The second test in `real_library_test.dart` (run with `COINBREE_PM_EXPORT` set to
that export as well) sums each account's amounts from the export, apart from the importer's
mapping, and compares the sum with the balance CoinBree shows after the import: 23 equal, 0
differ, 0 missing. With the export's amounts summed with the wrong sign, the same test reported 13
accounts differing and failed, so the comparison can fail.

## Scrolling and search

Run on an iPhone by `integration_test/phase2_device_test.dart` (`flutter test
integration_test/phase2_device_test.dart -d <device>`), starting from no data. The iPhone is a
recent model, not a mid-range phone; the Android phone run is still to do.

| Step | Result |
|---|---|
| Preview of the library (the summary screen) | 725 to 795 ms over three runs |
| Import of 14,170 rows (accounts, categories and transactions) | 900 to 1,076 ms |
| Scrolling Transactions: 8 fast flings down, 8 back up | 865 frames; build median 0.8 ms, worst 7.6 ms; raster median 0.9 ms, worst 1.3 ms; 0 frames over 16.7 ms |
| Name chips in a new entry | 8 chips |
| Search by name for the top three chips | results shown 587, 503 and 499 ms after typing |

The search waits 300 ms after the last key before it runs, so about 200 to 290 ms of each search
time is the query and redraw. Scrolling stayed smooth: no frame missed the 60 Hz budget.

## Import twice

Choosing the same file again showed the summary with the button "Nothing to import", which is
shown only when no row would change. The Mac test above found the same (0 rows changed).

## Nothing personal in git

- `git ls-files data` prints nothing.
- `git status --short` shows no file from `data/`; `.gitignore` lists `/data/`.
- The device test prints counts and timings only, and reads the library from the app's own
  Documents folder, not from the repository.
