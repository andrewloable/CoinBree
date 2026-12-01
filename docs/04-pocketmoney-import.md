# Importing from PocketMoney

Status: **locked for MVP 1 on 2026-11-28.** This document describes the PocketMoney library
format and how CoinBree will import it. Nothing here is built yet.

Real libraries are personal data. Keep your own in `data/`, which is git-ignored. Never commit
one, use one in an automated test, or show one in a screenshot.

## The two files

| File | What it is | Used for import? |
|---|---|---|
| `PocketMoneyDB.pmdb` | A plain SQLite 3 database. Holds everything, with stable IDs. | **Yes.** |
| `PocketMoneyDB.json` | PocketMoney's JSON export: a list of accounts, each with its transactions. | No. It has no IDs, no account types or currencies, and does not say which two transactions form a transfer. |

## Structure of the `.pmdb` database

Described as of library version 1.0.1. It has 46 tables. Tables prefixed `IC` hold finance data,
tables prefixed `LA` hold app and sync bookkeeping. Every `IC` table has `sqlID` (integer key),
`ID` (text, the real identity) and `lastModificationDate`. Rows refer to each other by `ID`.

Only five tables matter to CoinBree:

| Table | Columns CoinBree reads | Meaning |
|---|---|---|
| `ICCurrency` | `ID`, `code`, `fractionDigits`, `changeRate` | One row per currency. `changeRate` is a rate typed in by the user, relative to the main currency. |
| `ICAccount` | `ID`, `name`, `type`, `currency`, `includedInTotal`, `hidden`, `number`, `index` | `type` is a text code such as `ICAccountType.CashAccount`. `currency` is an `ICCurrency.ID`. |
| `ICCategory` | `ID`, `name`, `parent`, `color`, `index` | `parent` is another category's `ID`, or a fixed placeholder value for top-level categories. `color` is four decimals: red, green, blue, alpha. |
| `ICTransaction` | `ID`, `account`, `date`, `name`, `index`, `useSumOfSplits`, `amount` | `date` is a calendar date, `YYYY-MM-DD`. The amount is normally **not** here (see below). |
| `ICTransactionSplit` | `ID`, `transaction`, `amount`, `category`, `linkedSplit` | The amount lives here, as signed decimal text. Negative is money out, positive is money in. |

How the pieces fit:

- **A transaction's amount is the sum of its splits** when `useSumOfSplits` is 1, which is the
  normal case; `ICTransaction.amount` is then empty. An ordinary transaction has one split.
- **A transfer is two transactions**, one in each account, whose splits point at each other
  through `linkedSplit`.
- **Deleted rows** are remembered in `LADeletedID` (the deleted `ID` and a date). Together with
  `lastModificationDate` on every row, this is how PocketMoney's own sync works: latest change
  wins, deletions are kept as markers. CoinBree's sync uses the same idea.

The other tables cover features CoinBree does not have: budgets, scheduled transactions, bank
statements, invoices, clients, securities, taxes, loans, reports and saved filters.

## Import mapping

The import reads the `.pmdb` file read-only and writes CoinBree rows.

| PocketMoney | CoinBree | Rule |
|---|---|---|
| `ICCurrency.changeRate` | `currency.rate` | Not imported in the MVP, which has no rates. From version 1: kept as typed, and the currency with rate 1 becomes the main currency. The direction is the same as CoinBree's: main-currency units per one unit of the currency (checked by the owner on their own library, 2026-12-01). |
| `ICAccount.ID` | `account.id` | Reused as is. |
| `ICAccount.name` | `account.name` | |
| `ICAccount.type` | `account.type` | `CashAccount` to cash, `CheckingAccount` to bank, `SavingsAccount` to savings, `AssetsAccount` to asset, credit card types to card, anything else to other. |
| `ICAccount.currency` | `account.currency` | The `code` of the `ICCurrency` row it points at. |
| `ICAccount.includedInTotal` | `account.in_total` | |
| `ICAccount.hidden` | `account.archived` | |
| `ICAccount.number` | `account.note` | |
| `ICAccount.index` | `account.sort` | |
| (none) | `account.opening_balance_minor` | 0. PocketMoney records an opening balance as an ordinary transaction. |
| `ICCategory.ID`, `name`, `index` | `category.id`, `name`, `sort` | A category with a parent is imported as one level, named `Parent: Child`. If a category with the same name already exists in CoinBree (ignoring case), that one is used and no new row is made. |
| `ICCategory.color` | `category.colour` | The four decimals become a hex colour. |
| `ICTransaction.ID` | `txn.id` | Reused as is. For a transfer, the ID of the money-out side. |
| `ICTransaction.name` | `txn.name` | |
| `ICTransaction.date` | `txn.date` | Copied unchanged. |
| `ICTransaction.account` | `txn.account_id` | |
| `ICTransactionSplit.amount` | `txn.amount_minor` and `txn.kind` | Negative is an expense, positive is an income, zero is an expense of zero. The text is converted to minor units as decimal text, never through floating point, using the standard number of decimals of the account's currency. An amount with more decimals than that is rounded half up and counted in the summary. |
| `ICTransactionSplit.category` | `txn.category_id` | Empty stays empty. |
| `ICTransactionSplit.linkedSplit` | `txn.kind = transfer`, `txn.to_account_id`, `txn.to_amount_minor` | The two linked transactions become one transfer row: from the account of the negative side to the account of the positive side. `amount_minor` is the negative side's amount and `to_amount_minor` the positive side's, each in its own account's currency. |

| `lastModificationDate` (any table) | the row's `hlc` | The date, read as UTC, in the same units as any other `hlc`. A row with no date gets 0. For a transfer, the later of its two sides. |
| `LADeletedID` | `deleted = 1` | A row imported earlier whose `ID` now appears here is marked deleted, with the deletion date as its `hlc`. |

Order within a day is kept: `created_at` is assigned so that transactions sort as PocketMoney
showed them (by `index`, then `sqlID`).

Not imported: cleared and reconciled status, cheque numbers, value dates, comments, payees, GPS
positions, attachments, tax fields, reports, saved filters, and every table not listed above.

## Import rules

- **Importing twice changes nothing.** IDs and `hlc` values both come from the file, so the same
  file always produces the same rows.
- **Importing a newer copy of the same library updates it.** Rows added in PocketMoney since the
  last import are added, rows changed there since are updated, and rows deleted there are
  deleted. This lets PocketMoney and CoinBree run side by side while moving over.
- **The later change wins, as in sync.** A row edited in CoinBree after it was last changed in
  PocketMoney keeps the CoinBree edit.
- **Importing on two devices is safe.** Both normally produce identical rows, and sync treats
  them as one. Where they differ, because one device already had a category of the same name
  and the other did not, the merge rule's content comparison picks the same version on both.
- **One database transaction.** The import either finishes completely or changes nothing.
- **The file is checked first.** If a table or column the importer needs is missing, it stops
  with a clear message before changing anything.
- **Unknown or damaged rows are skipped and counted**, and the count is shown at the end. One
  example is a split whose transaction no longer exists.
- **A transaction that does not use its splits** (`useSumOfSplits` is 0) takes the amount stored
  on the transaction itself.
- **A transaction with more than one split** is imported as one transaction per split, each
  with the transaction's name. This keeps every amount and category.
- **A linked pair in two different currencies** is still one transfer, carrying both amounts.
- **A linked pair that is broken** (the partner is missing, or both sides have the same sign) is
  imported as two ordinary transactions and counted in the summary.
- **Synced in bulk.** On a linked device the import writes its operations to the sync log in
  batches of up to 500 per log entry, so a large history is a few dozen entries, not thousands.
  On a device that is not linked yet, nothing is written; the snapshot made when it is first
  linked carries the imported rows.

## Tests

| Test | Input | Expected |
|---|---|---|
| Small built-in file | A tiny `.pmdb` made by the test itself with invented data: two currencies, a category with a parent, a transfer pair, a transfer pair across currencies, a broken transfer pair, a category whose name already exists, a transaction with two splits, an uncategorised transaction, a zero amount, an orphan split | Every row maps as the table above says; the orphan is counted as skipped. |
| Amount conversion | `-250`, `1234.5`, `0`, `-0.05`, `19.99` | 25000, 123450, 0, 5, 1999 minor units, with the right direction. |
| Wrong file | A SQLite file without the PocketMoney tables | The import stops with a message and changes nothing. |
| Import twice | The same file imported again | No row changes. |
| Import after an edit | Import, edit one transaction, import again | The edit is still there. |
| Import a newer copy | Import, then import a copy of the file with one row added, one changed (later `lastModificationDate`) and one deleted (listed in `LADeletedID`) | The added row appears, the changed row is updated, the deleted row is gone. |
| Too many decimals | `1.005` in a two-decimal currency | 101 minor units, counted in the summary as rounded. |
| Real library (optional) | The path in the `COINBREE_PMDB` environment variable. Skipped with a message when it is not set. | Transaction count equals the PocketMoney count minus one per transfer pair. Every account's balance equals the sum of its PocketMoney splits. |
