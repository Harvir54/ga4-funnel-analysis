-- One row per session. Order is not required, because some checkouts have no add_to_cart
-- recorded and event order is not reliable (see docs/decisions_log.md).
-- min() picks one value in case a session has more than one.

with sessions as (
    select
        user_pseudo_id,
        session_id,
        min(event_date) as session_date,
        min(session_number) as session_number,
        min(device_category) as device_category,
        min(country) as country,
        min(first_medium) as first_medium,
        min(case when event_name = 'view_item' then event_timestamp end) as first_view_time,
        min(case when event_name = 'add_to_cart' then event_timestamp end) as first_cart_time,
        min(case when event_name = 'begin_checkout' then event_timestamp end) as first_checkout_time,
        min(case when event_name = 'purchase' then event_timestamp end) as first_purchase_time
    from {{ ref('stg_ga4__events') }}
    where user_pseudo_id is not null
        and session_id is not null
    group by user_pseudo_id, session_id
)

select
    concat(user_pseudo_id, '-', cast(session_id as string)) as session_key,
    *,
    case
        when session_number = 1 then 'new'
        when session_number > 1 then 'returning'
        else '(unknown)'
    end as visitor_type,
    case
        when first_view_time is null then 0
        when first_purchase_time is not null then 4
        when first_checkout_time is not null then 3
        when first_cart_time is not null then 2
        else 1
    end as furthest_step
from sessions
