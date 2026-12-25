# Retail Marketing Impact Analysis

## Project Overview

A grocery retailer launched 30 targeted marketing campaigns, offering promotional incentives and coupons to selected households.The dataset covers 711 days of customer purchasing activity and contains over 2.5 million transaction records, along with product information, household demographics, campaign assignments, and coupon redemptions.

Targeted households spent far more than the rest, but the campaigns were sent mostly to customers who were already the most active. The goal is to separate what the campaigns changed from who received them, and to answer three questions:

1. Effect: did the campaigns increase household spending?
2. Profitability: did the additional sales cover the cost of the campaigns?
3. Coupons: did they attract new buyers or reward existing ones?

The analysis is supported by a multi-layer data warehouse built with DuckDB and SQL, an automated Python pipeline, and quasi-experimental methods for estimating campaign impact: difference-in-differences, matching, and placebo tests.

## Key Findings

**1. Targeted and non-targeted households were not comparable.**
Before the first campaign, targeted households had already spent **4.4 times as much** as
the others (median $778 vs. $179). Campaigns were sent mostly to the best customers.



**2. No detectable increase in sales.**
With matched controls, the estimated effect is **+$0.01 per household per day**
(95% CI: -$0.31 to $0.33). The naive comparison shows +$7.92, which mostly reflects
who was targeted.

**3. No campaign type is clearly better.**
Estimates range from -$0.12 (type A) to +$0.40 (type C), but every confidence interval
includes zero, so the types cannot be ranked.

**4. The naive uplift is not robust, and one alternative method failed its check.**
All three difference-in-differences estimates fall between -$0.18 and +$0.01. The version
without matching failed the placebo test (7 of 30 campaigns), so its negative result
is not interpreted as harm.

**5. Coupons mostly reached existing buyers.**

85% of redemptions came from households that already knew the product, including 49% from recent buyers. Only 15% came from new buyers.

## Analytical outputs

### Campaigns went to the best customers

![Share of targeted households by prior spend](images/targeting_by_spend.png)

Only 11% of the lowest-spending households received a campaign, compared with 97% of the highest-spending ones.

### No campaign type clearly pays off

![Net result by campaign type](images/net_result_by_type.png)

Every interval includes both a loss and a profit (base scenario: 25% margin, $0.50 per contact).

### Coupons mostly reached existing buyers

![Coupon redemptions by buyer type](images/coupon_redemptions.png)

85% of redemptions came from households that already knew the product.

## Analytical Methodology

---

1. **Naive comparison** of targeted and other households
2. **Difference-in-differences** compares changes in spending instead of levels
3. **Clean controls** exclude households exposed to other campaigns in the same period
4. **Matching** compares households within the same decile of prior spending
5. **Placebo tests** apply the method before the campaigns, when the effect should be zero.

## Data model

```mermaid
erDiagram
    dim_household ||--o{ fct_sales_line : ""
    dim_product ||--o{ fct_sales_line : ""
    dim_day ||--o{ fct_sales_line : ""
    dim_household ||--o{ fct_campaign_target : ""
    dim_campaign ||--o{ fct_campaign_target : ""
    dim_household ||--o{ fct_coupon_redemption : ""
    dim_campaign ||--o{ fct_coupon_redemption : ""
    dim_campaign ||--o{ bridge_coupon_product : ""
    dim_product ||--o{ bridge_coupon_product : ""

    dim_household {
        bigint household_key PK
    }
    dim_product {
        bigint product_id PK
    }
    dim_day {
        bigint day PK
    }
    dim_campaign {
        bigint campaign_id PK
        varchar campaign_type
        bigint start_day
        bigint end_day
    }
    fct_sales_line {
        bigint household_key FK
        bigint product_id FK
        bigint day FK
        bigint basket_id
        double sales_value
    }
    fct_campaign_target {
        bigint household_key FK
        bigint campaign_id FK
    }
    fct_coupon_redemption {
        bigint household_key FK
        bigint campaign_id FK
        bigint coupon_upc
        bigint day FK
    }
    bridge_coupon_product {
        bigint campaign_id FK
        bigint coupon_upc
        bigint product_id FK
    }
```

## Data pipeline

```mermaid
%%{init: {"flowchart": {"curve": "basis", "nodeSpacing": 30, "rankSpacing": 45}}}%%
flowchart LR
    dwh[("dwh")]

    win("campaign_windows")
    match("control_matching")
    did("campaign_did")
    ladder("estimate_ladder")
    eco("campaign_economics")
    coup("coupon_effectiveness")

    n1(["01 Selection Bias"])
    n2(["02 Controls"])
    n3(["03 Effect"])
    n4(["04 Economics"])
    n5(["05 Coupons"])

    dwh --> n1
    dwh --> win --> match --> did
    match --> n2
    did --> ladder --> n3
    did --> eco --> n4
    dwh --> coup --> n5

    classDef warehouse fill:#5a6475,stroke:#5a6475,color:#ffffff
    classDef mart fill:#2f54c8,stroke:#2f54c8,color:#ffffff
    classDef nb fill:#3a7d72,stroke:#3a7d72,color:#ffffff
    class dwh warehouse
    class win,match,did,ladder,eco,coup mart
    class n1,n2,n3,n4,n5 nb
```

*Blue: analytical marts. Green: notebooks.*

## Campaign Evaluation Windows

```mermaid
flowchart LR
    prepre["PREPRE<br/>Matching"] --> pre["PRE<br/>Baseline"]
    pre -->|Campaign starts| during["DURING<br/>Campaign"]
    during --> post["POST<br/>Post-effect"]

    classDef before fill:#5a6475,stroke:#5a6475,color:#ffffff
    classDef campaign fill:#2f54c8,stroke:#2f54c8,color:#ffffff
    classDef after fill:#3a7d72,stroke:#3a7d72,color:#ffffff

    class prepre,pre before
    class during campaign
    class post after
```

| Window           | What it is used for                                    |
| ---------------- | ------------------------------------------------------ |
| **PREPRE** | Group households with similar spending                 |
| **PRE**    | Baseline: spending just before the campaign            |
| **DURING** | Spending while the campaign runs                       |
| **POST**   | Check whether spending changes after the campaign ends |

## Analytical Notebooks

| Notebook                                                                                 | Analytical Objective                                                                                                                 |
| ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| [01. Exploratory Analysis and Selection Bias](notebooks/01_data_and_selection_bias.ipynb) | Explore purchasing patterns, campaign structure, and pre-existing differences between targeted and never-targeted households.        |
| [02. Targeting and Controls](notebooks/02_targeting_and_controls.ipynb)                   | Examine customer targeting patterns, construct eligible control groups, and assess their comparability.                              |
| [03. Campaign Effectiveness](notebooks/03_campaign_effectiveness.ipynb)                   | Estimate incremental spending, compare estimation methods, examine campaign-level heterogeneity, and test pre-treatment trends.      |
| [04. Campaign Economics](notebooks/04_campaign_economics.ipynb)                           | Estimate incremental revenue and promotional costs, evaluate profitability scenarios, and identify break-even conditions.            |
| [05. Coupon Analysis](notebooks/05_coupon_analysis.ipynb)                                 | Examine coupon redemption patterns, distinguish recent buyers from new-to-product customers, and assess promotional cost allocation. |

## Project Structure

```
retail-promotion-analytics/
├── notebooks/
│   ├── 01_data_and_selection_bias.ipynb
│   ├── 02_targeting_and_controls.ipynb
│   ├── 03_campaign_effectiveness.ipynb
│   ├── 04_campaign_economics.ipynb
│   └── 05_coupon_analysis.ipynb
├── sql/
│   ├── 01_raw/
│   ├── 02_stg/
│   ├── 03_dwh/
│   ├── 04_mart/
│   └── 05_dq/
├── src/
│   ├── __init__.py
│   ├── config.py
│   ├── database.py
│   └── pipeline.py
├── .env.example
├── .gitignore
├── README.md
└── requirements.txt
```

## Technology stack

| Area                      | Technology          | Purpose                                                       |
| ------------------------- | ------------------- | ------------------------------------------------------------- |
| Database                  | DuckDB              | Analytical data storage and querying                          |
| Data Engineering          | SQL                 | Data transformation, dimensional modeling, and quality checks |
| Pipeline Automation       | Python              | Pipeline execution and database management                    |
| Data Analysis             | Pandas, NumPy       | Data manipulation and statistical analysis                    |
| Visualization & Reporting | Matplotlib, Jupyter | Analytical visualizations and research notebooks              |
| Version Control           | Git, GitHub         | Source code management and documentation                      |

## Limitations

1. **Non-random campaign assignment.** Campaigns were primarily targeted at historically active customers. Although matching and Difference-in-Differences reduce selection bias, they cannot fully eliminate unobserved confounding.
2. **Parallel trends assumption.** The validity of DiD estimates depends on comparable spending trends between treated and control households in the absence of treatment. Placebo tests provide diagnostic evidence but cannot establish that this assumption holds.
3. **Limited matching variables.** Households are matched based on historical spending deciles rather than a broader set of purchasing and demographic characteristics. Differences within matched groups may therefore remain.
4. **Overlapping campaigns.** Although clean control selection excludes households exposed to overlapping campaigns, treated households may receive multiple promotional offers, making it difficult to isolate individual campaign effects.
5. **Unavailable profitability data.** Actual product margins, cost of goods sold, and campaign operating expenses are unavailable. Consequently, profitability is evaluated under assumed margin and cost scenarios rather than observed financial results.
6. **Limited coupon attribution.** Buyer classification relies on a 56-day historical purchase window. Customers classified as new buyers may have purchased eligible products before this period. 
7. **Limited external validity.** The analysis is based on a single retailer and a specific observation period. The findings may not generalize to other retailers, markets, or promotional strategies.

## Acknowledgements

This project builds upon the publicly available dataset by dunnhumby. The data is not included in this repository.

It is a portfolio project intended for educational and analytical purposes

AI assistance. Claude was used as an assistant throughout the project (discussing the methodology, drafting conclusions, documentation, and diagrams). The research design, experiments, decisions and verification of all results are my own.
