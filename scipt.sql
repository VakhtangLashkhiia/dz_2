CREATE TABLE default.user_events
(
	user_id UInt32,
	event_type String,
	points_spent UInt32,
	event_time DateTime
)
ENGINE = MergeTree()
ORDER BY (event_time, user_id)
TTL event_time + INTERVAL 30 DAY;

CREATE TABLE default.user_events_aggregated
(
	event_date Date,
	event_type String,
	unique_users_state AggregateFunction(uniq, UInt32),
	total_spent_state AggregateFunction(sum, UInt32),
	total_actions_state AggregateFunction(count, UInt32)
)
ENGINE = SummingMergeTree()
PARTITION BY toYYYYMM(event_date)
ORDER BY (event_date, event_type)
TTL event_date + INTERVAL 180 DAY;

CREATE MATERIALIZED VIEW default.mv_user_events_aggregated
TO default.user_events_aggregated
AS
SELECT
	toDate(event_time) as event_date,
	event_type,
	uniqState(user_id) as unique_users_state,
	sumState(points_spent) as total_spent_state,
	countState() as total_actions_state
	FROM default.user_events
GROUP BY toDate(event_time), event_type;

INSERT INTO default.user_events VALUES
(1, 'login', 0, now() - INTERVAL 10 DAY),
(2, 'signup', 0, now() - INTERVAL 10 DAY),
(3, 'login', 0, now() - INTERVAL 10 DAY),
(1, 'login', 0, now() - INTERVAL 7 DAY),
(2, 'login', 0, now() - INTERVAL 7 DAY),
(3, 'purchase', 30, now() - INTERVAL 7 DAY),
(1, 'purchase', 50, now() - INTERVAL 5 DAY),
(2, 'logout', 0, now() - INTERVAL 5 DAY),
(4, 'login', 0, now() - INTERVAL 5 DAY),
(1, 'login', 0, now() - INTERVAL 3 DAY),
(3, 'purchase', 70, now() - INTERVAL 3 DAY),
(5, 'signup', 0, now() - INTERVAL 3 DAY),
(2, 'purchase', 20, now() - INTERVAL 1 DAY),
(4, 'logout', 0, now() - INTERVAL 1 DAY),
(5, 'login', 0, now() - INTERVAL 1 DAY),
(1, 'purchase', 25, now()),
(2, 'login', 0, now()),
(3, 'logout', 0, now()),
(6, 'signup', 0, now()),
(6, 'purchase', 100, now());

select *
from default.mv_user_events_aggregated

SELECT
    event_date,
    event_type,
    uniqMerge(unique_users_state) AS unique_users,
    sumMerge(total_spent_state) AS total_spent,
    countMerge(total_actions_state) AS total_actions
FROM default.user_events_aggregated
GROUP BY event_date, event_type
ORDER BY event_date DESC, event_type

WITH 
	user_first_dates AS (
	    SELECT 
	        user_id,
	        toDate(min(event_time)) AS first_date
	    FROM default.user_events
	    GROUP BY user_id
	),
	cohort_stats AS (
	    SELECT
	        first_date,
	        uniq(user_id) AS total_users_day_0
	    FROM user_first_dates
	    GROUP BY first_date
	),
	
	returned_users AS (
	    SELECT
	        ufd.first_date,
	        uniq(ue.user_id) AS returned_in_7_days
	    FROM user_first_dates ufd
	    JOIN default.user_events ue ON 
	        ufd.user_id = ue.user_id
	        AND toDate(ue.event_time) BETWEEN ufd.first_date + 1 AND ufd.first_date + 7
	    GROUP BY ufd.first_date
	)
	SELECT
	    cs.first_date AS cohort_date,
	    cs.total_users_day_0,
	    ifNotFinite(ru.returned_in_7_days, 0) AS returned_in_7_days,
	    round(ifNotFinite(ru.returned_in_7_days, 0) * 100.0 / cs.total_users_day_0, 2) AS retention_7d_percent
FROM cohort_stats cs
LEFT JOIN returned_users ru ON cs.first_date = ru.first_date
ORDER BY cs.first_date DESC

