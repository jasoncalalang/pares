# MealPal server

Proof-of-concept API between the MealPal PH app and Claude Managed Agents.
The app never holds an Anthropic credential; this server does.

## How a plan is built

1. `POST /v1/plans` with the person's numbers opens a planner session and answers
   `202` with the plan's id. The calorie target is computed in the app.
2. The planner agent picks dishes from the meal bank and calls the
   `submit_plan` tool. The server re-adds calories and prices from the bank
   (`PlanCheck`) and either accepts the week or sends the problems back.
   After three rejected weeks the plan fails.
3. The app polls `GET /v1/plans/{id}` until `status` is `ready` or `failed`.
   The server keeps no plan state: each read replays the session's events,
   answers any `submit_plan` call still waiting, and works out the status.
   The plan's id is the session id, and the request rides in the session's
   metadata, so any instance can answer and the service can scale to zero.
   The polling is what moves the plan along.
4. `POST /v1/plans/{id}/swaps` sends a swap into the same session and the plan
   builds again; a failed swap keeps the last week.

## Run it

```sh
# 1. Create or update the agent and its environment (from this directory's anthropic/)
cd anthropic
ant apply --dry-run -v agents/meal-planner.md environments/planner.yaml
ant apply agents/meal-planner.md environments/planner.yaml

# 2. Point the server at them and start it
export MEALPAL_AGENT_PLANNER_ID=$(jq -r '.resources["./agents/meal-planner.md"].id' claude-lock.json)
export MEALPAL_AGENT_ENVIRONMENT_ID=$(jq -r '.resources["./environments/planner.yaml"].id' claude-lock.json)
cd .. && ./gradlew quarkusDev
```

Credentials: the Anthropic SDK uses `ANTHROPIC_API_KEY` when it is set,
otherwise the profile from `ant auth login`.

When `MEALPAL_API_APP_KEY` is set, every call needs the header
`X-MealPal-Key` with that value, or it gets `401`. It keeps strangers from
spending the planner budget; it is not a user login (those are
[Accounts](#accounts), and planning needs none). The one route without it is
`/webhooks/anthropic`, which takes only events signed by Anthropic.

## Deploy to Cloud Run

`deploy/cloud-run.sh` builds the image with Cloud Build (from `Dockerfile`)
and deploys to `asia-southeast1`, scaling to zero with at most two
instances. The two keys live in Secret Manager; create them by hand first so
neither passes through the script or the shell history:

```sh
gcloud secrets create anthropic-api-key --data-file=-    # paste the key, then Ctrl-D
openssl rand -base64 32 | tr -d '\n' | gcloud secrets create mealpal-app-key --data-file=-

PROJECT=<project id> deploy/cloud-run.sh setup     # once
PROJECT=<project id> deploy/cloud-run.sh deploy    # every release
```

Two more secrets turn on real prices; without them the server runs on the
bank's estimates. See [Turn it on in the cloud](#turn-it-on-in-the-cloud).
Accounts need one of them, the database, and a sign-in service: see
[Accounts in the cloud](#accounts-in-the-cloud).

The agent and environment ids come from `anthropic/claude-lock.json`, so run
`ant apply` against the same workspace as the API key.

## API

The contract is `openapi.json` in this directory, OpenAPI 3.1, generated from
the annotations of `PlanResource` and `AccountResource` and the records they
return. `OpenApiContractTest`
fails when the served document and the checked-in file differ, so an API change
shows up in review as a diff to that file. When the change is meant, copy the
served one over:

```sh
./gradlew test --tests '*OpenApiContractTest'   # writes build/openapi.json on a mismatch
cp build/openapi.json openapi.json
```

The app's half is `test/plan/api_contract_test.dart`: every call `HttpPlanner`
and `HttpSavedWeeks` make must be in the contract, its bodies must carry the required fields and no
unknown ones, every refusal code listed must map to its own error, and the
enums must match. Dev and test serve the document at `/q/openapi` (and Swagger
UI at `/q/swagger-ui` under `quarkusDev`); production does not.

The version is in the path. An installed app keeps calling the version it was
built with, so a change an older app cannot read goes under `/v2` while `/v1`
keeps answering. Adding an optional field or a new call is not such a change.
A new error code is: the app maps each code it knows, and the contract test
fails until it maps the new one.

Every call needs `X-MealPal-Key` when the server has an app key (`401
{message}` otherwise).

| Call | Body | Answer |
| --- | --- | --- |
| `POST /v1/plans` | `{"targetKcal": 2087, "budgetPhp": 2000, "goal": "lose", "storeIds": ["palengke"]}` | `202` plan, `400 {problems}`, `503 {message}` |
| `GET /v1/plans/{id}` | | `200` plan, `404 {message}` |
| `POST /v1/plans/{id}/swaps` | `{"weekday": "tue", "slot": "lunch", "note": "something cheaper"}` | `202` plan, `400 {problems}`, `404 {message}`, `409 {message}` while building |
| `GET /v1/saved-weeks` | | `200 {weeks: [{planId, savedAt, request}]}`, the last saved first |
| `GET /v1/saved-weeks/{planId}` | | `200 {planId, savedAt, request, week}`, `404 {message}` |
| `PUT /v1/saved-weeks/{planId}` | | `200` the saved week, `404 {message}`, `409 {message}` when the plan has no finished week |
| `DELETE /v1/saved-weeks/{planId}` | | `204`, also when there was none |
| `DELETE /v1/account` | | `204` |

The last five also need `Authorization: Bearer <access token>` from Supabase
Auth. Without a good one they answer `401` with `WWW-Authenticate: Bearer`,
which is how an app tells a stale sign-in from a wrong app key. They answer
`503 {message}` when accounts are off or cannot be reached.

A plan is `{id, status: building | ready | failed, week, message}`. `week.days`
run Monday first; each meal carries the bank's name, image key, kcal and
kcal multiplied by its servings, its pricePhp (the scaled ingredient cost, rounded once), plus its `ingredients`:

```json
{"slot": "breakfast", "id": "tapsilog", "name": "Tapsilog: ...", "kcal": 840, "pricePhp": 127,
 "image": "tapsilog", "servings": 1.5,
 "ingredients": [{"id": "beef-tapa", "name": "Beef tapa cut", "kind": "meat", "unit": "g",
                  "qty": 225, "pricePhp": 101.25}]}
```

`qty` is the bank's quantity per serving times the servings, in `unit` (`g`,
`ml` or `pc`); `pricePhp` is `qty` times the ingredient's unit price. Both are
rounded to two decimals. `kind` is one of meat, poultry, fish, produce, fruit,
aromatics, grain, egg, legume, oil, condiment, spice, pantry.

The budget check uses the figure the app's grocery list shows: each
ingredient's cost over the whole week, rounded once per ingredient, then added.

The planner agent never sees ingredients: the bank it reads is still id,
slots, name, kcal and pricePhp. The server does the arithmetic from
`src/main/resources/meal-bank.json`, which holds an `ingredients` catalog and,
per meal, the quantity per serving of each ingredient. The bank holds 30
Filipino dishes. A meal's `pricePhp` and `kcal` are both computed from its
ingredients, and the bank refuses to load when either disagrees. Quantities are
estimates, and so are the unit prices, which a plan uses wherever the price
book has no checked price; the calories come from USDA data (below).

## Where the calories come from

Every ingredient names a USDA FoodData Central food (SR Legacy 2018-04 or
Foundation 2025-04-24). The owner chose USDA because FNRI's PhilFCT site blocks
automated access. Nothing is guessed: each kcal traces to a USDA food id.

Catalog entries keep `name`, `kind`, `unit` and `pricePhpPerUnit` and add:

| Field | Meaning |
| --- | --- |
| `kcalPer100g` | USDA energy for `usda.fdcId`, exactly as published |
| `gramsPerUnit` | grams in one `unit`: 1 for `g`; the weight of one piece for `pc` (a USDA portion); grams per ml for `ml` (portion grams / portion ml, 3 decimals half up) |
| `usda` | `{fdcId, description, match, note}`: the food's id, USDA's own description, `exact` or `closest`; a `closest` match must say in `note` what differs ("USDA has no longganisa; fresh pork sausage") |
| `portion` | required for `pc` and `ml`: `{label, grams}` for pc, `{label, grams, ml}` for ml; the label is one of USDA's portion labels for that food |
| `edible` | optional `{fraction, note}` when part of the bought amount is not eaten (bone-in chicken); `fraction` is above 0 and below 1 and `note` names the USDA figure it comes from. Left out when everything bought is eaten |

Quantities are per serving, raw or dry (rice 90 g is uncooked rice). Produce is
trimmed weight; meat and fish are as bought, with bone taken out through
`edible`. Cooking oil in a recipe counts as eaten.

A meal's kcal is

```
round_half_up( sum( qty * gramsPerUnit * edible.fraction * kcalPer100g / 100 ) )
```

computed with `BigDecimal`, so 436.5 is 437 and nothing drifts. A plan's kcal at
`servings` is still `round(kcal * servings)`. `MealBank` refuses a bank where an
ingredient lacks any of these fields or breaks their rules, or where a meal's
`kcal` is not what its ingredients add up to; the message names the meal or
ingredient. Per-serving bands catch amount typos (a test and the checker both
enforce them): breakfast 300-850, lunch and dinner 350-950, snack 80-450. Where
a USDA food is only the closest, the `note` says which way the figure is off;
saba, for one, is filed as a dessert banana and probably understates.

## Accounts

People can plan without an account. Signing in lets them keep a week and open
it again later, on any phone.

- **Signing in** is between the app and Supabase Auth: the app asks for a code
  by email, the person types it, and Auth hands the app an access token that
  lasts an hour. This server is not involved and never sees a code.
- **Checking** happens here. `AccessTokens` verifies each token against the
  public keys the sign-in service publishes, so a call costs no trip there.
- **Keeping** happens here too. `accounts.saved_weeks` holds, for each person
  and plan, what the plan was asked for (calorie target, budget, goal, stores)
  and a copy of its week. The server reads both from the plan itself, never
  from the app. Age, height and weight stay on the phone.
- **Deleting** an account removes the sign-in, its log and every saved week, in
  one statement. The planner sessions behind those weeks stay with Anthropic;
  they hold no name or email.

Accounts are on when `MEALPAL_ACCOUNTS_ISSUER` and `MEALPAL_DATABASE_URL` are
both set. With only the first the server refuses to start; without it the
account calls answer `503` and everything else works.

### Accounts on your own machine

No cloud project is needed: the Supabase CLI runs Postgres, Auth and a mailbox
that catches the emails, in Docker, from `supabase/config.jsonc`. From this
directory:

```sh
# 1. The database and the sign-in service; it applies supabase/migrations/.
#    It prints the publishable key the app needs.
npx supabase start

# 2. The server, with accounts on (and the planner's ids, as in Run it)
export MEALPAL_DATABASE_URL='jdbc:postgresql://127.0.0.1:54322/postgres?user=postgres&password=postgres'
export MEALPAL_ACCOUNTS_ISSUER=http://127.0.0.1:54321/auth/v1
./gradlew quarkusDev

# 3. The app, from the repository's root
flutter run --dart-define=MEALPAL_SERVER_URL=http://127.0.0.1:8090 \
  --dart-define=MEALPAL_AUTH_URL=http://127.0.0.1:54321/auth/v1 \
  --dart-define=MEALPAL_AUTH_KEY=<publishable key>
```

Codes arrive at <http://127.0.0.1:54324>. On a phone, use this computer's
address on your network in the app's two URLs, but leave
`MEALPAL_ACCOUNTS_ISSUER` as it is: it is what the tokens say, not where the
app finds the service. `npx supabase stop` keeps the data for next time, and
`npx supabase migration up` applies a migration that is new since then.

### Accounts in the cloud

After [Turn it on in the cloud](#turn-it-on-in-the-cloud), steps 1 and 2:

1. In the Supabase dashboard, under Authentication, set what
   `supabase/config.jsonc` sets locally: confirm emails on, an 8-digit code
   that lasts 600 seconds, and `supabase/templates/code.html` as both the
   "Confirm sign up" and the "Magic link" template. Switch off writing audit
   logs to the database.
2. Set up your own SMTP sender and an hourly cap. Supabase's own sender allows
   two emails an hour for the whole project. Decide on a CAPTCHA before the
   first release: an installed app that sends no CAPTCHA token cannot sign in
   once one is required.
3. Let the service read the database secret, then deploy with the issuer:

   ```sh
   PROJECT=<project id> deploy/cloud-run.sh setup
   PROJECT=<project id> ACCOUNTS_ISSUER=https://<project ref>.supabase.co/auth/v1 deploy/cloud-run.sh deploy
   ```

   Later releases keep the issuer the running service has, so the plain
   `deploy` leaves accounts on. `ACCOUNTS_ISSUER=off` turns them off.

A store release with accounts also needs a privacy policy link and, for Google
Play, a web page or address where someone who has removed the app can ask for
their account to be deleted.

## Prices

The meal bank's unit prices are placeholders. The price checker replaces them
with prices people actually see, in four parts:

1. **The weekly run.** `anthropic/deployments/price-check-weekly.yaml` is a
   scheduled Managed Agents deployment: Sundays 21:13 Asia/Manila, at most $5
   a run. It starts `anthropic/agents/price-checker.md` with an outcome (a
   starter rubric, to tune after the first runs) that lists every ingredient
   in the bank. The agent searches only the sites in its sandbox
   (`anthropic/environments/price-checker.yaml`) and writes `prices.json`,
   `sources.md` and `README.md` to the price book memory store. It records
   each price in the source's own amount (`per: {qty, unit}`); it does not
   work out recipes or meal costs.
2. **The checks.** `PriceIntake` reads `prices.json` and trusts none of it.
   A line is rejected unless it names a bank ingredient and a covered store,
   comes from an allowed site, is dated in the 14 days before the run, and
   converts into the bank's unit (weight to g, or to ml through the bank's
   density; volume to ml; a count to pc). Something counted in pieces needs a
   price per piece: the bank knows only the weight eaten of an ear of corn or a
   saba, not the weight a person pays for. A line that passes
   but moves more than 1.5 times from the last accepted price, or, for a first
   price, more than 3 times from the bank's estimate, is held for a person.
3. **The book.** `pricebook.runs` and `pricebook.observations` in Postgres
   (Supabase), from `supabase/migrations/`. Every line is kept with its status,
   reason and the agent's own words; `pricebook.current_prices` is each
   ingredient's latest accepted price per store. The schema is not `public`,
   so Supabase's Data API cannot reach it; the server connects as the owner.
4. **Using them.** When a run stops, Anthropic posts an event to
   `/webhooks/anthropic`. The server checks its signature, reads the
   `prices.json` that session wrote (every other session wrote none), checks it
   and records it, once. A plan is then priced when it is created: each
   ingredient at the picked store the app will list it under (`StoreMap`, from
   `stores.json`), and only from that store's own price. Where the book has
   none, the bank's estimate stands. The prices are kept in the session's
   metadata, so next week's run never changes a week already planned.

Without a database, or when it cannot be reached, plans use the bank's
estimates.

`PriceCheckerFilesTest` keeps the parts in step: the server's stores and
source sites (`mealpal.prices.*` in `application.properties`) must match the
agent's, every store must exist in the app's catalog, and the weekly run must
list exactly the bank's ingredients (when the bank changes, the failure prints
the lines to paste). The app's `test/stores/server_stores_parity_test.dart`
holds `stores.json` to the app's own grocery list for every choice of stores.

### Run it on your own machine

All of this works locally, with no Supabase project, no deploy and no paid
price run: the database in Docker, and price reports from a folder in place of
the agent's memory store. From this directory:

```sh
# 1. The database; it creates the tables on its first start
npx supabase start

# 2. A price report. The file's name is the run's, and a run is recorded once,
#    so give each new report a new name.
mkdir -p price-reports
cat > price-reports/try-1.json <<EOF
{"prices": [
  {"ingredientId": "rice", "store": "palengke", "pricePhp": 52, "per": {"qty": 1, "unit": "kg"},
   "source": "made up", "sourceUrl": "https://www.da.gov.ph/", "observedOn": "$(date +%F)"}
]}
EOF

# 3. The server, with the price book on (and the planner's ids, as in Run it)
export MEALPAL_DATABASE_URL='jdbc:postgresql://127.0.0.1:54322/postgres?user=postgres&password=postgres'
export MEALPAL_PRICES_REPORTS_DIR="$PWD/price-reports"
export MEALPAL_PRICES_WEBHOOK_KEY="whsec_$(printf 'only for this machine' | base64)"
./gradlew quarkusDev

# 4. In another terminal, with the same MEALPAL_PRICES_WEBHOOK_KEY
python3 -I tools/prices/collect_run.py try-1
```

New plans now use the prices it accepted. The planner itself still runs on
Claude Managed Agents, so building a plan needs Anthropic credentials; without
a server at all, the app plans from its sample bank.

To collect a real price checker run into a local server, leave
`MEALPAL_PRICES_REPORTS_DIR` out, set `MEALPAL_PRICES_MEMORY_STORE_ID` to the
store's id from `anthropic/claude-lock.json`, and pass the run's session id to
`collect_run.py`: Anthropic's webhook cannot reach your machine.

### Turn it on in the cloud

1. Create the tables in a Supabase project, from this directory. `db push`
   goes to a local database unless it is told otherwise:

   ```sh
   supabase db push --remote=<project ref>
   ```

   Supabase pauses a free project after about a week with little activity.
   Plans then fall back to the estimates, and a run that finishes meanwhile is
   not recorded. A paid plan does not pause.

2. Store the database's JDBC URL as a secret. Take the host from the
   dashboard's Connect dialog, **Session pooler** (port 5432): Cloud Run needs
   IPv4, which the direct connection has only as a paid add-on. Percent-encode
   any `&`, `%`, `+`, `#` or `$` in the password.

   ```sh
   # paste, then Ctrl-D:
   # jdbc:postgresql://<pooler host>:5432/postgres?user=postgres.<project ref>&password=<password>&sslmode=require
   tr -d '\n' | gcloud secrets create mealpal-db-url --data-file=-
   ```

3. Create the price checker, its store and its schedule, and update the
   planner, from `anthropic/`. This starts the weekly runs, which cost money:

   ```sh
   ant apply --dry-run -v agents environments memory_stores deployments
   ant apply agents environments memory_stores deployments
   ```

   Commit the `claude-lock.json` it updates: the deploy script reads the
   store's id from it.

4. In the Console, under Manage, Webhooks, add
   `https://<service url>/webhooks/anthropic` for `session.status_idled` and
   `session.status_terminated`. The signing key is shown once:

   ```sh
   tr -d '\n' | gcloud secrets create anthropic-webhook-key --data-file=-   # paste it, then Ctrl-D
   ```

5. Run `deploy/cloud-run.sh setup` again, so the service may read the new
   secrets, then `deploy/cloud-run.sh deploy`. Do this soon after step 4: the
   webhook answers `503` until the key is deployed, and Anthropic turns off an
   endpoint that keeps failing.

### Look after it

Each run logs how many lines it accepted, held and rejected. Held lines wait
for a person. Look at them, then accept the ones that are right:

```sql
select id, ingredient_id, store_id, unit_price_php, reason, source_url
from pricebook.observations where status = 'held' order by id desc;

update pricebook.observations set status = 'accepted' where status = 'held' and id = <id>;
```

Anthropic tries an event three times, then drops it. If a run is missing from
`pricebook.runs`, the last prices stay in use and next Sunday's run replaces
them. To collect it sooner, open its session in the Console. If it is waiting
for someone to allow a tool call (the server logs a warning when it had
prices already), allow or deny the call and it goes on. If it has finished,
collect it by hand with the webhook's signing key:

```sh
read -rs MEALPAL_PRICES_WEBHOOK_KEY && export MEALPAL_PRICES_WEBHOOK_KEY   # paste the key, then Enter
python3 -I tools/prices/collect_run.py <session id> https://<service url>
```

## USDA tools

`tools/usda/` looks foods up and checks a bank against the USDA data. Run
`tools/usda/fetch.sh` once to download the data (it goes in the gitignored
`tools/usda/data/`), then:

```sh
python3 -I tools/usda/usda.py search chicken breast raw
python3 -I tools/usda/usda.py show 171077
python3 -I tools/usda/check_bank.py src/main/resources/meal-bank.json
```

`check_bank.py` prints one `PROBLEM` line per fault and ends with `OK` or
`FAIL`. See `tools/usda/README.md`.

## Tests

`./gradlew test` (use `./gradlew cleanTest test` to rerun cached results). No Docker needed: the HTTP tests mock the agent gateway.

`./gradlew postgresTest` runs the tests tagged `postgres` (the price book's
store and the saved weeks') against a real Postgres. Point `MEALPAL_TEST_DATABASE_URL` at one the
tests may create and drop databases in; each test class builds its own from
`supabase/migrations/`. The one `npx supabase start` runs will do, and what
you keep in it is not touched:

```sh
MEALPAL_TEST_DATABASE_URL='jdbc:postgresql://127.0.0.1:54322/postgres?user=postgres&password=postgres' ./gradlew postgresTest
```

CI runs both, with Postgres 17 as Supabase runs.
