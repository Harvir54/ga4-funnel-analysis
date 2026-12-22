select
    user_pseudo_id,
    (select value.int_value from unnest(event_params) where key = 'ga_session_id') as session_id,
    (select value.int_value from unnest(event_params) where key = 'ga_session_number') as session_number,
    parse_date('%Y%m%d', event_date) as event_date,
    event_timestamp,
    event_name,
    device.category as device_category,
    geo.country as country,
    -- How the user was first acquired, not this session's own source.
    traffic_source.medium as first_medium
from {{ source('ga4', 'events') }}
