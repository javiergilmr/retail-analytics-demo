-- The most recent result of every test (DQ6).
select distinct on (r.test_unique_id)
    r.test_unique_id,
    r.test_name,
    r.test_type,
    r.dq_dimension,
    r.layer,
    r.model_name,
    r.column_name,
    r.severity,
    r.status,
    r.failures,
    r.execution_seconds,
    r.message,
    r.invocation_id,
    run.finished_at as tested_at
from {{ source('ops', 'dq_test_result') }} as r
join {{ source('ops', 'dq_run') }} as run using (invocation_id)
order by r.test_unique_id, run.finished_at desc
