# Bombay Dhaba & Restaurant: website + QR ordering system

**Live site:** https://akash991833.github.io/bombay-dhaba-restaurant-system/

Pages: [Home](https://akash991833.github.io/bombay-dhaba-restaurant-system/) · [Kitchen](https://akash991833.github.io/bombay-dhaba-restaurant-system/kitchen.html) (PIN) · [Owner panel](https://akash991833.github.io/bombay-dhaba-restaurant-system/admin.html) (PIN)

## What it does
- Public site: hero, menu with photo and half/full price, table booking, about, location, call button, dark/light mode.
- **QR table ordering**: every table has its own secret QR (`order.html?t=<table>&k=<token>`). Guests order, track status, call waiter/water/bill, see wifi card, check rewards, get an e-receipt.
- **Many tables at once**: each table has one open session; orders, bills and totals never mix across tables. Server prices every order (client prices are ignored), duplicate taps are idempotent, a table can place many orders into the same bill.
- **Kitchen display**: PIN login, New / Cooking / Ready columns with timers, waiter calls, table overview, bill and settle (cash / UPI / card, owner marks paid), sold-out toggle, sound on new order.
- **Pay at table + e-receipt** with PAID stamp, WhatsApp share.
- **Rewards**: 10 points per ₹100, 100 points = ₹50 off, by phone number.
- **Table booking**: 90-minute slots, smallest free table that fits, no double booking.
- **Owner panel**: dashboard, edit dishes/photos/half-full prices/sold-out, settings (wifi, UPI, hours), table QR generator with printable sheet (Table 1, 2, 3 ...), regenerate a table's QR, bookings, change PINs.

## Stack (all free)
Static HTML/CSS/JS on GitHub Pages. Supabase (free) Postgres with row level security; all data access is through RPC functions in `supabase/schema.sql` (tables are not readable directly).

## Honest limits
- **Menu, prices, wifi password and 12 dish photos are SAMPLE placeholders** (photos are AI generated). Replace them in the owner panel.
- No UPI ID is set yet; UPI payment is marked paid by staff manually (no payment gateway, so no fees).
- Supabase free projects pause after 7 days of no use. Open the site once a week or un-pause in the Supabase dashboard.
- Needs internet at the dhaba. Printing uses the browser print dialog.
- PIN guessing is slowed (1.2 s per wrong try) but there is no lockout.

## Tests
Checks were run against the live database: 8 tables ordering concurrently (24 orders), per-table totals, idempotency, wrong table key, settle, receipts, rewards, booking collisions. See `TESTING.md`.

## Setup
Run `supabase/schema.sql` then `supabase/seed.sql` in a new Supabase project, set URL and anon key in `js/config.js`, set the two PINs with `change_pin`/settings, push to GitHub Pages.
