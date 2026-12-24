# Findings

**Where does the Google Merchandise Store lose the most users, and why?**

Between viewing an item and adding it to the cart. 71% of sessions that view an item stop there, which is 76% of all the sessions lost before a purchase. New visitors do worse at every step, and the gap is widest inside checkout, before payment. The data shows where and who, but it cannot prove why.

Period: 26 November 2020 to 31 January 2021. Earlier dates are left out because add-to-cart was barely tracked (see Data problems).

## 1. The biggest loss is before the cart

| Step | Sessions | % of previous step | Sessions lost |
|---|---|---|---|
| View item | 55,502 | | |
| Add to cart | 16,097 | 29.0% | 39,405 |
| Begin checkout | 7,198 | 44.7% | 8,899 |
| Purchase | 3,500 | 48.6% | 3,698 |

Overall, 6.3% of sessions that view an item end in a purchase. Counting users instead of sessions gives the same picture: 45,107 viewed an item and 13,140 (29%) reached the cart.

A session counts as reaching a step if it did that step or a later one. A stricter version, where every step must happen in order, gives 26.2% for view to cart, so the conclusion does not depend on the method.

## 2. New visitors fall behind at every step

| Step | New | Returning | Gap (points) |
|---|---|---|---|
| View to cart | 24.1% | 39.6% | 15.4 |
| Cart to checkout | 40.4% | 50.5% | 10.1 |
| Checkout to purchase | 36.0% | 62.0% | 26.1 |

"New" means the user's first session. All three gaps are far larger than chance would explain (z-scores of 12 or more).

Inside checkout, the gap is almost all before payment. 51.6% of new visitors' checkouts reach payment, against 81.9% for returning visitors. After that, the two groups are close: 69.9% and 75.3% go on to buy.

## 3. Device is not the problem

Desktop, mobile and tablet are within about 2.5 points of each other at every step, and none of the gaps is clearly more than chance.

## 4. Few "lost" sessions come back

About 3% of sessions that stopped at viewing were followed by a purchase from the same user, and about 10% of those that stopped at the cart or checkout. This is a minimum, because users who switch device or browser look like new people.

## 5. Interest in buying fell after the holidays

The view-to-cart rate was 36 to 37% in early December and 20 to 21% in late January. Averages over the whole period mix these two situations.

## What might explain it

These are ideas to test, not conclusions:

- **Many new visitors may only be browsing.** Returning visitors are partly people who already meant to buy, so some of the gap is about who they are, not about the site.
- **Something before payment may put new visitors off,** such as entering an address, seeing the shipping cost or having to sign in. The events do not show which.

## What I would do next

1. **Test the checkout steps before payment with new visitors,** for example by showing the shipping cost earlier. If new visitors finished checkout as often as returning ones, this period would have had about 960 more purchases. That is an upper limit, not a forecast.
2. **Test the product page,** where most sessions are lost, for example clearer prices, sizes and delivery information.
3. **Fix the tracking** described below, so the next analysis can say more about why.

## Data problems

- **Add-to-cart was barely tracked before 26 November 2020.** It is missing on most days from 1 to 25 November. Including those days would have understated the cart step and overstated cart to checkout.
- **Some checkouts have no cart event even after that date.** This is why the funnel counts "this step or a later one".
- **`add_shipping_info` does not show who got past shipping.** It fires in almost every checkout session, so it cannot be used as a step.
- **Product categories cannot be compared.** 37% of item views have no item data, and purchases use different category labels from views.
- **The dataset is a sample that Google has altered for privacy,** so the exact numbers may not match the real store.
