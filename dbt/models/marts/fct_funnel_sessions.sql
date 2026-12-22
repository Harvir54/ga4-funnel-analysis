-- Each step's time is its first event at or after the previous step's time.
-- ">=" rather than ">" because events can share a timestamp.

with with_view as (
    select
        *,
        min(case when event_name = 'view_item' then event_timestamp end)
            over (partition by user_pseudo_id, session_id) as view_time
    from {{ ref('stg_ga4__events') }}
    where user_pseudo_id is not null
        and session_id is not null
),

with_cart as (
    select
        *,
        min(case when event_name = 'add_to_cart' and event_timestamp >= view_time then event_timestamp end)
            over (partition by user_pseudo_id, session_id) as cart_time
    from with_view
),

with_checkout as (
    select
        *,
        min(case when event_name = 'begin_checkout' and event_timestamp >= cart_time then event_timestamp end)
            over (partition by user_pseudo_id, session_id) as checkout_time
    from with_cart
),

-- min() picks one value in case a session has more than one.
sessions as (
    select
        user_pseudo_id,
        session_id,
        min(event_date) as session_date,
        min(session_number) as session_number,
        min(device_category) as device_category,
        min(country) as country,
        min(first_medium) as first_medium,
        min(view_time) as view_time,
        min(cart_time) as cart_time,
        min(checkout_time) as checkout_time,
        min(case when event_name = 'purchase' and event_timestamp >= checkout_time then event_timestamp end)
            as purchase_time
    from with_checkout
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
        when purchase_time is not null then 4
        when checkout_time is not null then 3
        when cart_time is not null then 2
        when view_time is not null then 1
        else 0
    end as furthest_step
from sessions
