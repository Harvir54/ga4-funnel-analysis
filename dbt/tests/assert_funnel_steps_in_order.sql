-- Fails if any session reached a step without reaching the one before it first.
select *
from {{ ref('fct_funnel_sessions') }}
where (cart_time is not null and (view_time is null or cart_time < view_time))
    or (checkout_time is not null and (cart_time is null or checkout_time < cart_time))
    or (purchase_time is not null and (checkout_time is null or purchase_time < checkout_time))
