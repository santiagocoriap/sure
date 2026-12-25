# Analytics and trips

The Analytics page (`/analytics`) answers "how do I use my money". Reports keeps
the period statement, and the dashboard keeps today's position. A figure that one of those
already owns is linked, not rebuilt.

## Architecture

```text
AnalyticsController          reads filters, picks a view, renders
  Analytics::Filters         period, currency, accounts, categories, tags; fair comparison period
  Analytics::Dataset         the one SQL query: reportable entries, converted at their own date
  Analytics::<View>          turns rows into figures and chart data; no SQL on entries
  AnalyticsHelper            chart tags, amounts, drill-down links
  UI::ChartCard              title with its explanation, legend, table for screen readers
  analytics_chart_controller one Stimulus controller; renderers in utils/analytics_charts.js
```

Every chart on a page reads the same `Dataset` rows, so two charts cannot disagree.
Eligibility comes from `IncomeStatement::ScopedTransactionsQuery`: the page, the dashboard
and Reports always count the same transactions.

## Calculation rules

| Rule | Where it holds |
| --- | --- |
| Internal transfers and card payments are never income or spending | `reportable_conditions_sql` |
| A card purchase counts when it is charged; paying the card does not count again | `kind = cc_payment` is left out |
| A running period is compared with the same number of days before | `Filters#comparison` |
| A foreign amount uses the rate of its own date | `ExchangeRate.rate_sql(on: ae.date)` |
| An amount without a rate is left out and named, never counted as 0 or 1:1 | `Dataset#missing_currencies` |
| No previous figure gives "no comparison", not 0% or infinity | `Analytics.change` |
| Days and months before the first transaction are not counted as zero | `Dataset#first_date`, `#days` |
| Money moved into own investments follows the family's preference | `investment_contributions_as_spending` |
| A forecast is dashed, labelled, and needs 5 days of data | `Analytics::Overview#pace` |
| Savings rate needs income above zero | `Analytics::Overview#savings_rate` |

## Feature matrix

Phases: 1 engine and core views, 2 descriptive, 3 intelligence, 4 decision tools,
5 enrichment. Size: S under half a day, M about a day, L more. No row in phases 1 to 3
needs a schema change unless "DB" says so. "Built" rows are covered by
`test/models/analytics/`.

| Visualization | Purpose | Data | DB | Method | Frontend | Size | Depends on | Phase | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| KPI tiles | Position at a glance | entries, balances | – | sums, fair comparison | tile + sparkline | S | Dataset | 1 | Built |
| Spending pace | Am I ahead of last period? | entries | – | cumulative sum, run rate | lines | S | Dataset | 1 | Built |
| Cash flow by month | Income against spending | entries | – | monthly sums | paired bars | S | Dataset | 1 | Built |
| Money bridge | Income to what is left | entries | – | ranked categories + other | waterfall | M | Dataset | 1 | Built |
| Biggest changes | What moved | entries | – | category difference | diverging bars | S | comparison | 1 | Built |
| Category trend | Mix over time | entries | – | monthly sum, top 6 + other | stacked bars | M | Dataset | 1 | Built |
| Category table | Exact figures | entries | – | sum, share, change | table, drill-down | S | Dataset | 1 | Built |
| Merchant ranking | Where money goes | entry names | – | normalized name | bar list | S | Dataset | 1 | Built |
| Purchase sizes | Many small or few big | entries | – | quantile-free buckets | histogram | S | Dataset | 2 | Built |
| Spending calendar | Daily rhythm | entries | – | daily sum, quantile colour | heatmap | M | Dataset | 1 | Built |
| Weekday average | Costly days | entries | – | sum / number of such days | bars | S | Dataset | 1 | Built |
| Day of month | When the month is heavy | entries | – | sum / months with that day | bars | S | Dataset | 1 | Built |
| No-spend days | Habit | entries | – | count, longest run | tiles | S | Dataset | 2 | Built |
| Unusual purchases | Catch errors and fraud | entries | – | median + 3 MAD in category | list | M | 5 samples | 3 | Built |
| Card commitments | Future already spent | card charges | – | unpaid statements by month | stacked bars | M | PaymentAllocation | 2 | Built |
| Account mix | How I pay | entries | – | sum by account | bar list | S | Dataset | 2 | Built |
| Peso and dollar index | Real growth of spending | rates | – | monthly sum, base 100 | lines | M | rates | 2 | Built |
| Data quality | Can I trust this page? | all | – | counts of open problems | checklist | M | – | 1 | Built |
| Trip analytics | Cost of a trip | tag | `trips`, `trip_items` | tag, dates, budget | page | L | tags | 2 | Built |
| Budget burn-down | Budget use | budgets | – | exists | Budgets page | – | – | – | Exists |
| Net worth, investments | Wealth | balances | – | exists | Reports, dashboard | – | – | – | Exists |
| Money flow (Sankey) | Income to categories | entries | – | exists | dashboard | – | – | – | Exists |
| Subscriptions | Recurring cost, price rises | recurring series | – | exists | Bills | – | preview | – | Exists |
| Essential or optional | How low can I go? | category need | `categories.need` | user label | stacked bar | M | labels | 2 | Next |
| Fixed or variable | Floor of a month | recurring matches | – | matched occurrence | stacked bar | M | Bills data | 2 | Next |
| Period comparison | Any A against any B | entries | – | second filter | side by side | M | Filters | 2 | Next |
| Cash forecast | Will I run out? | balances, bills, cards | – | balance + known events | fan line | L | Bills data | 3 | Next |
| Inflation adjusted | Real pesos | price index | `price_indices` | deflate by month | toggle | M | index source | 3 | Next |
| What-if | Test a decision | Dataset | – | change inputs | sliders | L | forecast | 4 | Later |
| Opportunity cost | Spend or invest | return series | – | compound | calculator | M | – | 4 | Later |
| Map | Where I spend | places | `entries.latitude`… | geocode | map | L | no source | 5 | Blocked: no place data |
| Receipts, items | Price per item | receipts | `receipt_items` | OCR | table | L | documents | 5 | Later |

## Trips

A trip owns one tag. Tagging a transaction puts it on the trip, so the transactions list,
rules, MCP and the trip page use one mechanism. `Trip::Report` counts tagged entries:

- One-time expenses count (they are left out of budgets, but a trip is what it cost).
- Internal transfers and card payments never count.
- Card installments dated after today are "still to pay", apart from "spent".
- Refunds reduce the cost of the trip.
- Deleting the tag keeps the trip; choose another tag to bring its figures back.

## Add a chart

1. Add a method on the view class that returns plain data from `Dataset` rows.
2. Test it, including an empty period and a missing exchange rate.
3. Render it in a `UI::ChartCard`; its `hint` is the explanation shown on the title.
4. Reuse a renderer in `utils/analytics_charts.js` before writing one.
