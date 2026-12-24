# Expenses Counter

A personal dashboard for credit card installments, recurring bills, bank balances and everyday spending.

The interface is in Brazilian Portuguese. The [live app](https://expenses-counter-pi.vercel.app) requires sign-in.

## Features

- **Installment tracking:** calculates paid and remaining installments, remaining balance, final month and status for each purchase.
- **Recurring expenses:** monthly costs are added to every month they apply to.
- **Multiple cards:** create, rename, archive and delete cards. Each card can have a closing and a due day, which suggest the month of a purchase's first installment. The dashboard shows how much is due on each card in the selected month.
- **Monthly view:** totals, charts and the items that make up each month, with filters by description, status, month and card.
- **Export:** copy a month's summary as text or as an image, download it as a PNG or share it.
- **Reversible changes:** purchases and recurring expenses can be disabled and re-enabled without being deleted.
- **Desktop and mobile layouts:** each screen size has its own interface, with drawers and cards on mobile.

## Meus gastos

Switch between **Cartões** (`/`), **Meus gastos** (`/gastos`) and **A receber** (`/receber`) on desktop or mobile. There is no bank connection.

- **Saldo estimado** starts at the latest manually reported balance, including zero or negative values. Only subsequent cash flows affect it. The balance remains current when browsing other months. After three calendar days the app suggests updating it.
- **Histórico de saldos** lets you correct or delete any observation. Each new observation closes the previous interval. Differences appear in the closing month with their sign and both timestamps. Entering a forgotten expense inside that interval explains part of the difference without changing today's balance. Entries marked as already included follow a balance whose time you correct. Earlier activity remains in the monthly history.
- Dates and times use São Paulo civil time. Use **Já estava no saldo que informei** to place an entry immediately before the latest observation that day. Otherwise the actual time determines the interval, with ties placed after the observation.
- **Contas a pagar** uses the same installment and recurring totals as Cartões. Only a payment changes cash. The payment date controls cash history and the invoice month controls the outstanding amount. Partial payments leave a remainder unless you explicitly settle a smaller final bill. Tap a payment to edit or delete it. **Após as contas do mês** also subtracts bills still open from earlier months, starting in the month of your first reported balance.
- **Salário**, next to **Após as contas do mês**, sets a monthly amount and the day it lands. The forecast adds it until the balance has it: you report a balance on that day or later, or record an income in the **Salário** category up to five days away. Later months add one salary each, just as they subtract each month's bills. It is stored in the Supabase account's own metadata, so it needs no migration.
- **Livre para gastar** subtracts everyday expenses from an optional limit. A limit applies from the month you set it until a later month sets another one. Invoice payments are listed separately and excluded from category totals and the limit. Unidentified outflows trigger a warning.

## A receber

Tracks what other people owe.

- **Dividir com alguém**, in the forms for expenses and card purchases, splits the amount in equal parts, by amount or by percentage. Leftover cents stay on your side. An expense and its split are saved in one transaction.
- The whole amount still leaves the account, or stays on the invoice. For an everyday expense, only your part counts toward categories and **Livre para gastar**.
- **Nova cobrança** records a debt that did not come from a registered expense.
- **Recebi** records full or partial payments as income linked to the debt. A split, an expense or a debt with a payment on record cannot be removed until that payment is deleted.

### Updating an existing deployment

Run the migrations that are still missing in the SQL Editor, in order and before merging the app change, because every page reads the new tables. After each one, run its version insert and then its verification query, which must return only true values.

| Migration | Version insert | Verification |
| --- | --- | --- |
| [account_ledger](supabase/migrations/20261221120000_account_ledger.sql) | [register](supabase/manual/register_account_ledger.sql) | [verify](supabase/manual/verify_account_ledger.sql) |
| [receivables](supabase/migrations/20261221190000_receivables.sql) | [register](supabase/manual/register_receivables.sql) | [verify](supabase/manual/verify_receivables.sql) |

Skip the version insert if the Supabase CLI already recorded it.

## iPhone and Mac apps

Native SwiftUI apps for iPhone and Mac live in [`ios`](ios). They talk to Supabase directly, with the same account and row level security as the site, so they do not depend on Vercel.

### iPhone

- **Tabs:** Meus gastos, Cartões and A receber, with the same forms, charts, filters, month export and card management as the site. Saving needs a connection; without one the app shows the last data it downloaded.
- **Widgets:** *Saldo e após as contas* and *A receber*. They show a summary the app saves after each update, with its time. Changes made on the site appear when the app opens or when iOS runs its background refresh.
- **Dynamic Island:** *Modo compras* adds up items while you shop and shows what is left of the month's limit. *Fatura vence hoje* starts at 9:00 on a card's due day while its bill is open. It needs a due day on the card, and paying there only records the payment.

### Mac

- **Window:** a sidebar with the three areas, each card's open bill and who owes you. *Meus gastos* starts with the path from today's balance to what is left after the bills. *Cartões* has a table that sorts by any column, with a details panel.
- **Menu bar:** the balance, the open bills and a quick expense, without opening the window. Closing the window leaves the app there; ⌘Q quits.
- **Fatura vence hoje:** a notification at 9:00 on a card's due day. It does not show the amount.
- Data is fetched when the app opens or comes to the front, when the Mac wakes and every 15 minutes.

### Trying a purchase

*Simular compra*, in the **+** menu on iPhone and in the sidebar on a Mac (⌘4), shows what a card purchase or subscription would change before it exists: the card's bill, the month's total and what is left after the bills, month by month, and the same amount in other installment counts. Nothing is saved or sent. *Comprei, registrar* opens the normal form already filled in.

The simulated item goes into a copy of the data in memory, and the usual calculations run on it ([`Simulation.swift`](ios/FinanceKit/Sources/FinanceCore/Simulation.swift)), so the result matches what the app would show after creating the record.

### Photos

An expense or card purchase can have photos, such as a store receipt, added in its form. On iPhone they come from the document scanner, the camera or the photo library; on a Mac, from a file, the Fotos app or by dragging.

- The apps need the [photos](supabase/migrations/20261223164403_photos.sql) migration. The site works with or without it.
- The files live only in a private Supabase Storage bucket, in a folder that only their owner can reach. The apps keep them in memory while in use and never write them to disk.
- Before uploading, each photo is reduced to 3 megapixels and loses its camera data, including the location.
- Deleting an expense or removing a photo deletes the file. The site does not show photos: deleting an expense there leaves the file, which the apps delete the next time they start.

The apps share the panels and forms in `ios/Common`. Screens that belong to one of them are in `ios/App` and `ios/Mac`.

### Shared rules

The calculations exist twice: in `src/lib` and in `ios/FinanceKit`. [`ios-fixtures.test.ts`](src/lib/ios-fixtures.test.ts) writes what the site calculates to JSON files that the Swift tests also check. After changing a rule on purpose, update both sides:

```bash
npm test -- -u
```

```bash
swift test --package-path ios/FinanceKit
```

### Installing on an iPhone

You need Xcode 27, an iPhone with iOS 27 and an Apple account added to Xcode.

1. Create the private settings, which git ignores, and fill in the values:

   ```bash
   cp ios/Config/Local.example.xcconfig ios/Config/Local.xcconfig
   ```

2. Open `ios/Despesas.xcodeproj`, choose the **Despesas** scheme and your iPhone, and run.
3. The first time, trust the developer on the iPhone in Ajustes › Geral › VPN e Gerenciamento de Dispositivo.

With a free Apple account the app stops opening after 7 days. Run it again from Xcode to renew it. Data and sign-in are kept.

### Installing on a Mac

You need macOS 26 and the same private settings. Choose the **Despesas Mac** scheme, build, and copy `Despesas.app` to Aplicativos. The app uses only entitlements that need no provisioning profile, so it should keep opening after 7 days even with a free account.

### Testing without real data

The **(teste local)** schemes only talk to a Supabase running on your computer, with the fictional account in [`supabase/seed.sql`](supabase/seed.sql). It needs Docker.

```bash
npx supabase start -x studio,realtime,imgproxy,edge-runtime,logflare,vector,supavisor,postgres-meta
```

Copy the publishable key it prints to `LOCAL_SUPABASE_PUBLISHABLE_KEY` in `Local.xcconfig`. The same key also turns on the tests that write to the local database:

```bash
LOCAL_SUPABASE_KEY=sb_publishable_... swift test --package-path ios/FinanceKit
```

## Technical highlights

- **Per-user data isolation:** every table uses PostgreSQL row level security, and the app uses only Supabase's publishable key, with no `service_role` key.
- **Money as integers:** amounts are stored in cents, which avoids floating point rounding errors.
- **Validated forms:** Server Actions validate form input with Zod before saving it.
- **Hardened auth redirects:** in production, redirect origins come from configuration and not from request headers. Password recovery uses Supabase's token hash flow.
- **Tested business logic:** Vitest covers installment calculations, analytics, sorting, export, URL handling and Server Actions.

## Tech stack

Next.js 16 · React 19 · TypeScript · Tailwind CSS · shadcn/ui · Recharts · Supabase (Auth, PostgreSQL and Storage) · Zod · Vitest · Vercel · SwiftUI · Swift Charts · WidgetKit · ActivityKit

## Running locally

You need Node.js and your own Supabase project.

1. Apply the SQL files in `supabase/migrations` to your project, in filename order.
2. Create your environment file and fill in the values:

   ```bash
   cp .env.example .env
   ```

   ```bash
   NEXT_PUBLIC_APP_URL=http://localhost:3000
   NEXT_PUBLIC_SUPABASE_URL=...
   NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=...
   ```

3. Install the dependencies and start the app at [http://localhost:3000](http://localhost:3000):

   ```bash
   npm install
   npm run dev
   ```

The app has no public sign-up screen, so create your first user in the Supabase dashboard.

| Command | Purpose |
| --- | --- |
| `npm run dev` | Start the development server |
| `npm test` | Run the tests |
| `npm run lint` | Run ESLint |
| `npm run build` | Build for production |

## Supabase Auth setup

The app signs users in with email and password only. Do not add a magic link fallback.

In the Supabase dashboard:

- Enable the Email auth provider.
- Set `Site URL` to the public app URL.
- Add `/auth/confirm` to the redirect URLs and, during the transition, `/auth/callback`.

Users originally created with a magic link do not need a database migration. They can select "Criar ou redefinir senha" on the login screen, receive the recovery email and set a password at `/auth/update-password`.

Configure the **Reset password** email template to use the PKCE token hash:

```html
<a href="{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=recovery&next=/auth/update-password">Criar ou redefinir senha</a>
```

## Deploying to Vercel

Set `NEXT_PUBLIC_APP_URL` (or `APP_URL`) to your public domain, which password recovery links require in production:

```bash
NEXT_PUBLIC_APP_URL=https://your-domain.vercel.app
```

Use the same domain in Supabase Auth for `Site URL` and the redirect URLs, including `https://your-domain.vercel.app/auth/confirm`. With a custom domain, use it in both places instead of the Vercel subdomain.
