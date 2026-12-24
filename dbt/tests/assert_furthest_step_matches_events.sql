-- Fails if a session's furthest_step disagrees with the events it has.
select *
from {{ ref('fct_funnel_sessions') }}
where (furthest_step = 0) != (first_view_time is null)
    or (furthest_step in (1, 2, 3) and first_purchase_time is not null)
    or (furthest_step in (1, 2) and first_checkout_time is not null)
    or (furthest_step = 1 and first_cart_time is not null)
