This is a [Next.js](https://nextjs.org) project bootstrapped with [`create-next-app`](https://nextjs.org/docs/app/api-reference/cli/create-next-app).

## Getting Started

First, run the development server:

```bash
pnpm install
pnpm dev
```

Open [http://localhost:3000](http://localhost:3000) with your browser to see the result.

You can start editing the page by modifying `app/page.tsx`. The page auto-updates as you edit the file.

This project uses [`next/font`](https://nextjs.org/docs/app/building-your-application/optimizing/fonts) to automatically optimize and load [Geist](https://vercel.com/font), a new font family for Vercel.

## Learn More

To learn more about Next.js, take a look at the following resources:

- [Next.js Documentation](https://nextjs.org/docs) - learn about Next.js features and API.
- [Learn Next.js](https://nextjs.org/learn) - an interactive Next.js tutorial.

You can check out [the Next.js GitHub repository](https://github.com/vercel/next.js) - your feedback and contributions are welcome!

## Deploy on Vercel

The easiest way to deploy your Next.js app is to use the [Vercel Platform](https://vercel.com/new?utm_medium=default-template&filter=next.js&utm_source=create-next-app&utm_campaign=create-next-app-readme) from the creators of Next.js.

Check out our [Next.js deployment documentation](https://nextjs.org/docs/app/building-your-application/deploying) for more details.

## End-to-end tests (Playwright, against the Vercel preview)

`e2e/` holds browser tests of the admin app. They run in GitHub Actions (`.github/workflows/e2e-preview.yml`) on every successful Vercel **preview** deployment, against that preview URL, and post an `E2E (preview)` status on the commit. They cover: admin login (and a wrong password / unauthenticated API), booking an athlete into a class and cancelling, check-in, and approving a payment.

If any secret below is missing, the workflow **skips** (green, with a notice) and `pnpm test:e2e` reports one skipped test. It never fails because of missing setup.

### Important: previews use the app's real Supabase project
A preview deployment normally has the same `NEXT_PUBLIC_SUPABASE_*` / `SUPABASE_SERVICE_ROLE_KEY` as production. The tests therefore run against **real data**, limited to one dedicated test gym. Safety rails: the gym slug must start with `e2e`, the athlete's name must start with `E2E`, and the admin must belong to that gym, otherwise the suite refuses to run. Every test deletes what it created (bookings) or puts it back (the payment returns to `pending` and the athlete's plan fields are restored). Never point these secrets at a real gym. Previews have no gym sub-domain, so the tests open `/<slug>/dashboard/...` directly instead of `<slug>.getwodus.com`.

### Repository secrets (Settings > Secrets and variables > Actions)

| Secret | Value |
|---|---|
| `VERCEL_AUTOMATION_BYPASS_SECRET` | Vercel project > Settings > Deployment Protection > "Protection Bypass for Automation". Sent as the `x-vercel-protection-bypass` header |
| `E2E_ADMIN_EMAIL` / `E2E_ADMIN_PASSWORD` | Login of the test gym's admin |
| `E2E_GYM_SLUG` | Slug of the test gym, must start with `e2e` (for example `e2e-test-gym`) |
| `E2E_ATHLETE_NAME` | Exact full name of the test athlete, must start with `E2E` (for example `E2E Athlete`) |
| `E2E_SUPABASE_URL` / `E2E_SUPABASE_ANON_KEY` | Same as `NEXT_PUBLIC_SUPABASE_URL` / `NEXT_PUBLIC_SUPABASE_ANON_KEY` of the preview. Used to find the test data, verify results and clean up, signed in as the E2E admin (so Row Level Security applies) |

The preview URL comes from the deployment event; for a manual run use Actions > "E2E (Vercel preview)" > Run workflow and give the URL.

### Test data to create once in the test gym
1. A gym with slug `e2e...`, active, on a paid plan or a trial that has not ended (an ended trial locks staff writes, including approving payments).
2. An **admin** user of that gym (role `admin`, email confirmed).
3. A **member** with the exact name in `E2E_ATHLETE_NAME`, an **active plan** (solvent, renew date in the future) and no booking in the class used by the tests.
4. At least one **class in the next 7 days** (more than 1 hour ahead, not cancelled, with a free seat). A weekly repeating class is enough. Use a class type nobody real uses; the tests book and remove the athlete there.
5. One **pending payment** for that member with method exactly `E2E test`. The payment test approves it and then sets it back to `pending`, so one payment is enough for every run. (Create it from the athlete's profile or with SQL.)

### Running locally
```bash
pnpm exec playwright install chromium
E2E_BASE_URL=https://<preview>.vercel.app VERCEL_AUTOMATION_BYPASS_SECRET=... E2E_ADMIN_EMAIL=... E2E_ADMIN_PASSWORD=... \
E2E_GYM_SLUG=e2e-test-gym E2E_ATHLETE_NAME="E2E Athlete" E2E_SUPABASE_URL=... E2E_SUPABASE_ANON_KEY=... \
pnpm test:e2e            # or: pnpm exec playwright test --list
```

### Test hooks in the app
The tests use a few `data-testid` attributes (attendance class list and roster rows, Add athlete, confirm dialog button, payment Review / Approve). They change no behaviour. The language is forced to English with `localStorage.language = 'en'`.

### Security note
`deployment_status` workflows run with the repository secrets and execute the code of the deployed commit. That is fine while only trusted people can push branches to this repo; do not enable Vercel previews for forks.
