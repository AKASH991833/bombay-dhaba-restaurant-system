# Testing

Backend logic was tested against the live Supabase project with 43 checks (all passing at last run): concurrent orders from 8 tables, per-table sessions and totals, idempotent retries, wrong table key rejected, cancel rules, staff call de-dupe, settle/receipt/rewards, sold-out blocking, booking collisions and cancel, PIN slow-down, direct table access blocked. Script: `tests_backend.py.txt` (needs the DB admin helper, kept private).
