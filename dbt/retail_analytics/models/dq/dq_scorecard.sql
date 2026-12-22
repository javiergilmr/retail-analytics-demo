-- Test outcomes per invocation x layer x quality dimension (DQ6).
with results as (
    select r.*, run.command, run.finished_at
    from {{ source('ops', 'dq_test_result') }} as r
    join {{ source('ops', 'dq_run') }} as run using (invocation_id)
),

latest as (
    select invocation_id from {{ source('ops', 'dq_run') }} order by finished_at desc limit 1
)

select
    r.invocation_id,
    r.command,
    r.finished_at                                                   as run_finished_at,
    r.invocation_id = (select invocation_id from latest)            as is_latest_run,
    r.layer,
    r.dq_dimension,
    count(*)                                                        as tests,
    count(*) filter (where r.status = 'pass')                       as passed,
    count(*) filter (where r.status = 'warn')                       as warned,
    count(*) filter (where r.status = 'fail')                       as failed,
    count(*) filter (where r.status = 'error')                      as errored,
    count(*) filter (where r.status = 'skipped')                    as skipped,
    round(count(*) filter (where r.status = 'pass')::numeric / count(*), 4) as pass_rate
from results as r
group by r.invocation_id, r.command, r.finished_at, r.layer, r.dq_dimension
